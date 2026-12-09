## Section 10: Environment Strategy (Dev, Staging, Perf/Opt 1:1) and Test Data Management

### 10.1. AWS Account-Level Isolation (*AWS Organizations & Control Tower*)

Keeping test and production environments in a single AWS account (even in separate VPCs) is a **critical anti-pattern** at this scale. A 46k RPS load test in the same account would exhaust concurrent Fargate task limits, AWS API throughput, and Elastic IP pools, blocking production autoscaling.

We establish a structured hierarchy in **AWS Organizations** with central logging via **AWS IAM Identity Center (SSO)**:

1. **`gaming-shared-services` (Platform account):** central **Amazon ECR** image registry, CI/CD pipelines, Terraform artifacts, private modules, and **Amazon Managed Grafana**.
2. **`gaming-security-audit` (Audit account):** immutable **CloudTrail** logs, S3 Object Lock compliance archives (GDPR), and central AWS Security Hub (no write access for developers).
3. **`gaming-dev` (Developer account):** shared integration environment for game developers and automated *Ephemeral PR Environments*.
4. **`gaming-staging` (Pre-production account):** quality *Release Gate* prior to any production deployment.
5. **`gaming-perf-opt` (Optimization and Chaos Engineering account):** full-scale **1:1 production fidelity environment** (including the DR region `eu-west-1`).
6. **`gaming-load-gen` (Load generator account):** isolated account from which we run distributed load generators (k6 / Locust) so that test traffic traverses the public Internet, Global Accelerator, CloudFront, and WAF exactly like real player traffic.
7. **`gaming-prod` (Production account):** access exclusively via automated CI/CD pipelines and *Break-Glass* emergency procedures for on-call SREs.

---

### 10.2. Environment Configuration Comparison

All environments are built from the **same Terraform modules** — differing only in passed sizing variables (`tfvars`), eliminating bugs like "it worked on staging, but crashed on production due to a different RDS Proxy configuration".

| Parameter | Dev / Ephemeral (PR) | Staging (Pre-Prod) | Perf / Opt (1:1) | Production (Prod) |
| --- | --- | --- | --- | --- |
| **AWS Regions** | `eu-central-1` only (Single-Region) | `eu-central-1` + `eu-west-1` (Active DR) | `eu-central-1` + `eu-west-1` (1:1 DR) | `eu-central-1` + `eu-west-1` (1:1 DR) |
| **ECS Compute Scale** | Minimal (1 task each `0.5 vCPU / 1 GB`) | ~15% peak capacity (2 tasks/AZ) | **100% (identical to Prod: 93–273 tasks)** | **100% (93–273 tasks)** |
| **Database** | Aurora Serverless v2 (`0.5–4 ACU`, no replicas) | Small `db.r8g.large` instances + 1 replica | **Identical `db.r8g.16xlarge` classes etc.** | **Full `db.r8g.16xlarge` classes etc.** |
| **ElastiCache (Valkey)** | 1 small `cache.r7g.large` node (no clusters) | 1 shard + 1 replica (Cluster Mode) | **Identical topology (up to 6 shards)** | **Full topology (up to 6 shards)** |
| **Payments (3rd-Party)** | Local mocks / simulators | Google Play Sandbox / Stripe Test Mode | Latency simulator (WireMock / FIS) | Real Google Play / Web Gateways |
| **Lifespan** | PR: destroyed upon merge; Dev: 24/7 | Permanent (24/7) | Started on-demand / test schedule | Permanent (24/7) |

---

### 10.3. Perf / Opt (1:1) Environment — Performance and DR Testing Factory

With an unlimited budget, **Perf / Opt** is our most important insurance policy guaranteeing **SLI ≥ 99.5%**, **RPO ≤ 5 min**, and **RTO ≤ 15 min**:

1. **Full-Scale Load Testing (50k+ RPS):**
* From the `gaming-load-gen` account (distributed across several European regions, e.g., Paris, London, Stockholm), we launch a Fargate container cluster running **k6 / Locust**, reproducing the exact traffic profile: **89% `/stats`**, **9.4% `/auth`**, **1.6% `/payments`** at **46,313 RPS** (and up to **70,000 RPS** in *Stress Tests*, i.e., 150% of peak).
* Every major API code release, Aurora engine version upgrade, or SQL index modification must pass a 2-hour load test in **Perf/Opt** without exceeding the p99 latency budget.


2. **Automated Provisioning and Parking (FinOps / Hygiene):**
* Despite an unlimited budget, the automated CI/CD pipeline provisions the `Perf/Opt` environment for the duration of test windows (e.g., 3 times a week or prior to game releases) and idles surplus instances outside test windows, maintaining a clean infrastructure state without configuration drift.



---

### 10.4. Test Data Management (GDPR & Seeding 75M+ Accounts)

**Absolute Security and GDPR Rule:** We never take database dumps (`pg_dump` / `mysqldump` / snapshots) of production databases into Dev, Staging, or Perf/Opt environments — even after anonymization (risk of exposing encryption keys, payment tokens, or flaws in masking scripts).

1. **Synthetic Data Generation (Data Seeding Pipeline):**
* We prepare a dedicated script/tool (run as a one-off AWS Batch / ECS Task) that populates databases in **Perf/Opt** with realistic data distributions at production scale:
* **75 million** synthetic player profiles for `aurora-api-1` (*Pythodorus 3*),
* **52 million** profiles for `aurora-api-3` (*Agrippa Mosa* + *Mosa 2*),
* **6 million** profiles for `aurora-api-4` (*Dienekes Plaza* Android + Web),
* **1 million** profiles for `aurora-api-2` (*Theognis per Megara*).


* This allows testing true SQL query performance, B-Tree index sizing, `pg_partman` partitioning behavior, and database promotion time during failover across multi-terabyte dataset volumes.


2. **Deterministic Test Accounts:**
* Every non-production environment receives a fixed set of **10,000 deterministic test accounts** (with known identifiers and predefined inventory state), used by automated E2E tests in CI/CD pipelines and mobile game QA testers.



---

### 10.5. Batch Parameters for Terraform / Gemini CLI (Section 10)

```hcl
locals {
  aws_accounts = {
    shared_services = { email_alias = "aws-shared",   purpose = "ECR, CI/CD, Grafana" }
    security_audit  = { email_alias = "aws-audit",    purpose = "CloudTrail, S3 Object Lock" }
    dev             = { email_alias = "aws-dev",      purpose = "Dev & Ephemeral PR envs" }
    staging         = { email_alias = "aws-staging",  purpose = "Pre-prod release gate" }
    perf_opt        = { email_alias = "aws-perf",     purpose = "1:1 Scale Load & Chaos Testing" }
    load_gen        = { email_alias = "aws-loadgen",  purpose = "Distributed k6/Locust generators" }
    prod            = { email_alias = "aws-prod",     purpose = "Production EU (Frankfurt + Ireland)" }
  }

  env_scaling_profiles = {
    dev      = { scale_factor = 0.05, multi_region = false, db_mode = "serverless-v2" }
    staging  = { scale_factor = 0.15, multi_region = true,  db_mode = "provisioned-small" }
    perf_opt = { scale_factor = 1.00, multi_region = true,  db_mode = "provisioned-prod-parity" }
    prod     = { scale_factor = 1.00, multi_region = true,  db_mode = "provisioned-prod-parity" }
  }

  synthetic_seed_volumes = {
    api_1 = 75000000
    api_2 = 1000000
    api_3 = 52000000
    api_4 = 6000000
  }
}
```
