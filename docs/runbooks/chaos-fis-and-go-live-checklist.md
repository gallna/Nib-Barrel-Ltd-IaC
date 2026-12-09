# Runbook: Milestone 5 (M5) — Chaos Engineering (AWS FIS), Observability, and Production Readiness Review

* **Milestone:** M5 (`.ai/prompts/m5-chaos-fis-environments.md`)
* **Owner:** Observability/SRE Squad, Core Platform Squad, Security & Compliance
* **Environments:** `environments/shared-services`, `environments/dev`, `environments/staging`, `environments/perf-opt`, `environments/prod`
* **State Layers:** `observability-security` (X-Ray, SLO Burn Rate, FIS, Synthetics) and orchestration of all AWS accounts

---

## 1. Objective and Architectural Scope

Milestone 5 concludes the production infrastructure deployment process:
1. **Advanced Observability (`modules/observability-security`):**
   - **AWS X-Ray Tail-Based Sampling:** 100% sampling for errors (HTTP 5xx) and slow requests (p99 SLO breaches) and 0.5% sampling for normal traffic (ADR-010).
   - **SLO Burn Rate Alerting:** multi-window alarms for overall SLI (≥ 99.5%) and critical `/payments` (SLO 99.99%, SEV-1 upon burning 14.4x of the budget in a 5-minute window).
   - **Synthetic Canaries (AWS Synthetics):** periodic health endpoint probing across all zones.
2. **Chaos Engineering (AWS FIS):**
   - Automated experiments verifying architecture resilience under peak load of **46,313 Peak RPS** (AZ outage, database failover, Valkey shard restart, 3rd-party degradation, full region outage).
3. **Multi-Environment Deployment (`environments/`):**
   - Expansion of the full environment chain per the scale matrix in Section 10: `shared-services`, `dev` (5% scale), `staging` (15% scale, 1:1 DR architecture), `perf-opt` (100% scale for load testing), `prod` (100% scale with dual region and strict SCPs).

---

## 2. Environment Deployment (Terraform Apply for All Accounts)

Deployment follows the promotion chain:

### Step 2.1: Tooling Environment (`shared-services`)
Contains global ECR registries, IAM OIDC for GitHub Actions, and central monitoring instances:

```bash
cd environments/shared-services
terraform init
terraform validate
terraform apply -auto-approve
```

### Step 2.2: Development Environment (`dev` — 5% Scale)
Environment for rapid PR validation and team integration (Service Quotas and DR replicas disabled):

```bash
cd environments/dev
terraform init
terraform validate
terraform apply \
  -var="enable_service_quotas=false" \
  -var="enable_dr_replicas=false" \
  -var="manage_default_security_group=false"
```

### Step 2.3: Pre-production Environment (`staging` — 15% Scale)
Architectural 1:1 copy of the production environment with active DR region (`eu-west-1`):

```bash
cd environments/staging
terraform init
terraform validate
terraform apply
```

### Step 2.4: Performance Environment (`perf-opt` — 100% Scale)
Active base for regular 46.3k RPS load tests, FIS GameDays, and benchmarks:

```bash
cd environments/perf-opt
terraform init
terraform validate
terraform apply -var="enable_canary_deployment=true"
```

### Step 2.5: Production Environment (`prod` — 100% Scale)
Production with full Service Quotas uplift (10k Fargate vCPUs), 5 ECS clusters (up to 273 tasks), and active Global Database replication:

```bash
cd environments/prod
terraform init
terraform validate
terraform apply -var="enable_canary_deployment=true"
```

---

## 3. AWS FIS Experiment Scenarios (Chaos Engineering)

FIS experiments are executed cyclically in `perf-opt` (weekly GameDay) and `prod` (monthly during maintenance windows).

### Experiment 1: Availability Zone Outage (AZ Blackhole)
* **Goal:** Simulate subnet isolation in zone `eu-central-1a` for 15 minutes during player peak traffic.
* **FIS Template:** `gm-perf-opt-fis-az-blackhole`
* **Run Experiment:**
```bash
TEMPLATE_ID=$(aws fis list-experiment-templates --query "experimentTemplates[?tags.Name=='gm-perf-opt-fis-az-blackhole'].id" --output text)
aws fis start-experiment --experiment-template-id "${TEMPLATE_ID}"
```
* **Expected Result:**
  - ALB immediately stops routing traffic to instances in `eu-central-1a`.
  - ECS Fargate tasks in `eu-central-1b` and `eu-central-1c` absorb 100% of the load.
  - ElastiCache Valkey and Aurora Global do not interrupt transactions.
  - External availability SLI drop: **< 0.05%** (invisible to players).

---

### Experiment 2: Aurora Database Writer Instance Failover
* **Goal:** Force a database leader node failure under `/payments` and `/stats` query pressure.
* **Execution:**
```bash
aws rds failover-db-cluster \
  --db-cluster-identifier "aurora-perf-opt-api_1-primary" \
  --region eu-central-1
```
* **Expected Result:**
  - Amazon RDS Proxy buffers incoming queries in its connection queue.
  - Replica promotion to Writer takes **< 15 seconds**.
  - HTTP 500 error count on API endpoints: **EXACTLY ZERO** (`Target 5xx = 0`).

---

### Experiment 3: Valkey Shard Loss + Progressive Ramp-Up
* **Goal:** Restart the main Valkey node and verify the *Cache-Aside* pattern under massive *Cache Miss*.
* **Execution:**
```bash
aws elasticache reboot-cache-cluster \
  --cache-cluster-id "valkey-perf-opt-api-1-0001-001" \
  --region eu-central-1
```
* **Expected Result:**
  - Cache-miss queries hit RDS Proxy (Reader Endpoint).
  - RDS Proxy connection pool prevents exceeding `max_connections` in PostgreSQL.
  - SQS buffers POST writes, and applications apply exponential backoff with random jitter.

---

### Experiment 4: External Integration Latency Injection (Google Play API)
* **Goal:** Verify Circuit Breaker mechanism and asynchronous payment reconciliation queue.
* **Execution:** Simulate 5-second latency and 503 errors on the payment integration port:
```bash
API1_ALB=$(cd environments/perf-opt && terraform output -json all_alb_dns_names | jq -r '.api_1')
curl -s "http://${API1_ALB}/v1/payments/simulate-upstream-outage?latency=5s&error_rate=50"
```
* **Expected Result:**
  - After 5 failed transactions, the Circuit Breaker trips.
  - Payments do not block HTTP threads — the client receives transaction acceptance confirmation (`HTTP 202 Accepted`), and the task is queued in `sqs-perf-opt-api_1-payments`.
  - The `payments_reconciliation` worker processes transactions in the background.

---

### Experiment 5: Full Region Failover (Route 53 ARC)
* **Goal:** Switch 100% of traffic from Frankfurt to Ireland per runbook `docs/runbooks/dr-failover-gameday.md`.
* **Execution & Criteria:** RTO < 15 minutes, RPO < 5 seconds.
