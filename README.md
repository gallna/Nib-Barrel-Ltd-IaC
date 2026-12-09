# Resilient AWS Gaming Infrastructure (IaC)

Complete Infrastructure as Code (**OpenTofu / Terraform**) for a multi-region ecosystem of **6 games** (5 Android mobile titles and 1 Web version) on the AWS platform in Europe.

The system is designed for a scale of **134M MAU** and a peak load of **46,313 Peak RPS** (*Sizing Envelope*), guaranteeing availability of **SLI ≥ 99.5%**, **RPO ≤ 5 minutes**, and **RTO ≤ 15 minutes** with full GDPR compliance.

---

## 1. Project Implementation Status (Roadmap M1–M6)

Implementation is carried out in phases (*Walking Skeleton* + early DR validation and 46.3k RPS load test before building remaining services):

- [x] **M1: Foundations, Network/Edge, Service Quotas, and Observability Skeleton** (`foundation`, `network-vpc`, `edge-routing`, `observability-security` skeleton, `perf-opt` environment)
- [x] **M2: Data Layer and DR Failover GameDay** (`data-aurora-global`, `data-valkey-dynamodb` + RPO/RTO verification runbook)
- [x] **M3: Thin Vertical Slice** (`compute-ecs-fargate` on ECS Fargate ARM64 Graviton + Batch Upsert worker + k6 load test for 38.5–41.2k RPS)
- [x] **M4: Full Compute Layer and Canary** (13 isolated services across 5 ECS Fargate ARM64 clusters, LiveOps AppConfig, Transactional Outbox and 3rd-party reconciliation workers, autoscaling up to 273 tasks, and CodeDeploy Canary deployments with automatic rollback)
- [x] **M5: Full Observability, Chaos Engineering (FIS), and Environments** (X-Ray Tail-Based Sampling, SLO Burn Rate, AWS FIS, integration of `shared-services`, `dev`, `staging`, `perf-opt`, `prod`)
- [x] **M6: Automated ISO 27001 Compliance Monitoring and WORM Log Archive** (`log-archive` and `security-tooling` accounts, S3 Object Lock in Compliance mode for 365 days, SCPs protecting logs and S3, AWS Config Conformance Pack ISO 27001, AWS Security Hub)

---

## 2. Key Parameters and Operational Goals (SLA / SLO)

| Parameter | Target Value | Real Architecture Performance |
| :--- | :--- | :--- |
| **User Scale** | 134.0M MAU / 11.6M DAU | ~96k–103k Concurrent Users (CCU) |
| **Peak Traffic (Peak RPS)** | 43,215 RPS (model) | **46,313 RPS** (*Sizing Envelope*) |
| **External SLI (Availability)** | **≥ 99.5%** (max 216 min/month) | Internal SLO: `/payments` **99.99%**, `/auth` **99.95%**, `/stats` **99.90%** |
| **Recovery Point Objective (RPO)** | **≤ 5 minutes** | **< 5 seconds** (Aurora Global DB + DynamoDB Global Tables + SQS) |
| **Recovery Time Objective (RTO)** | **≤ 15 minutes** | **~6 minutes 30 seconds** (Warm Standby + Route 53 ARC) |
| **AWS Regions (GDPR)** | EEA Only | Primary: **`eu-central-1`** (Frankfurt) \| DR: **`eu-west-1`** (Ireland) |

---

## 3. Architecture Overview and Supported Games

The architecture relies on proven AWS managed services (*boring technology*) with rigorous *blast radius* isolation per game and per business path (`/stats` 89%, `/auth` 9.4%, `/payments` 1.6%):

* **Foundations & Governance:** **AWS Organizations** (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`), **SCPs** blocking non-EU regions, **IAM OIDC** for GitHub Actions, **Multi-Region AWS KMS** keys (including a dedicated key for GDPR Art. 17 *Crypto-Shredding* and an asymmetric ES256 key for signing JWT tokens per ADR-006), and automated **AWS Service Quotas** scaling (e.g., 10k Fargate vCPUs per region).
* **Global Edge & Routing:** **AWS Global Accelerator** (Anycast IP) controlled by **Route 53 ARC** (region failover in <30s without DNS TTL dependency) and **Amazon CloudFront + AWS WAFv2** (rate limiting, OWASP / Log4j protection, Origin Failover) for *Dienekes Plaza Web*.
* **Compute Layer:** **Amazon ECS on AWS Fargate (ARM64 / Graviton)** divided into 5 clusters and **13 isolated services** (separate resource pools and autoscaling for `/stats`, `/auth`, `/payments`, and `web`).
* **Data & Caching Layer:**
  * **API #1** (*Pythodorus 3* — 75M MAU): **Aurora PostgreSQL** (`db.r8g.16xlarge`) + **ElastiCache Valkey** (6 shards).
  * **API #2** (*Theognis per Megara* — 1M MAU): **Aurora PostgreSQL** (`db.r8g.xlarge`) + **ElastiCache Valkey** (1 shard).
  * **API #3** (*Agrippa Mosa* + *Agrippa Mosa 2* — 52M MAU): **Aurora PostgreSQL** (`db.r8g.12xlarge`) + **ElastiCache Valkey** (4 shards).
  * **API #4** (*Dienekes Plaza* Android + Web — 6M MAU): **Aurora MySQL** (`db.r8g.4xlarge`) + **ElastiCache Valkey** (2 shards).
  * All clusters protected by **Amazon RDS Proxy** (RW/RO endpoints) and supported by **DynamoDB Global Tables** (`/auth` sessions) and **Amazon SQS** (*Write-Behind* buffering for `/stats` and 3rd-party reconciliation for `/payments`).
* **LiveOps & Safe Continuous Delivery:**
  * **AWS AppConfig:** dynamic gameplay balance control and *Load Shedding* mechanism (changing congestion thresholds on the fly without container restarts).
  * **AWS CodeDeploy (ECS Canary):** progressive canary deployments (`10% -> 50% -> 100%` in `ECSCanary10Percent5Minutes` mode) with automatic rollback within 15 seconds of SLI error budget violation.

---

## 4. Repository Structure and Key Locations

```text
.
├── .ai/
│   └── prompts/                       # Versioned prompts (Prompt-as-Code) for subsequent Milestones (M1–M5)
├── docs/                              # Single Source of Truth (Architecture, Sizing, Governance, Runbooks)
│   ├── requirements/
│   │   └── nfr-baseline.md            # Raw business requirements, game metrics, and SLA/DR goals
│   ├── capacity-planning/
│   │   └── sizing-model/              # Performance model split across 12 files (01-... to 12-...)
│   ├── hld/
│   │   └── architecture.md            # High-Level Design, flow diagrams, and Warm Standby model
│   ├── lld/
│   │   └── module-contracts.md        # Module input/output contracts and state layer division
│   ├── governance/
│   │   ├── cidr-plan.md               # IPAM addressing plan (/16 per VPC) for all AWS accounts
│   │   ├── tagging-policy.md          # Mandatory tags and resource naming conventions
│   │   └── iso27001-compliance-framework.md # ISO 27001:2022 compliance framework and SoA matrix
│   ├── adr/
│   │   └── ADR-001.md ... ADR-012.md  # Architecture Decision Records register
│   └── runbooks/                      # Permanent SRE operational procedures (M1–M6, DR GameDay, Load Test, FIS Go-Live)
│       ├── m1-foundation-network-observability.md  # [M1] Foundations, network, edge, limits, and monitoring
│       ├── dr-failover-gameday.md                  # [M2] Data layer and RPO/RTO verification
│       ├── load-testing-46k-rps.md                 # [M3/M4] `/stats` slice and full 46.3k RPS peak with Canary
│       ├── chaos-fis-and-go-live-checklist.md      # [M5] FIS scenarios, X-Ray, and PRR gate
│       ├── iso27001-audit-evidence-extraction.md   # [M6] ISO 27001 evidence extraction and WORM S3 Object Lock
│       └── milestones-deployment-guide.md          # Step-by-step end-to-end deployment guide
├── modules/                           # Reusable OpenTofu / Terraform modules
│   ├── foundation/                    # [M1/M4/M6] AWS Organizations, SCP, Multi-Region KMS, ES256 JWT, Service Quotas
│   ├── network-vpc/                   # [M1] VPC /16 (core-gaming, standard-gaming), 3 AZs, 9 subnets, NAT, Endpoints
│   ├── edge-routing/                  # [M1] Global Accelerator, Route 53 ARC, CloudFront, AWS WAFv2
│   ├── observability-security/        # [M1/M5/M6] AMP, AMG, SNS, X-Ray, SLO Burn Rate, FIS, Config, Security Hub
│   ├── data-aurora-global/            # [M2] Aurora Global Database (PG/MySQL), I/O-Optimized, RDS Proxy
│   ├── data-valkey-dynamodb/          # [M2/M4] ElastiCache Valkey, DynamoDB Global Tables, SQS Write-Behind & Reconciliation
│   └── compute-ecs-fargate/           # [M3/M4] ECS clusters, Fargate ARM64, ALB Routing, AppConfig LiveOps, CodeDeploy Canary
├── environments/                      # Environment configurations with isolated state layers
│   ├── shared-services/               # ECR, CI/CD, Managed Grafana
│   ├── dev/                           # Development environment and Ephemeral PRs (5% scale)
│   ├── staging/                       # Pre-production gate with active DR (15% scale)
│   ├── perf-opt/                      # 1:1 production fidelity copy (active database for M1–M4)
│   └── prod/                          # Production environment (Frankfurt + Ireland)
├── scripts/                           # Helper tools (DR GameDay tests, k6 load tests, sample app)
├── Makefile                           # Automation for formatting, validation, and security scanning
└── README.md                          # This file
```

---

## 5. Layer Deployment Order and Terraform Commands per Milestone

Infrastructure deployment is executed sequentially across 4 independent state layers (*State Layers*), eliminating circular dependencies. All steps for M1–M4 stages are executed within the `environments/perf-opt` reference environment directory:

```bash
cd environments/perf-opt
terraform init
terraform validate
```

### Step 1 — Milestone 1 (M1): Foundations, Network/Edge, and Observability Skeleton
- **Modules:** `modules/foundation`, `modules/network-vpc`, `modules/edge-routing`, `modules/observability-security`
- **Operational Runbook:** [`docs/runbooks/m1-foundation-network-observability.md`](docs/runbooks/m1-foundation-network-observability.md)
- **Deployment Command (Standard):**
  ```bash
  terraform apply \
    -target=module.foundation \
    -target=module.vpc_core_gaming_primary \
    -target=module.vpc_standard_gaming_primary \
    -target=module.vpc_core_gaming_dr \
    -target=module.vpc_standard_gaming_dr \
    -target=module.edge_routing \
    -target=module.observability_security
  ```
- *Flags for AWS emulator:* add `-var="enable_service_quotas=false" -var="enable_dr_replicas=false" -var="manage_default_security_group=false"`.

### Step 2 — Milestone 2 (M2): Data Layer and DR GameDay Test
- **Modules:** `modules/data-aurora-global`, `modules/data-valkey-dynamodb` + Kinesis/CloudWatch Metric Streams
- **Operational Runbook:** [`docs/runbooks/dr-failover-gameday.md`](docs/runbooks/dr-failover-gameday.md)
- **Deployment Command:**
  ```bash
  terraform apply \
    -target=module.aurora_global \
    -target=module.valkey_dynamodb \
    -target=aws_cloudwatch_metric_stream.amp_stream \
    -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
    -target=aws_iam_role.metric_stream_role \
    -target=aws_iam_role.firehose_amp_role \
    -target=aws_s3_bucket.amp_firehose_backup
  ```
- **DR Verification:** execute `./../../scripts/dr-gameday/dr-failover.sh` and verify RTO ≤ 15 min and RPO ≤ 5 s.

### Step 3 — Milestone 3 (M3): Thin Vertical Slice (`/stats` at 41.2k RPS)
- **Modules:** `modules/compute-ecs-fargate` (API #1 and API #3 clusters, `stats_batch_upsert` worker)
- **Operational Runbook:** [`docs/runbooks/load-testing-46k-rps.md`](docs/runbooks/load-testing-46k-rps.md) (Section 3)
- **Deployment Command:**
  ```bash
  terraform apply \
    -target=module.compute_ecs[\"api_1\"] \
    -target=module.compute_ecs[\"api_3\"]
  ```
- **Load Verification:** `./../../scripts/load-test/run-load-test.sh` with `export TEST_MODE="stats"`.

### Step 4 — Milestone 4 (M4): Full Compute Layer and Canary Deployments
- **Modules:** `modules/compute-ecs-fargate` (complete 13 services across 5 clusters, Outbox and Reconciliation workers, AWS AppConfig LiveOps, AWS CodeDeploy Canary)
- **Operational Runbook:** [`docs/runbooks/load-testing-46k-rps.md`](docs/runbooks/load-testing-46k-rps.md) (Sections 4–6)
- **Deployment Command:**
  ```bash
  terraform apply \
    -target=module.compute_ecs \
    -var="enable_canary_deployment=true"
  ```
- **Load Verification & LiveOps:** full 46,313 Peak RPS (`export TEST_MODE="full"`), on-the-fly AppConfig parameter adjustments, and CodeDeploy rollback simulation in <15s.

### Step 5 — Milestone 5 (M5): Chaos FIS, Observability, and Environment Expansion
- **Modules:** `modules/observability-security` (X-Ray Tail-Based Sampling, SLO Burn Rate alarms, AWS FIS experiments), AWS account orchestration
- **Operational Runbook:** [`docs/runbooks/chaos-fis-and-go-live-checklist.md`](docs/runbooks/chaos-fis-and-go-live-checklist.md) and [`docs/runbooks/milestones-deployment-guide.md`](docs/runbooks/milestones-deployment-guide.md)
- **Deployment Command in `perf-opt` and all accounts:**
  ```bash
  # 1. Apply full Observability & FIS module in perf-opt
  terraform apply -target=module.observability_security

  # 2. Propagate to subsequent environments
  cd ../shared-services && terraform init && terraform apply -auto-approve
  cd ../dev && terraform init && terraform apply -var="enable_service_quotas=false" -auto-approve
  cd ../staging && terraform init && terraform apply -auto-approve
  cd ../prod && terraform init && terraform apply -var="enable_canary_deployment=true" -auto-approve
  ```

### Step 6 — Milestone 6 (M6): Automated ISO 27001 Compliance Monitoring and WORM Log Archive
- **Modules:** `modules/foundation` (`log-archive` and `security-tooling` accounts, SCP guardrails), `modules/observability-security` (AWS Config Conformance Pack ISO 27001, AWS Security Hub)
- **Operational Runbook:** [`docs/runbooks/iso27001-audit-evidence-extraction.md`](docs/runbooks/iso27001-audit-evidence-extraction.md)
- **Deployment Command:**
  ```bash
  # 1. Expand organization with security accounts and SCP guardrails
  cd environments/shared-services
  terraform apply -target=module.foundation

  # 2. Deploy AWS Config Conformance Pack and Security Hub
  cd ../perf-opt
  terraform apply -target=module.observability_security -var="enable_compliance_framework=true"
  ```
- **Audit Verification:** generate ISO 27001 compliance report in < 1 person-hour per audit runbook.

---

## 6. Load Testing Execution Guide (Milestone 3 & 4)

After applying the infrastructure in the `perf-opt` environment, perform the following steps to empirically verify the architecture:

### A. Full Ecosystem Test at 46,313 Peak RPS (Milestone 4):
The test runs a full traffic simulation across all 13 services simultaneously (`/stats` 41.2k RPS, `/auth` 4.3k RPS, `/payments` 741 RPS, `web` 375 RPS):

```bash
# 1. Navigate to environment directory and verify ALB outputs
cd environments/perf-opt
terraform output all_alb_dns_names

# 2. Run full k6 test (Full Compute Envelope)
cd ../..
export TEST_MODE="full"
./scripts/load-test/run-load-test.sh
```

### B. Vertical `/stats` Slice Test at 41.2k RPS (Milestone 3 — Thin Slice):
Test focused exclusively on verifying the *Cache-Aside + Write-Behind* pattern across the two largest API #1 and API #3 clusters:

```bash
export TEST_MODE="stats"
./scripts/load-test/run-load-test.sh
```

### C. LiveOps & Load Shedding (AWS AppConfig) and CodeDeploy Canary Verification:
Detailed instructions for dynamic on-the-fly congestion parameter modifications (without container restarts) and simulation of automatic canary rollback upon SLI error budget violation are available in the operational runbook:
- **`docs/runbooks/load-testing-46k-rps.md`**
