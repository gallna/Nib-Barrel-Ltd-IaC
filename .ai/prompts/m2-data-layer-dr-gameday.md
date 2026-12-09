Act as a Principal Cloud Architect and Senior DevOps Engineer. Continue building the IaC repository (Terraform / OpenTofu), implementing EXCLUSIVELY **Milestone 2 (M2)**.

### Context (Single Source of Truth)
Read ONLY the following files (plus the previously generated `outputs.tf` from `00-foundation`, `01-network-edge`, and `observability-security` layers):
- `docs/lld/module-contracts.md`
- `docs/hld/architecture.md`
- `docs/requirements/nfr-baseline.md`
- `docs/adr/ADR-001.md` (Multi-Region Warm Standby)
- `docs/adr/ADR-004.md` (Aurora Global Database I/O-Optimized and RDS Proxy)
- `docs/adr/ADR-005.md` (Write-Behind: Valkey + SQS for `/stats`)
- `docs/adr/ADR-006.md` (DynamoDB Global Tables and ES256 keys for `/auth`)
- `docs/adr/ADR-007.md` (ACID and Transactional Outbox for `/payments`)
- `docs/adr/ADR-009.md` (Crypto-Shredding GDPR Art. 17)
- `docs/capacity-planning/04-data-caching-connections.md`
- `docs/capacity-planning/05-critical-business-paths.md`
- `docs/capacity-planning/06-external-integrations-resilience.md`
- `docs/capacity-planning/07-resilience-ha-dr.md`
- `docs/capacity-planning/08-security-gdpr-bi-liveops.md`

### Milestone 2 (M2) Scope: Data Layer (`02-data-stateful`) and DR GameDay Runbook
1. Implement `data-aurora-global`: **4 dedicated Amazon Aurora Global Database clusters** (3x PostgreSQL, 1x MySQL for API #1–#4) on Graviton instances (`db.r8g` / `db.r7g`) in **I/O-Optimized** mode (`eu-central-1` -> `eu-west-1`, real-world RPO < 5 s) along with dedicated **Amazon RDS Proxy** instances in front of each cluster.
2. Implement `data-valkey-dynamodb`:
   - **Amazon ElastiCache (Valkey)** clusters in *Cluster Mode Enabled* and **Amazon SQS** queues for *Write-Behind* (41.2k RPS for `/stats`).
   - **Amazon DynamoDB Global Tables** for `/auth` (refresh tokens, 4.3k RPS) and reconciliation tables/queues for 3rd-party integration and *Transactional Outbox* (`/payments`, 741 RPS).
   - BI pipeline resources (**Amazon Data Firehose -> S3 Iceberg -> Athena**) and KMS encryption for *Crypto-Shredding*.
3. Hook up Aurora, RDS Proxy, Valkey, DynamoDB, and SQS metrics to AMP/AMG from M1.
4. Wire up the `02-data-stateful` layer into `perf-opt` and create:
   - Automated scripts in `scripts/dr-gameday/`.
   - A permanent operational runbook in **`docs/runbooks/dr-failover-gameday.md`** describing step-by-step verification of the **RTO ≤ 15 min (~6.5 min)** target using **AWS Systems Manager + Route 53 ARC** and the *Progressive Ramp-Up* procedure for cold Valkey caches (Section 7).
   - Update to the `terraform apply` sequence in `README.md`.

### Execution Rules
- Instance classes, IOPS/memory parameters, and retention periods must strictly follow the documentation.
- Run local validation (`fmt`, `validate`, `tflint` / `checkov`).
- Summarize created files and execution steps for **DR Failover GameDay** post-`terraform apply`, and STOP.
