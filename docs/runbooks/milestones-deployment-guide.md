# Master Runbook: End-to-End Milestones Deployment Guide (M1–M6)

* **Document Objective:** Complete instruction for step-by-step orchestration of IaC infrastructure deployment (OpenTofu / Terraform) across all 6 milestones (**M1 through M6**).
* **Architectural Compliance:** NFR Baseline, Sizing Model (46,313 Peak RPS), ADR-001 through ADR-012, ISO/IEC 27001:2022.
* **Main Operational Directory:** `environments/perf-opt` (1:1 test base) and subsequent environments `shared-services`, `dev`, `staging`, `prod`.

---

## 1. Milestones Matrix

| Milestone | Stage Title | State Layers / Modules | Key AWS Resources | Dedicated Runbook |
| :--- | :--- | :--- | :--- | :--- |
| **M1** | Foundations, Network/Edge, Service Quotas & Observability Skeleton | `00-foundation`, `01-network-edge`, `observability-security` | AWS Organizations, SCP, Multi-Region KMS, ES256 JWT, Service Quotas (10k vCPU), 2x VPC /16, Global Accelerator, Route 53 ARC, CloudFront, WAF, AMP, AMG | `docs/runbooks/m1-foundation-network-observability.md` |
| **M2** | Data Layer and DR Failover GameDay | `02-data-stateful` | 4x Aurora Global DB (PostgreSQL/MySQL Graviton db.r8g, I/O-Optimized), RDS Proxy, Valkey Cluster Mode, DynamoDB Global Tables, SQS Write-Behind & Reconciliation, Kinesis BI | `docs/runbooks/dr-failover-gameday.md` |
| **M3** | Thin Vertical Slice (`/stats` at 41.2k RPS) | `03-compute-apps` (Slice) | ECS Fargate ARM64 for API #1 and API #3, ALB, OTel ADOT sidecar, `stats_batch_upsert` worker, k6 tests | `docs/runbooks/load-testing-46k-rps.md` (Section 3) |
| **M4** | Full Compute Layer and Canary Deployments | `03-compute-apps` (Full) | 13 isolated services across 5 ECS clusters (up to 273 tasks), Transactional Outbox and Reconciliation workers, AWS AppConfig LiveOps, CodeDeploy Canary with auto-rollback in 15 s | `docs/runbooks/load-testing-46k-rps.md` (Sections 4–6) |
| **M5** | Chaos Engineering (FIS), Observability & Environments | `observability-security`, `environments/*` | X-Ray Tail-Based Sampling, SLO Burn Rate Alarms, AWS FIS Chaos Experiments, deployment of `shared-services`, `dev`, `staging`, `perf-opt`, `prod` | `docs/runbooks/chaos-fis-and-go-live-checklist.md` |
| **M6** | Automated ISO 27001 Monitoring and WORM Log Archive | `00-foundation`, `observability-security` | `log-archive` and `security-tooling` accounts, S3 Object Lock (Compliance 365 days), SCP protecting logs and S3, AWS Config Conformance Pack ISO 27001, AWS Security Hub | `docs/runbooks/iso27001-audit-evidence-extraction.md` |

---

## 2. Terraform Apply Execution Order

Deployment is executed sequentially to prevent dependency cycles and guarantee full observability and audit compliance from the first step.

```text
  +-------------------------------------------------------------------------------+
  |  STEP 1: MILESTONE 1 (Foundations, Network / Edge, Quotas, Monitoring Skeleton)|
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  STEP 2: MILESTONE 2 (Data Layer: Aurora Global, Valkey, DynamoDB, SQS)        |
  |  + DR Failover GameDay Validation (RTO ≤ 15 min, RPO ≤ 5 s)                   |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  STEP 3: MILESTONE 3 (Thin Vertical Slice /stats for API #1 and #3)           |
  |  + k6 test of Cache-Aside + Write-Behind pattern at 41.2k RPS                 |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  STEP 4: MILESTONE 4 (Full Compute Layer: 13 Services in 5 Clusters)          |
  |  + AppConfig LiveOps, CodeDeploy Canary, Outbox & Peak Test 46,313 RPS        |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  STEP 5: MILESTONE 5 (Chaos FIS, X-Ray Sampling, All Accounts Deployment)     |
  |  + Production Readiness Review (PRR Gate)                                     |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  STEP 6: MILESTONE 6 (Automated ISO 27001 Monitoring, WORM Log Archive)       |
  |  + Audit Evidence Extraction (Lead Time < 1h, AWS Security Hub)               |
  +-------------------------------------------------------------------------------+
```

---

## 3. Execution Commands per Milestone

All commands for M1–M4 stages are executed by default in the reference environment directory `environments/perf-opt`:

```bash
cd environments/perf-opt
```

### Milestone 1: Foundations, Network/Edge, and Observability

```bash
# Initialize and validate
terraform init
terraform validate

# Targeted apply for Milestone 1
terraform apply \
  -target=module.foundation \
  -target=module.vpc_core_gaming_primary \
  -target=module.vpc_standard_gaming_primary \
  -target=module.vpc_core_gaming_dr \
  -target=module.vpc_standard_gaming_dr \
  -target=module.edge_routing \
  -target=module.observability_security

# Option for local emulator (disabling Service Quotas and Multi-Region KMS replicas):
# terraform apply -target=... -var="enable_service_quotas=false" -var="enable_dr_replicas=false" -var="manage_default_security_group=false"
```

### Milestone 2: Data Layer and DR GameDay Test

```bash
# Targeted apply for M2 database and cache layer
terraform apply \
  -target=module.aurora_global \
  -target=module.valkey_dynamodb \
  -target=aws_cloudwatch_metric_stream.amp_stream \
  -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
  -target=aws_iam_role.metric_stream_role \
  -target=aws_iam_role.firehose_amp_role \
  -target=aws_s3_bucket.amp_firehose_backup

# Execute DR GameDay procedure (details in docs/runbooks/dr-failover-gameday.md)
./../../scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_1-global"
```

### Milestone 3: Thin Vertical Slice (`/stats` at 41.2k RPS)

```bash
# Targeted apply for /stats slice on API #1 and API #3 clusters
terraform apply \
  -target=module.compute_ecs[\"api_1\"] \
  -target=module.compute_ecs[\"api_3\"]

# Run dedicated k6 test for the /stats path
export TEST_MODE="stats"
./../../scripts/load-test/run-load-test.sh
```

### Milestone 4: Full Compute Layer and Canary Deployments

```bash
# Apply all 13 services, workers, and enable CodeDeploy Canary
terraform apply \
  -target=module.compute_ecs \
  -var="enable_canary_deployment=true"

# Run full 46,313 Peak RPS load test
export TEST_MODE="full"
./../../scripts/load-test/run-load-test.sh
```

### Milestone 5: Full Observability, Chaos FIS, and Environment Expansion

```bash
# 1. Apply full Observability & Chaos module in perf-opt
cd environments/perf-opt
terraform apply -target=module.observability_security

# 2. Propagate code across all AWS account environments
cd ../shared-services && terraform init && terraform apply -auto-approve
cd ../dev && terraform init && terraform apply -var="enable_service_quotas=false" -auto-approve
cd ../staging && terraform init && terraform apply -auto-approve
cd ../perf-opt && terraform init && terraform apply -var="enable_canary_deployment=true" -auto-approve
cd ../prod && terraform init && terraform apply -var="enable_canary_deployment=true" -auto-approve

# 3. Execute Production Readiness Review checklist (docs/runbooks/chaos-fis-and-go-live-checklist.md)
```
