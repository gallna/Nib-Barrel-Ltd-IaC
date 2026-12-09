# Runbook: Milestone 3 & 4 (M3–M4) — 41.2k–46.3k RPS Load Tests, LiveOps, and Canary Deployments

* **Milestones:** M3 (`.ai/prompts/m3-thin-vertical-slice-stats.md`) & M4 (`.ai/prompts/m4-full-compute-canary.md`)
* **Owner:** Core Platform Squad, Application Engineers & Observability/SRE
* **Environment:** `environments/perf-opt` (1:1 production representation)
* **State Layers:** `03-compute-apps` (`module.compute_ecs`, `modules/compute-ecs-fargate`)

---

## 1. Objective and Architectural Scope

Milestones 3 and 4 deploy the compute layer across **Amazon ECS on AWS Fargate ARM64 (Graviton)** clusters:

### Stage Breakdown:
1. **Milestone 3 (Thin Vertical Slice):**
   - Deployment of the vertical slice exclusively for the `/stats` path on clusters generating >95% of traffic: **API #1 (*Pythodorus 3*)** and **API #3 (*Agrippa Mosa*)**.
   - Verification of the *Cache-Aside + Write-Behind* pattern: GET requests served from ElastiCache Valkey (< 2 ms), POST mutations buffered atomically in Amazon SQS and asynchronously written in batches (*Batch Upsert*, up to 500 records every 2 s) to the Aurora Writer instance.
   - k6 load test up to **38.5–41.2k RPS on `/stats`**.
2. **Milestone 4 (Full Compute Layer and Canary Deployments):**
   - Expansion to the complete ecosystem of **13 isolated services across 5 ECS clusters** (`api-1`, `api-2`, `api-3`, `api-4`, `web`).
   - Deployment of *Transactional Outbox* workers (`/payments` -> S3 BI Data Lake) and 3rd-party reconciliation workers (Google Play Billing).
   - Target Tracking autoscaling up to **273 peak Fargate tasks** (minimum 93 tasks).
   - Dynamic LiveOps and *Load Shedding* via **AWS AppConfig** (changing thresholds and parameters on the fly without container restarts).
   - Progressive canary deployments (**AWS CodeDeploy Canary 10% -> 50% -> 100%**) with automatic rollback within **< 15 s** upon SLI error budget violation (ADR-011).
   - Full ecosystem load test at **46,313 Peak RPS**.

### Peak Traffic Distribution in the Ecosystem (46,313 Peak RPS):

```text
+----------------------------------------------------------------------------------------------------------+
|                                        FULL ENVELOPE (46,313 Peak RPS)                                   |
+--------------------+---------------------+--------------------+--------------------+---------------------+
| Path / Domain      | Traffic Share       | Peak RPS           | Target SLO         | Target Latency      |
+--------------------+---------------------+--------------------+--------------------+---------------------+
| /stats             | 88.99%              | 41,219 RPS         | 99.90%             | p99 < 150 ms        |
| /auth              |  9.40%              |  4,355 RPS         | 99.95%             | p99 < 100 ms        |
| /payments          |  1.60%              |    741 RPS         | 99.99% (Critical)  | p99 < 400 ms        |
| Dienekes Web (BFF) |  0.81% (sub-channel)|    375 RPS         | 99.50%             | p99 < 250 ms        |
+--------------------+---------------------+--------------------+--------------------+---------------------+
```

---

## 2. Prerequisites and Application Image Build

1. **Deployed Milestones 1 and 2:**
   - Network, KMS, Service Quotas, Aurora Global Database, Valkey, DynamoDB, and SQS active in `perf-opt`.
2. **Build Reference Container (Sample Benchmark App):**
   The `scripts/load-test/app/` directory contains a Go reference app supporting OpenTelemetry, Valkey client, SQS, AppConfig, and `/stats`, `/auth`, `/payments`, and `/healthz` endpoints:
   ```bash
   cd scripts/load-test/app
   docker build -t sample-gaming-app:latest .
   cd ../../..
   ```

---

## 3. Milestone 3: Deployment and `/stats` Slice Test (41.2k RPS)

### Step 3.1: Terraform Apply Commands for Milestone 3
Deploying dedicated API #1 and API #3 clusters for the `/stats` slice and `stats_batch_upsert` worker:

```bash
cd environments/perf-opt

terraform init
terraform validate

# Targeted apply for Milestone 3 (API #1 and API #3)
terraform plan \
  -target=module.compute_ecs[\"api_1\"] \
  -target=module.compute_ecs[\"api_3\"] \
  -out=m3.tfplan

terraform apply m3.tfplan
```

*Version with custom container image or on emulator:*
```bash
terraform apply \
  -target=module.compute_ecs[\"api_1\"] \
  -target=module.compute_ecs[\"api_3\"] \
  -var="stats_container_image=sample-gaming-app:latest" \
  -var="enable_service_quotas=false" \
  -var="manage_default_security_group=false"
```

### Step 3.2: Verify Entry Points for M3
```bash
# Check backward-compatibility outputs for M3
terraform output stats_slice_alb_dns_names

# Probe healthz endpoint
API1_ALB=$(terraform output -json stats_slice_alb_dns_names | jq -r '.api_1')
curl -s -i "http://${API1_ALB}/healthz" | grep "200 OK"
```

### Step 3.3: Run `/stats` Load Test (Mode 'stats')
Simulating a peak of **41,219 RPS** targeted at the `/stats` path in API #1 and API #3:

```bash
export TEST_MODE="stats"
./scripts/load-test/run-load-test.sh
```

### Step 3.4: Milestone 3 Acceptance Criteria
- [ ] p99 latency for `/stats` < 150 ms (Valkey hit < 2 ms).
- [ ] `/stats` SLI availability ≥ 99.90%.
- [ ] SQS `stats` queue depth remains stable (the `stats_batch_upsert` worker flushes up to 500 events every 2 s).
- [ ] Zero connection errors in RDS Proxy.

---

## 4. Milestone 4: Deployment of Full Compute Layer (13 Services, AppConfig, Canary)

### Step 4.1: Terraform Apply Commands for Milestone 4
Deploying the complete set of 5 ECS clusters (`api-1`, `api-2`, `api-3`, `api-4`, `web`), 13 isolated services, Outbox and Payments Reconciliation workers, AWS AppConfig LiveOps application, and CodeDeploy Canary groups:

```bash
environments/perf-opt

# Plan full compute layer with canary enabled
terraform plan \
  -target=module.compute_ecs \
  -var="enable_canary_deployment=true" \
  -out=m4.tfplan

# Apply full compute ecosystem
terraform apply m4.tfplan
```

*Version without targets (full synchronization of `perf-opt` environment state):*
```bash
terraform apply -var="enable_canary_deployment=true"
```

### Step 4.2: Verify All 13 Services and ALB Entry Points
```bash
# Read all ALB addresses
terraform output all_alb_dns_names

# Probe all 5 entry points
ALB_NAMES=$(terraform output -json all_alb_dns_names)
for cluster in api_1 api_2 api_3 api_4 web; do
    dns=$(echo "${ALB_NAMES}" | jq -r ".${cluster}")
    echo -n "Probing ${cluster} (${dns})... "
    status=$(curl -s -o /dev/null -w "%{http_code}" "http://${dns}/healthz" || echo "FAIL")
    echo "[HTTP ${status}]"
done
```
