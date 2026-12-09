# Runbook: Milestone 1 (M1) — Foundations, Network/Edge, Service Quotas, and Observability Skeleton

* **Milestone:** M1 (`.ai/prompts/m1-foundation-network-observability.md`)
* **Owner:** Core Platform Squad, Security/IAM & Observability/SRE
* **Environment:** `environments/perf-opt` (1:1 test base) and `environments/shared-services`
* **State Layers:** `00-foundation`, `01-network-edge`, `observability-security` skeleton

---

## 1. Objective and Architectural Scope

Milestone 1 establishes the foundation for the gaming ecosystem supporting 134M MAU and 46,313 Peak RPS:
1. **Foundations & Governance (`modules/foundation`):**
   - AWS Organizations account structure (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`).
   - Service Control Policies (SCP) blocking resource creation outside EEA regions (`eu-central-1`, `eu-west-1`).
   - IAM OIDC Provider for GitHub Actions (`Nib-Barrel-Ltd/Nib-Barrel-Ltd-IaC`).
   - Multi-Region KMS keys: General KMS, dedicated Crypto-Shredding key (GDPR Art. 17 per ADR-009), and asymmetric ES256 key for signing JWT tokens (ADR-006).
   - Raising **AWS Service Quotas** limits to support 46,313 RPS (10,000 Fargate vCPU per region, 50 EIPs, 200 ALB Target Groups).
2. **Network and Edge (`modules/network-vpc` & `modules/edge-routing`):**
   - Two `/16` VPCs (`core-gaming` 10.10.0.0/16, `standard-gaming` 10.11.0.0/16 in `eu-central-1` and 10.20.0.0/16, 10.21.0.0/16 in `eu-west-1`), 3 AZs, 9 subnets per VPC (Public, Private App, Isolated Data), dual EIPs for NAT Gateways per AZ (SNAT port exhaustion resilience).
   - **AWS Global Accelerator** (Anycast IP) for 4 API clusters with failover in <30 s (ADR-002).
   - **Amazon Route 53 Application Recovery Controller (ARC)** for independent regional routing control on the data plane.
   - **Amazon CloudFront + AWS WAFv2** with OWASP / Log4j protection, Rate Limiting (3,000 req / 5 min per IP), and Origin Failover for *Dienekes Plaza Web*.
3. **Observability Skeleton (`modules/observability-security`):**
   - Amazon Managed Prometheus (AMP) workspace.
   - Amazon Managed Grafana (AMG) workspace with SSO integration.
   - Amazon SNS Alerting Topic with permission policy for CloudWatch Logs / Alarms.

---

## 2. Prerequisites and Preparation

1. **Tools:**
   - OpenTofu / Terraform `>= 1.5.0`
   - AWS CLI v2 configured with administrator privileges or CI/CD IAM role
   - `jq`, `curl`

2. **AWS Credentials:**
   Ensure your AWS session points to the `perf-opt` account or the appropriate target account:
   ```bash
   aws sts get-caller-identity
   ```

---

## 3. Deployment Commands (Terraform Apply)

### Option A: Deployment to a Real AWS Account (Standard)

Deploying M1 layers in the `perf-opt` environment:

```bash
cd environments/perf-opt

# 1. Initialize backend and modules
terraform init

# 2. Syntax validation
terraform validate

# 3. Plan M1 layers deployment (Targeted Apply for M1)
terraform plan \
  -target=module.foundation \
  -target=module.vpc_core_gaming_primary \
  -target=module.vpc_standard_gaming_primary \
  -target=module.vpc_core_gaming_dr \
  -target=module.vpc_standard_gaming_dr \
  -target=module.edge_routing \
  -target=module.observability_security \
  -out=m1.tfplan

# 4. Apply Milestone 1 layers
terraform apply m1.tfplan
```

### Option B: Deployment to a Local AWS Emulator (`aws-emulator` / LocalStack)

Local emulators may not support Service Quotas API, multi-region KMS replication, or default Security Groups modification:

```bash
cd environments/perf-opt

terraform init

terraform plan \
  -target=module.foundation \
  -target=module.vpc_core_gaming_primary \
  -target=module.vpc_standard_gaming_primary \
  -target=module.vpc_core_gaming_dr \
  -target=module.vpc_standard_gaming_dr \
  -target=module.edge_routing \
  -target=module.observability_security \
  -var="enable_service_quotas=false" \
  -var="enable_dr_replicas=false" \
  -var="manage_default_security_group=false" \
  -out=m1-emulator.tfplan

terraform apply m1-emulator.tfplan
```

---

## 4. Deployment Verification (M1 Checklist)

After running `terraform apply`, verify the individual components:

### 1. Verification of KMS Keys and Service Quotas
```bash
# Verify asymmetric ES256 JWT signing key (ADR-006)
KMS_JWT_ARN=$(terraform output -raw kms_jwt_signing_arn)
aws kms describe-key --key-id "${KMS_JWT_ARN}" --query "KeyMetadata.{KeyId:KeyId,KeySpec:CustomerMasterKeySpec,Usage:KeyUsage}"

# Verify Crypto-Shredding key (ADR-009)
KMS_CRYPTO_ARN=$(terraform output -raw kms_crypto_shredding_primary_arn)
aws kms describe-key --key-id "${KMS_CRYPTO_ARN}" --query "KeyMetadata.{KeyId:KeyId,MultiRegion:MultiRegion}"

# Verify Fargate Service Quotas (if enabled)
aws service-quotas get-service-quota --service-code fargate --quota-code L-772E27D2 --region eu-central-1
aws service-quotas get-service-quota --service-code fargate --quota-code L-772E27D2 --region eu-west-1
```

### 2. Verification of Networks and Subnets (CIDR Plan)
```bash
# Verify core-gaming VPCs in both regions
aws ec2 describe-vpcs --region eu-central-1 --filters "Name=tag:Name,Values=*core-gaming-vpc*" --query "Vpcs[*].{Id:VpcId,Cidr:CidrBlock}"
aws ec2 describe-vpcs --region eu-west-1 --filters "Name=tag:Name,Values=*core-gaming-vpc*" --query "Vpcs[*].{Id:VpcId,Cidr:CidrBlock}"

# Verify 3 AZs and isolated data tier subnets
aws ec2 describe-subnets --region eu-central-1 --filters "Name=tag:Tier,Values=isolated" --query "Subnets[*].{SubnetId:SubnetId,Cidr:CidrBlock,AZ:AvailabilityZone}"
```

### 3. Verification of Global Accelerator and Route 53 ARC
```bash
# Check created Anycast accelerator
aws globalaccelerator list-accelerators --query "Accelerators[*].{Name:Name,IpSets:IpAddressType,Status:Status}"

# Check Route 53 ARC cluster
aws route53-recovery-control-config list-clusters --query "Clusters[*].{Name:Name,Status:Status}"
aws route53-recovery-control-config list-control-panels --query "ControlPanels[*].Name"
```

### 4. Verification of AMP & AMG
```bash
# Check AMP workspace
aws amp list-workspaces --region eu-central-1 --query "workspaces[*].{Id:workspaceId,Status:status.statusCode}"
```

---

## 5. Rollback Procedure
