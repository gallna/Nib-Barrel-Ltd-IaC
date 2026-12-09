## Section 3: Compute Layer — Amazon ECS and Domain Isolation

### 3.1. Runtime Selection: AWS Fargate (ARM64 / Graviton)

With a team of 44 engineers and an unlimited budget, the biggest operational cost is not the vCPU bill, but the time spent patching operating systems, managing EC2 clusters, and dealing with bin-packing (fitting containers onto virtual machines).

* **Decision:** We select **AWS Fargate** on **AWS Graviton (ARM64)** processors.
* **Engineering Rationale:**
* Each ECS Task runs in an isolated Firecracker VM micro-environment — no kernel sharing between containers.
* No overhead for AMI updates, node autoscaling (Cluster Autoscaler / Karpenter), or idle capacity sitting in reserve.
* Better single-threaded performance and lower p99 latencies for cryptographic operations (JWT public key verification on `/auth` and TLS) than older x86 architectures.



---

### 3.2. Isolation Strategy and Blast Radius Protection

We implement two-tier error isolation:

1. **Tier 1 — Dedicated ECS Clusters (5 clusters):**
* `ecs-api-1` (*Pythodorus 3*)
* `ecs-api-2` (*Theognis per Megara*)
* `ecs-api-3` (*Agrippa Mosa* + *Agrippa Mosa 2*)
* `ecs-api-4` (*Dienekes Plaza* Android + Web API)
* `ecs-web-dienekes` (front-end/BFF layer of the *Dienekes Plaza Web* application)


2. **Tier 2 — Service Separation by HTTP Paths (Path-Based Routing on ALB):**
* In each API cluster, traffic from the Application Load Balancer (ALB) is distributed via path rule configuration (`Listener Rules`) into three separate Target Groups and three separate ECS services:
* `service-stats` (handles `/v1/stats/*`)
* `service-auth` (handles `/v1/auth/*`)
* `service-payments` (handles `/v1/payments/*`)


* **Why is this critical?** All three services can use the exact same container image (launched with a different `SERVICE_ROLE=payments|auth|stats` environment variable), but they have separate CPU/RAM limits, separate autoscaling rules, and separate connection pools. Even a total thread freeze on `/stats` does not impact the availability of `/payments`.



---

### 3.3. Task Sizing and Capacity Calculation

For calculations, we assume a conservative performance baseline for a single Fargate task sized at **`2 vCPU / 4 GB RAM`** (sufficient network throughput and memory headroom for local JWT public key caching and HTTP/2 connection pools):

* For lightweight asynchronous operations (`/stats`, `/auth`): **400 RPS per task** at ~55% target CPU utilization (leaving 45% headroom for traffic spikes and Garbage Collection).
* For synchronous operations with external verification (`/payments`) and SSR rendering (*Web*): **200 RPS per task**.
* **High Availability Rule:** Every service has a minimum of **3 tasks** (1 per Availability Zone), and critical paths like `/payments` along with large clusters have higher minimums so that the failure of a single AZ (loss of 33% capacity) does not trigger request queueing before autoscaling kicks in.

#### Sizing Table for Primary Region (`eu-central-1`):

| ECS Cluster | Service (Path) | Peak RPS (Envelope) | Task Size | Min Tasks (Off-Peak) | Peak Tasks | Max Tasks (Surge Ceiling) | Max vCPU |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **`ecs-api-1`** | `stats` | 21,527 | 2 vCPU / 4 GB | 24 | 54 | 90 | 180 |
|  | `auth` | 2,274 | 2 vCPU / 4 GB | 6 | 6 | 15 | 30 |
|  | `payments` | 387 | 2 vCPU / 4 GB | 6 | 6 | 12 | 24 |
| **`ecs-api-2`** | `stats` | 668 | 2 vCPU / 4 GB | 3 | 3 | 8 | 16 |
|  | `auth` | 71 | 2 vCPU / 4 GB | 3 | 3 | 6 | 12 |
|  | `payments` | 12 | 2 vCPU / 4 GB | 3 | 3 | 6 | 12 |
| **`ecs-api-3`** | `stats` | 15,353 | 2 vCPU / 4 GB | 18 | 39 | 65 | 130 |
|  | `auth` | 1,622 | 2 vCPU / 4 GB | 6 | 6 | 12 | 24 |
|  | `payments` | 276 | 2 vCPU / 4 GB | 6 | 6 | 10 | 20 |
| **`ecs-api-4`** | `stats` | 3,671 | 2 vCPU / 4 GB | 6 | 10 | 20 | 40 |
|  | `auth` | 388 | 2 vCPU / 4 GB | 3 | 3 | 8 | 16 |
|  | `payments` | 66 | 2 vCPU / 4 GB | 3 | 3 | 6 | 12 |
| **`ecs-web`** | `web-ssr-bff` | 375 | 2 vCPU / 4 GB | 6 | 6 | 15 | 30 |
| **TOTAL** | **13 services** | **46,688** | — | **93** | **152** | **273** | **546** |

*(In the DR region `eu-west-1`, we maintain a **Warm Standby** pool 24/7 equal to the **Min Tasks (93 tasks = 186 vCPU)** column, ready to immediately accept traffic and scale up within 60–90 seconds).*

---

### 3.4. Web Application Architecture (*Dienekes Plaza Web*) in ECS

The `ecs-web-dienekes` service operates as a stateless **SSR / BFF (Backend-for-Frontend)** server:

* **Container Statelessness:** Web containers do not store sessions in local memory. Browser session state and `HttpOnly` cookies are validated via the **ElastiCache (Valkey/Redis)** cluster and **API #4**.
* **Static Asset Offloading:** During container image building (CI/CD), all static assets (JS, CSS, fonts, game art) are exported directly to an **Amazon S3** bucket fronted by **CloudFront**. ECS containers handle solely initial HTML generation and the BFF layer translating browser requests into internal calls to `API #4` (preventing CSRF and hiding internal API endpoints).

---

### 3.5. Autoscaling Policies and Cold Start Protection

Relying solely on reactive CPU-based autoscaling is too slow during rapid mobile player evening peaks (e.g., event launches at 19:00 CET). We employ a **three-tier autoscaling strategy**:

1. **Scheduled Scaling (Predictive Scaling):** Daily, 30 minutes prior to the European peak window, we scale up the `desired_count` of `stats` and `auth` services to **80% of peak capacity** so that containers are pre-warmed (connection pools populated, JWT keys and certificates loaded).
2. **Target Tracking Scaling (Continuous Scaling):** Maintains average CPU utilization at **55%** and ALB target request count (`ALBRequestCountPerTarget`) at **350 req/s** (for `stats`/`auth`) or **180 req/s** (for `payments`).
3. **Graceful Shutdown & Deregistration Delay:**
* Target Groups are configured with `deregistration_delay = 15s` (instead of the default 300s), which speeds up draining of old tasks during deployments.
* Container applications capture the `SIGTERM` signal, finish active HTTP transactions (especially `/payments`), and close connection pools before the container shuts down.



---

### 3.6. Batch Parameters for Terraform / Gemini CLI (Section 3)

```hcl
locals {
  ecs_clusters = {
    api_1 = { cluster_name = "gm-prod-euc1-api1-ecs", cpu = 2048, memory = 4096 }
    api_2 = { cluster_name = "gm-prod-euc1-api2-ecs", cpu = 2048, memory = 4096 }
    api_3 = { cluster_name = "gm-prod-euc1-api3-ecs", cpu = 2048, memory = 4096 }
    api_4 = { cluster_name = "gm-prod-euc1-api4-ecs", cpu = 2048, memory = 4096 }
    web   = { cluster_name = "gm-prod-euc1-web-ecs",   cpu = 2048, memory = 4096 }
  }
}
```
