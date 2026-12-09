## Section 7: Resilience, High Availability, and Disaster Recovery

### 7.1. Why *Warm Standby* (Active-Passive) Instead of *Active-Active Multi-Region*?

With an unlimited budget, a tempting trap is building an Active-Active architecture (simultaneous writes to databases in Frankfurt and Ireland). In gaming systems with ACID requirements (`/payments`) and intensive state updates (`/stats`), this is a **dangerous anti-pattern**:

* **Complexity and Consistency:** Distributed multi-region writes in SQL (e.g., CockroachDB or custom sharding) drastically increase p99 latencies (requiring consensus across regions via WAN ~22 ms) and generate conflict risks during simultaneous purchases or inventory updates.
* **Principal Engineer Pragmatism:** Since the required **RTO is 15 minutes**, the **Warm Standby** model (where the standby region already has fully provisioned database instances, empty Valkey clusters, and a pool of 93 pre-warmed Fargate containers running) gives us **100% ACID safety**, single-write-point operational simplicity, and a real recovery time under 7 minutes.

---

### 7.2. RPO ≤ 5 Minutes Guarantee for Every Data Layer

To ensure we do not lose more than 5 minutes of data in the event of a sudden, total outage of the Frankfurt region (`eu-central-1`), we secure three stateful layers:

1. **Relational Databases (Aurora Global Database):**
* Replication happens directly at the AWS storage layer (no CPU overhead) with typical latency **below 1 second**.
* We enable **Aurora Backtrack** (24h window) and continuous **Point-in-Time Recovery (PITR)** backups in both regions to protect against hardware failures as well as erroneous deployments (e.g., an accidental `DELETE` without `WHERE`).


2. **Sessions and Authentication (DynamoDB Global Tables):**
* Operates natively in Active-Active mode between Frankfurt and Ireland (replication latency **< 1 second**). Region failover does not log players out.


3. **In-Flight `/stats` Events (SQS Queues):**
* Under normal operation, the SQS queue is flushed every **2 seconds**, so in the event of a sudden Frankfurt power cut, we lose at most 2 seconds of unprocessed stats (a 298-second headroom relative to the 5-min RPO limit).
* **Pre-Outage Congestion Protection:** We monitor the `ApproximateAgeOfOldestMessage` metric. If SQS processing latency in `eu-central-1` exceeds **60 seconds**, the API automatically switches outbound `/stats` traffic to a backup SQS queue in the `eu-west-1` region (*Cross-Region Spillover*), guaranteeing that RPO never approaches 5 minutes.



---


### 7.3. Failover Time Budget (RTO ≤ 15 min -> Target: 6 min 30 s)

Region failover is orchestrated via **AWS Systems Manager (SSM) Automation Runbook** and **Amazon Route 53 Application Recovery Controller (ARC)** (which operates on the AWS data plane and will not fail even if the AWS control plane API in Frankfurt stops responding).

| Failover Stage | Duration | Cumulative Time (RTO) | Technical Actions Performed |
| --- | --- | --- | --- |
| **1. Detection & Decision** | 90 s | **01:30** | Complex CloudWatch + Synthetics alarms detect SLI drop < 99.0% across 3 consecutive 30s windows. On-call SRE approves failover with 1 click (protecting against *split-brain* on false alarms). |
| **2. Edge Traffic Switch** | 30 s | **02:00** | **Route 53 ARC** changes weights in **Global Accelerator** (`eu-central-1` = 0%, `eu-west-1` = 100%). **CloudFront** switches the *Origin* for *Dienekes Plaza Web* to the ALB in Ireland. |
| **3. Database Promotion** | 90 s | **03:30** | Invoking `FailoverGlobalCluster` (or `RemoveFromGlobalCluster` during total region death) promotes instances in `eu-west-1` to new *Writer* clusters. **RDS Proxy** in Ireland automatically routes writes to the new leaders. |
| **4. ECS Scaling & Warm-up** | 180 s | **06:30** | Fargate containers in `eu-west-1` (already running at 93 instances) accept traffic and scale up to the target 152 instances, while gradually opening throughput limits on `/stats`. |

*(Leaving **8 minutes and 30 seconds** of safe network delay buffer before breaching the 15-minute SLA).*

---

### 7.4. Cold Cache Protection After Failover

The biggest killer of systems after a DR switch is an **empty Valkey (Redis) cluster** in the standby region. We do not replicate RAM contents across regions (excessive network overhead and risk of corrupt data transfer). When 41.2k req/s from `/stats` hits an empty Valkey in Ireland, 100% of requests generate a *Cache Miss* and hit Aurora directly, causing immediate database overload.

We deploy **three protection mechanisms**:

1. **Request Coalescing (*Singleflight* pattern in API code):** If 50 threads request the profile of the same player in the exact same millisecond (who is missing from Valkey), only **1 query** goes to Aurora, and the remaining 49 await its result from the container's local memory.
2. **Progressive *Load Shedding* on `/stats` (T+0 to T+5 min post-failover):**
* The `/payments` and `/auth` services operate at **100% capacity** from the first second.
* The `service-stats` service starts with the flag `DR_WARMUP_MODE=true` (controlled via AWS AppConfig), which progressively opens read throughput: **30% in minute 1 -> 60% in minute 3 -> 100% in minute 5**. Excess reads receive `HTTP 429` with `Retry-After: 20` (the game client from Section 6 waits politely without disrupting gameplay).


3. **Background Pre-Warmer for Top Players:** Immediately after database promotion in `eu-west-1`, a lightweight worker fetches profiles of the 500k most active players (logged in within the last 2 hours) from Aurora read replicas and bulk-loads them into Valkey using `PIPELINE`.

---

### 7.5. Service Degradation Matrix (*Graceful Degradation* within Region)

When a single component (e.g., an SQS queue or read replica) degrades inside `eu-central-1`, the system does not crash as a whole; instead, it consciously sacrifices less critical features to protect the 99.5% SLI error budget:

| Priority | Path / Feature | Behavior During Crisis | Player Impact |
| --- | --- | --- | --- |
| **P1 (Critical)** | **`/payments`** | Reserved connection pool in RDS Proxy; automatic shedding of `/stats` traffic if Writer DB CPU utilization exceeds 85%. | Players can always make purchases; zero lost transactions. |
| **P2 (High)** | **`/auth`** | Operates completely independently of Aurora (JWT + DynamoDB). | Players can always launch and log into the game. |
| **P3 (Medium)** | **`/stats` (Writes)** | Upon database slowdown, data accumulates in SQS (retention up to 14 days); Valkey state updates in real-time. | Players see live progress; durable SQL writes happen with a delay. |
| **P4 (Low)** | **`/stats` (Leaderboards / History)** | Enabling *Stale-If-Error* mode (returning slightly stale cached data or disabling global leaderboards). | Game runs smoothly; global leaderboards refresh less frequently. |

---

### 7.6. Batch Parameters for Terraform / Gemini CLI (Section 7)

```hcl
locals {
  dr_configuration = {
    primary_region = "eu-central-1"
    dr_region      = "eu-west-1"

    route53_arc = {
      cluster_name           = "gaming-eu-recovery-cluster"
      routing_controls       = ["api-1", "api-2", "api-3", "api-4", "web-dienekes"]
      safety_rule_min_active = 1 # Prevents simultaneous shutdown of both regions
    }

    aurora_resilience = {
      backup_retention_period = 14 # days
      backtrack_window        = 86400 # 24h in seconds (for Aurora MySQL/PG)
      deletion_protection     = true
    }

    warmup_ramp_up = {
      stage_1_percent   = 30
      stage_2_percent   = 60
      stage_3_percent   = 100
      step_interval_sec = 120
    }
  }
}
```
