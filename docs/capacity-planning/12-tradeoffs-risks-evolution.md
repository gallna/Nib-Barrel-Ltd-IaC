## Section 12: Pragmatic Trade-offs, Risks, and Evolution Path

### 12.1. Guarding Against *Over-Engineering* (KISS and YAGNI in Practice)

An unlimited budget often tempts teams to build a "conference architecture". However, every unnecessary layer of abstraction increases the risk of human error during an incident. Below are four deliberate renunciations:

| Rejected Technology | Chosen Alternative | Principal Engineer Rationale |
| --- | --- | --- |
| **Amazon EKS (Kubernetes)** | **Amazon ECS on AWS Fargate** | We have 13 stateless HTTP services/workers to run. EKS would require managing cluster upgrades, EC2 nodes, Ingress controllers, and CNI. Fargate removes this overhead from the team and simplifies task isolation. |
| **Multi-Region Active-Active SQL** | **Aurora Global Database (Warm Standby)** | With an RPO of 5 min and RTO of 15 min, distributed writes between Frankfurt and Ireland are unjustified. We avoid WAN consensus latency (~22 ms per payment write) and replication conflicts. |
| **Service Mesh (Istio / App Mesh)** | **ALB Path Routing + ECS Service Connect** | Our services do not form a deep microservices graph (they communicate primarily with the database, cache, and queue). A Service Mesh would add CPU/RAM overhead and complicate network debugging. |
| **Custom Kafka / Elasticsearch Cluster** | **SQS / Firehose + Managed Prometheus** | Maintaining Kafka and OpenSearch at 46.3k RPS scale would require a dedicated team to tune partitions and JVM. Managed services scale out-of-the-box. |

---

### 12.2. Critical Operational Traps at 134M MAU Scale

Even the best-sized AWS infrastructure can be immobilized by flaws at the intersection of application code and databases. Here are 4 main risks and our mitigations:

1. **Blocking SQL Schema Migrations (*DDL Locks*):**
* *Risk:* Executing a standard `ALTER TABLE` or `CREATE INDEX` on a table with 75 million rows in `aurora-api-1` will lock write and read traffic for several minutes, destroying the monthly SLI error budget.
* *Mitigation:* We enforce `SET lock_timeout = '2s'` session settings in CI/CD prior to every migration (if the database fails to acquire a lock in 2 seconds, the migration safely aborts instead of building a queue of blocked queries) and exclusively use `CREATE INDEX CONCURRENTLY`.


2. **Snowball Effect Upon DR Switch (*Cold Cache Stampede*):**
* *Risk:* Switching traffic to Ireland (`eu-west-1`) with an empty Valkey cluster will send 41.2k `/stats` requests per second straight to the new Aurora *Writer* database.
* *Mitigation:* Mandatory *Request Coalescing (Singleflight)* mechanism in the API code and a 5-minute `/stats` traffic opening ramp (30% -> 60% -> 100%) controlled via AWS AppConfig.


3. **Account Quota and IP Address Exhaustion (*Silent Throttling*):**
* *Risk:* A sudden player spike following an update release hits default AWS account limits (e.g., concurrent Fargate task counts or exhausted SNAT ports on a NAT Gateway).
* *Mitigation:* `/16` networks (IPAM), private VPC endpoints for all AWS services (internal traffic bypasses NAT Gateways), and automated *Service Quotas* increases in Terraform code.


4. **System Clock Skew:**
* *Risk:* Our protections against *Replay Attacks* on `/stats` and `/payments` (HMAC validity window = 60 s) and short-lived JWT tokens might reject valid requests if container clocks drift relative to time servers.
* *Mitigation:* We use native **Amazon Time Sync Service** time synchronization (microsecond precision) and add a 10-second tolerance margin (*clock skew leeway*) during token verification.



---

### 12.3. Deployment Roadmap (8 Weeks to Production)

With 44 experienced engineers working in parallel across 6 squads (Section 11), we deploy the system in three controlled phases:

* **Phase 1: Foundations, Network, and Data Layer (Weeks 1–3)**
* Creation of the account hierarchy in AWS Organizations, configuration of VPC networks (`/16`), Global Accelerator, CloudFront, and Multi-Region KMS keys.
* Launch of Aurora Global Database, RDS Proxy, Valkey, and DynamoDB Global Tables clusters in `Staging` and `Perf/Opt` environments.
* Seeding `Perf/Opt` databases with synthetic data (**134 million test accounts**).


* **Phase 2: Compute Layer, 1:1 Testing, and DR *GameDay* (Weeks 4–6)**
* Deployment of all 13 ECS Fargate services, Canary pipelines (CodeDeploy), and the OpenTelemetry + Grafana observability stack.
* Execution of full-scale load tests at **50,000 – 70,000 RPS** in the `Perf/Opt` environment.
* Execution of a full **Disaster Recovery GameDay** exercise (Frankfurt failure simulation, measuring actual RTO < 15 min and RPO < 5 min, verifying Valkey warm-up).


* **Phase 3: Production Migration and Hardening to 99.95%+ (Weeks 7–8+)**
* Progressive switching of production game traffic (starting from the smallest *Theognis per Megara* on API #2, through API #4 and #3, up to *Pythodorus 3* on API #1) using Global Accelerator weights (5% -> 25% -> 100%).
* Launch of monthly **Chaos Engineering (AWS FIS)** tests in production and optimization of analytical queries in the S3 Iceberg / Athena data warehouse.



---

### 12.4. Ready Batch Prompt for Gemini CLI (Generating IaC Repository)

We now have a complete, mathematically coherent model of the entire infrastructure. The block below can be copied and pasted directly into **Gemini CLI** in the project's target directory to generate the OpenTofu/Terraform repository skeleton adhering to all decisions from Sections 1–12:

```text
Act as a Principal Cloud Architect. Generate a complete, production-grade OpenTofu / Terraform (v1.8+) repository for a multi-region AWS architecture (Primary: eu-central-1, DR: eu-west-1) supporting an ecosystem of 6 games (134M MAU, 46,313 Peak RPS, SLI >= 99.5%, RPO <= 5 min, RTO <= 15 min).

Required directory structure (isolated state layers):
1. modules/
   - network-vpc/ (VPC /16, 3 AZ, Public/Private/Isolated subnets, NAT Gateways with multiple EIPs, VPC Interface & Gateway Endpoints)
   - edge-routing/ (AWS Global Accelerator with Anycast IP, Route 53 ARC Routing Controls, CloudFront + S3 for Web, AWS WAF with rate-limiting)
   - data-aurora-global/ (Aurora Global Database PostgreSQL 16 & MySQL 8.0, Graviton db.r8g instances, aurora-iopt1, Backtrack, RDS Proxy RW/RO)
   - data-valkey-dynamodb/ (ElastiCache Valkey Cluster Mode Enabled Multi-AZ, DynamoDB Global Tables On-Demand with TTL, SQS queues + DLQ)
   - compute-ecs-fargate/ (ECS clusters, Fargate ARM64 2vCPU/4GB tasks, ALB Path-Based Routing for /v1/stats/*, /v1/auth/*, /v1/payments/*, CodeDeploy Canary 10% 5m, Scheduled + Target Tracking Autoscaling)
   - observability-security/ (KMS Multi-Region CMK, Secrets Manager 30d rotation, IAM Least Privilege Task Roles, CloudWatch Synthetics, SLO Multi-Window Burn Rate alarms)
2. environments/
   - shared-services/
   - dev/ (scale_factor = 0.05, Single-Region, Aurora Serverless v2)
   - staging/ (scale_factor = 0.15, Multi-Region DR)
   - perf-opt/ (scale_factor = 1.00, 1:1 Prod Parity, Multi-Region DR)
   - prod/ (scale_factor = 1.00, Multi-Region DR)

Apply the following exact sizing parameters for Prod and Perf/Opt:
- API #1 (Pythodorus 3, 24,188 RPS): Aurora PG (Primary: db.r8g.16xlarge, 2x Reader: db.r8g.12xlarge, DR: db.r8g.16xlarge), Valkey (6 shards x 2 replicas cache.r7g.2xlarge), ECS (stats: min 24/max 90, auth: min 6/max 15, payments: min 6/max 12).
- API #2 (Theognis per Megara, 750 RPS): Aurora PG (Primary: db.r8g.xlarge, 1x Reader: db.r8g.xlarge, DR: db.r8g.xlarge), Valkey (1 shard x 2 replicas cache.r7g.large), ECS (stats: min 3/max 8, auth: min 3/max 6, payments: min 3/max 6).
- API #3 (Agrippa Mosa 1+2, 17,250 RPS): Aurora PG (Primary: db.r8g.12xlarge, 2x Reader: db.r8g.8xlarge, DR: db.r8g.12xlarge), Valkey (4 shards x 2 replicas cache.r7g.2xlarge), ECS (stats: min 18/max 65, auth: min 6/max 12, payments: min 6/max 10).
- API #4 (Dienekes Plaza App+Web, 4,125 RPS): Aurora MySQL (Primary: db.r8g.4xlarge, 1x Reader: db.r8g.4xlarge, DR: db.r8g.4xlarge), Valkey (2 shards x 2 replicas cache.r7g.xlarge), ECS (stats: min 6/max 20, auth: min 3/max 8, payments: min 3/max 6).
- Web Dienekes Plaza (375 RPS): ECS Fargate (min 6/max 15) behind CloudFront + ALB.

Ensure full resource tagging, KMS encryption everywhere, no hardcoded secrets, and add a Makefile to run `tofu fmt`, `tofu validate`, `tflint`, and `checkov`.
```
