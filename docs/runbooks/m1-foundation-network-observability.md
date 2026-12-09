# Runbook: Milestone 1 (M1) — Fundamenty, Sieć/Edge, Service Quotas i Szkielet Observability

* **Milestone:** M1 (`.ai/prompts/m1-foundation-network-observability.md`)
* **Właściciel:** Core Platform Squad, Security/IAM & Observability/SRE
* **Środowisko:** `environments/perf-opt` (baza testowa 1:1) oraz `environments/shared-services`
* **Warstwy stanu:** `00-foundation`, `01-network-edge`, szkielet `observability-security`

---

## 1. Cel i Zakres Architektoniczny

Etap M1 ustanawia fundament pod ekosystem gamingowy dla 134M MAU i 46 313 Peak RPS:
1. **Fundamenty & Governance (`modules/foundation`):**
   - Struktura kont AWS Organizations (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`).
   - Service Control Policies (SCP) blokujące tworzenie zasobów poza regionami EOG (`eu-central-1`, `eu-west-1`).
   - IAM OIDC Provider dla GitHub Actions (`Nib-Barrel-Ltd/Nib-Barrel-Ltd-IaC`).
   - Klucze Multi-Region KMS: General KMS, dedykowany klucz pod Crypto-Shredding (GDPR Art. 17 per ADR-009) oraz asymetryczny klucz ES256 do podpisywania tokenów JWT (ADR-006).
   - Podniesienie limitów **AWS Service Quotas** pod sufit 46 313 RPS (10 000 vCPU Fargate per region, 50 EIP, 200 Target Groups ALB).
2. **Sieć i Brzeg (`modules/network-vpc` & `modules/edge-routing`):**
   - Dwa VPC `/16` (`core-gaming` 10.10.0.0/16, `standard-gaming` 10.11.0.0/16 w `eu-central-1` oraz 10.20.0.0/16, 10.21.0.0/16 w `eu-west-1`), 3 strefy AZ, 9 podsieci na VPC (Public, Private App, Isolated Data), podwójne EIP dla NAT Gatewayów per AZ (odporność na wyczerpanie portów SNAT).
   - **AWS Global Accelerator** (Anycast IP) dla 4 klastrów API z przełączeniem w <30 s (ADR-002).
   - **Amazon Route 53 Application Recovery Controller (ARC)** do niezależnego sterowania routingiem regionalnym na płaszczyźnie danych.
   - **Amazon CloudFront + AWS WAFv2** z ochroną OWASP / Log4j, Rate Limitingiem (3 000 req / 5 min per IP) i Origin Failover dla *Dienekes Plaza Web*.
3. **Szkielet Observability (`modules/observability-security`):**
   - Amazon Managed Prometheus (AMP) workspace.
   - Amazon Managed Grafana (AMG) workspace z integracją SSO.
   - Amazon SNS Alerting Topic z polityką uprawnień dla CloudWatch Logs / Alarms.

---

## 2. Wymagania Wstępne i Przygotowanie

1. **Narzędzia:**
   - OpenTofu / Terraform `>= 1.5.0`
   - AWS CLI v2 skonfigurowane z uprawnieniami administratora lub rolą IAM CI/CD
   - `jq`, `curl`

2. **Kredencjały AWS:**
   Upewnij się, że sesja AWS wskazuje na konto `perf-opt` lub odpowiednie konto docelowe:
   ```bash
   aws sts get-caller-identity
   ```

---

## 3. Komendy Wdrożenia (Terraform Apply)

### Opcja A: Wdrożenie na rzeczywistym koncie AWS (Standardowe)

Wdrożenie warstw M1 w środowisku `perf-opt`:

```bash
cd environments/perf-opt

# 1. Inicjalizacja backendu i modułów
terraform init

# 2. Walidacja składniowa
terraform validate

# 3. Planowanie wdrożenia warstw M1 (Targeted Apply dla M1)
terraform plan \
  -target=module.foundation \
  -target=module.vpc_core_gaming_primary \
  -target=module.vpc_standard_gaming_primary \
  -target=module.vpc_core_gaming_dr \
  -target=module.vpc_standard_gaming_dr \
  -target=module.edge_routing \
  -target=module.observability_security \
  -out=m1.tfplan

# 4. Aplikacja warstw Milestone 1
terraform apply m1.tfplan
```

### Opcja B: Wdrożenie na lokalnym emulatorze AWS (`aws-emulator` / LocalStack)

Lokalne emulatory mogą nie obsługiwać Service Quotas API, replikacji KMS w wielu regionach ani modyfikacji domyślnych Security Groups:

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

## 4. Weryfikacja Poprawności Wdrożenia (Checklist M1)

Po wykonaniu `terraform apply` zweryfikuj poszczególne komponenty:

### 1. Weryfikacja Kluczy KMS i Service Quotas
```bash
# Weryfikacja asymetrycznego klucza ES256 do podpisywania JWT (ADR-006)
KMS_JWT_ARN=$(terraform output -raw kms_jwt_signing_arn)
aws kms describe-key --key-id "${KMS_JWT_ARN}" --query "KeyMetadata.{KeyId:KeyId,KeySpec:CustomerMasterKeySpec,Usage:KeyUsage}"

# Weryfikacja klucza Crypto-Shredding (ADR-009)
KMS_CRYPTO_ARN=$(terraform output -raw kms_crypto_shredding_primary_arn)
aws kms describe-key --key-id "${KMS_CRYPTO_ARN}" --query "KeyMetadata.{KeyId:KeyId,MultiRegion:MultiRegion}"

# Weryfikacja Service Quotas dla Fargate (jeśli włączone)
aws service-quotas get-service-quota --service-code fargate --quota-code L-772E27D2 --region eu-central-1
aws service-quotas get-service-quota --service-code fargate --quota-code L-772E27D2 --region eu-west-1
```

### 2. Weryfikacja Sieci i Podsieci (CIDR Plan)
```bash
# Weryfikacja VPC core-gaming w obu regionach
aws ec2 describe-vpcs --region eu-central-1 --filters "Name=tag:Name,Values=*core-gaming-vpc*" --query "Vpcs[*].{Id:VpcId,Cidr:CidrBlock}"
aws ec2 describe-vpcs --region eu-west-1 --filters "Name=tag:Name,Values=*core-gaming-vpc*" --query "Vpcs[*].{Id:VpcId,Cidr:CidrBlock}"

# Weryfikacja 3 AZ i podsieci izolowanych danych (isolated data tier)
aws ec2 describe-subnets --region eu-central-1 --filters "Name=tag:Tier,Values=isolated" --query "Subnets[*].{SubnetId:SubnetId,Cidr:CidrBlock,AZ:AvailabilityZone}"
```

### 3. Weryfikacja Global Accelerator i Route 53 ARC
```bash
# Sprawdzenie utworzonego akceleratora Anycast
aws globalaccelerator list-accelerators --query "Accelerators[*].{Name:Name,IpSets:IpAddressType,Status:Status}"

# Sprawdzenie klastra Route 53 ARC
aws route53-recovery-control-config list-clusters --query "Clusters[*].{Name:Name,Status:Status}"
aws route53-recovery-control-config list-control-panels --query "ControlPanels[*].Name"
```

### 4. Weryfikacja AMP & AMG
```bash
# Sprawdzenie przestrzeni roboczej AMP
aws amp list-workspaces --region eu-central-1 --query "workspaces[*].{Id:workspaceId,Status:status.statusCode}"
```

---

## 5. Procedura Wycofania (Rollback)

W razie potrzeby usunięcia warstw M1:
```bash
cd environments/perf-opt

terraform destroy \
  -target=module.edge_routing \
  -target=module.observability_security \
  -target=module.vpc_core_gaming_dr \
  -target=module.vpc_standard_gaming_dr \
  -target=module.vpc_core_gaming_primary \
  -target=module.vpc_standard_gaming_primary \
  -target=module.foundation
```
