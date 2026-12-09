# High-Level Design (HLD): Resilient AWS Gaming Infrastructure

## 1. Objective and Non-Functional Requirements
The system supports an ecosystem of 6 games (5 Android mobile titles + 1 Web version) with a total scale of **134M MAU** and a peak load of **46,313 Peak RPS** (*Sizing Envelope*).

* **Availability (SLI):** ≥ 99.5% (internal SLO: `/payments` 99.99%, `/auth` 99.95%, `/stats` 99.90%).
* **Recovery Point Objective (RPO):** ≤ 5 minutes (real-world < 5 seconds).
* **Recovery Time Objective (RTO):** ≤ 15 minutes (real-world ~6.5 minutes).
* **Location & Compliance:** European Economic Area exclusively (`eu-central-1` Frankfurt + `eu-west-1` Ireland), full GDPR compliance.

---

## 2. Logical Architecture Diagram (Primary Region: `eu-central-1`)

```text
                       [ Android Players (5 Games) ]           [ Web Players (Dienekes) ]
                                    |                                      |
                        (Anycast IP / TLS 1.3)                     (HTTPS / TLS 1.3)
                                    v                                      v
                    +-------------------------------+      +-------------------------------+
                    |    AWS Global Accelerator     |      |   Amazon CloudFront + WAF     |
                    |   (controlled by Route 53 ARC)|      |   (S3 Assets + Origin ALB)    |
                    +-------------------------------+      +-------------------------------+
                                    |                                      |
          +-------------------------+-------------------------+            |
          v                         v                         v            v
  +---------------+         +---------------+         +---------------+  +---------------+
  |  ALB: API #1  |         |  ALB: API #2  |         |  ALB: API #3  |  | ALB: API #4+W |
  | (Pythodorus 3)|         |  (Theognis)   |         | (Agrippa 1+2) |  | (Dienekes)    |
  +---------------+         +---------------+         +---------------+  +---------------+
          |                         |                         |                  |
          +-------------------------+-------------------------+------------------+
                                    | (Path-Based Routing: /stats, /auth, /payments)
                                    v
  +--------------------------------------------------------------------------------------+
  |                     COMPUTE LAYER: Amazon ECS Fargate (ARM64)                        |
  |                                                                                      |
  |  +------------------------+   +------------------------+   +----------------------+  |
  |  |  service-stats (89%)   |   |  service-auth (9.4%)   |   | service-payments(1.6%)|  |
  |  |  p99 < 150ms           |   |  p99 < 100ms           |   | p99 < 400ms (ACID)   |  |
  |  +------------------------+   +------------------------+   +----------------------+  |
  +--------------------------------------------------------------------------------------+
               |              |                |                          |
      (Read/Write)      (Async Buffer)   (Refresh Tokens)          (Sync Write)
               v              v                v                          v
  +-------------------+ +-----------+ +--------------------+   +----------------------+
  | ElastiCache       | | Amazon    | | Amazon DynamoDB    |   | Amazon RDS Proxy     |
  | Valkey (Cluster)  | | SQS       | | Global Tables      |   | (RW & RO Endpoints)  |
  +-------------------+ +-----------+ +--------------------+   +----------------------+
                              |                                           |
                              +-----> [ ecs-worker-stats ] -------------->+
                                        (Batch Upsert 2s)                 v
                                                               +----------------------+
                                                               | Aurora Global DB     |
                                                               | PG 16 (API 1-3)      |
                                                               | MySQL 8.0 (API 4)    |
                                                               +----------------------+
                                                                          |
                                                           (Storage Replication < 1s)
                                                                          v
                                                               [ DR Region: eu-west-1 ]
```
