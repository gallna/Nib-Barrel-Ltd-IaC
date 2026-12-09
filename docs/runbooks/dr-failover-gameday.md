# Runbook: Milestone 2 (M2) — Data Layer and DR Failover GameDay Procedure (RTO ≤ 15 min)

* **Milestone:** M2 (`.ai/prompts/m2-data-layer-dr-gameday.md`)
* **Owner:** Core Platform Squad, Database/Data Engineers & Observability/SRE
* **Environment:** `environments/perf-opt` (1:1 production representation) and `environments/prod`
* **State Layers:** `02-data-stateful` (`module.aurora_global`, `module.valkey_dynamodb`, CloudWatch Metric Stream)
* **Operational Targets:** **RPO ≤ 5 seconds** (real-world < 1 s), **RTO ≤ 15 minutes** (target: ~6 min 30 s)

---

## 1. Objective and Architectural Scope

This procedure defines the steps for deploying the data layer (`02-data-stateful`) and executing regular emergency drills (**DR GameDay**) involving a controlled switch of all gaming traffic from the primary region (**Frankfurt `eu-central-1`**) to the standby region (**Ireland `eu-west-1`**).

### Data Layer Architecture:
1. **Amazon Aurora Global Database (`modules/data-aurora-global`):**
   - 4 dedicated clusters (API #1 PostgreSQL `db.r8g.16xlarge`, API #2 PostgreSQL `db.r8g.xlarge`, API #3 PostgreSQL `db.r8g.12xlarge`, API #4 MySQL `db.r8g.4xlarge`).
   - **I/O-Optimized** mode (`aurora-iopt1`) with physical replication at the NVMe storage layer level (replication latency < 100 ms).
   - **Amazon RDS Proxy** (RW/RO endpoint pool) in front of each cluster, absorbing Fargate container connection spikes and protecting instances from saturation during failover.
2. **Amazon ElastiCache Valkey (`modules/data-valkey-dynamodb`):**
   - Clusters in *Cluster Mode Enabled* (API #1: 6 shards, API #2: 1 shard, API #3: 4 shards, API #4: 2 shards) with automatic multi-AZ failover.
   - Valkey in the standby region is *cold* (no continuous cross-region replication due to cost and GDPR considerations).
3. **Amazon DynamoDB Global Tables:**
   - Stateless `/auth` refresh tokens replicated multi-region in real time.
4. **Amazon SQS:**
   - *Write-Behind* buffering for `/stats` (41.2k RPS) and asynchronous reconciliation for `/payments`.
5. **Observability Streams:**
   - CloudWatch Metric Stream -> Kinesis Data Firehose -> Amazon Managed Prometheus (AMP) for RDS, ElastiCache, DynamoDB, and SQS metrics.

---

## 2. Prerequisites and Preparation

1. **Deployed Milestone 1:**
   - VPCs in both regions (`eu-central-1` and `eu-west-1`).
   - `isolated data` subnets defined per `docs/governance/cidr-plan.md`.
   - Multi-Region KMS keys active in both regions.
2. **Operational Tools:**
   - AWS CLI v2 with permissions for `rds:FailoverGlobalCluster`, `route53recoverycontrolconfig:*`, `elasticache:*`.
   - Operational scripts in `scripts/dr-gameday/` (`dr-failover.sh`, `arc-routing-switch.sh`) with execute permissions (`chmod +x scripts/dr-gameday/*.sh`).
   - Access to Amazon Managed Grafana (AMG) dashboards for monitoring RPO/RTO metrics.

---

## 3. Data Layer Deployment Commands (Terraform Apply M2)

Navigate to the target environment directory:

```bash
cd environments/perf-opt
```

### Option A: Deployment to a Real AWS Account (Standard)

```bash
# 1. Validate configuration
terraform init
terraform validate

# 2. Plan M2 data layer deployment
terraform plan \
  -target=module.aurora_global \
  -target=module.valkey_dynamodb \
  -target=aws_cloudwatch_metric_stream.amp_stream \
  -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
  -target=aws_iam_role.metric_stream_role \
  -target=aws_iam_role.firehose_amp_role \
  -target=aws_s3_bucket.amp_firehose_backup \
  -out=m2.tfplan

# 3. Apply state layer 02-data-stateful
terraform apply m2.tfplan
```

### Option B: Deployment with Service Quotas Disabled / Local Emulator

```bash
terraform apply \
  -target=module.aurora_global \
  -target=module.valkey_dynamodb \
  -target=aws_cloudwatch_metric_stream.amp_stream \
  -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
  -target=aws_iam_role.metric_stream_role \
  -target=aws_iam_role.firehose_amp_role \
  -target=aws_s3_bucket.amp_firehose_backup \
  -var="enable_service_quotas=false" \
  -var="enable_dr_replicas=false" \
  -var="manage_default_security_group=false"
```

---

## 4. Pre-GameDay Verification (Pre-Flight Checks)

Before initiating the failure scenario, check replication status and component health:

```bash
# 1. Verify Global Database status and replication lag (RPO < 5s)
aws rds describe-global-clusters \
  --global-cluster-identifier "aurora-perf-opt-api_1-global" \
  --query "GlobalClusters[*].{Id:GlobalClusterIdentifier,Status:Status,Members:GlobalClusterMembers[*].{ClusterArn:DBClusterArn,IsWriter:IsWriter}}"

# 2. Check CloudWatch AuroraGlobalDBReplicationLag metric (< 1000 ms)
aws cloudwatch get-metric-statistics \
  --namespace "AWS/RDS" \
  --metric-name "AuroraGlobalDBReplicationLag" \
  --dimensions Name=DBClusterIdentifier,Value=aurora-perf-opt-api_1-primary \
  --start-time "$(date -u -d '10 minutes ago' +%FT%TZ)" \
  --end-time "$(date -u +%FT%TZ)" \
  --period 60 \
  --statistics Maximum \
  --region eu-central-1

# 3. Check RDS Proxy status
aws rds describe-db-proxies \
  --region eu-central-1 \
  --query "DBProxies[*].{Name:DBProxyName,Status:Status,Endpoint:Endpoint}"

# 4. Check DynamoDB Global Table status
aws dynamodb describe-table \
  --table-name "auth-sessions-perf-opt" \
  --region eu-central-1 \
  --query "Table.Replicas[*].{Region:RegionName,Status:ReplicaStatus}"
```

---

## 5. Emergency Failover Procedure (GameDay Execution)

This procedure simulates the total loss of the primary `eu-central-1` region.

### Step 1: Declare GameDay Start and Verify Alarms
- Start stopwatch at T=0:00.
- Check AMG dashboard (*Regional Resilience & DR*).
- Log procedure start in the SRE channel `#gameday-incidents`.

### Step 2: Promote Aurora Clusters in Standby Region (`eu-west-1`)
Run the dedicated failover script for all 4 databases:

```bash
# Initialize Global Cluster failover to eu-west-1
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_1-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_2-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_3-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_4-global"
```

*Expected duration:* **1–2 minutes**. Clusters in `eu-west-1` become *Writer* instances (`IsWriter: true`).

### Step 3: Progressive Ramp-Up for Cold Valkey Cache
