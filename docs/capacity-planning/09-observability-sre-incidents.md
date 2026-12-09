## Section 9: Observability, SRE, and Incident Management

### 9.1. Observability Stack (*Three Pillars* at 46.3k RPS Scale)

Instead of building and maintaining custom Elasticsearch/OpenSearch or Prometheus clusters (which would consume the time of several engineers), we use fully managed AWS services based on the open **OpenTelemetry** standard:

1. **Metrics (ADOT Sidecar -> Amazon Managed Prometheus -> Amazon Managed Grafana):**
* Every ECS Fargate task runs a lightweight sidecar container (**AWS Distro for OpenTelemetry — ADOT Collector**), which gathers application metrics (p50/p95/p99 latencies, Valkey *Cache Hit Ratio*, SQS batch sizes, Google Play API response times) and streams them to **AMP**.
* **Amazon Managed Grafana (AMG)** serves as the central operational screen (*Single Pane of Glass*) with ready-to-use dashboards for each of the 4 APIs, Aurora databases, and SLI 99.5% error budget status.


2. **Distributed Tracing (AWS X-Ray + Tail-Based Sampling):**
* Tracing every single one of the 46,313 requests per second would flood the logging system. We configure the ADOT collector in **Tail-Based Sampling** mode:
* **100% of traces** for requests ending in error (`HTTP 5xx`, `429`) or exceeding the SLO latency threshold (`> 150 ms` for `/stats`, `> 400 ms` for `/payments`).
* **0.5% of traces** for successful, fast requests (`HTTP 200 OK`) as a baseline.


* Consequently, within seconds SREs can view the exact *flamegraph* of a slow request (e.g., whether the delay originated in the container, on an RDS Proxy lock, or while waiting for the Google API).


3. **Structured Logs (JSON -> CloudWatch Logs + S3 Archival):**
* Containers output logs exclusively in standardized **JSON** format containing `trace_id`, `player_id` (hashed), `game_id`, and `endpoint`.
* Operational logs are kept in CloudWatch Logs for **14 days** (for rapid searching via *CloudWatch Logs Insights*), then automatically exported to S3.



---

### 9.2. *SLO Burn Rate*-Based Alerting (Zero Alert Fatigue)

With 22 Senior SREs, the worst enemy is alert fatigue (alarms triggered by momentary CPU spikes that do not impact players). **Rule: we wake a human up at night (PagerDuty / Opsgenie) only when our 99.5% SLI error budget is genuinely threatened.**

We apply **Multi-Window, Multi-Burn-Rate Alerts** (per the Google SRE Workbook standard):

| Severity Level | Burn Rate | Measurement Window (Long / Short) | Monthly Error Budget Consumption | Action & Notification Channel |
| --- | --- | --- | --- | --- |
| **SEV-1 (Page / Phone)** | **14.4x** | 1 hr / 5 min | 2% of budget in 1 hour (exhaustion in ~2 days) | Immediate wakeup of on-call SRE; preparation of failover procedure. |
| **SEV-2 (Page / Phone)** | **6.0x** | 6 hrs / 30 min | 5% of budget in 6 hours (exhaustion in ~5 days) | Urgent SRE intervention; analysis of database or 3rd-party API degradation. |
| **SEV-3 (Ticket / Slack)** | **1.0x – 3.0x** | 24 hrs / 2 hrs | Slow budget leak | No nighttime paging; ticket logged on the respective API team's channel during working hours. |

*(Additionally, we maintain only 3 hard infrastructure alarms preempting failure: IP address pool exhaustion in a subnet > 85%, age of the oldest message in the `/stats` SQS queue > 60 s, and Aurora Global Database replication lag > 30 s).*

---

### 9.3. Synthetic Monitoring (End-to-End Synthetic Tests)

Internal metrics will not detect a scenario where a WAF configuration error or edge TLS certificate issue cuts off players from a specific European country before traffic ever reaches our ALB.

* We run **Amazon CloudWatch Synthetics (Canaries)** from 4 European locations (**Frankfurt, Ireland, Paris, Stockholm**).
* Every **60 seconds**, dedicated synthetic test bots (on special technical accounts tagged with `is_synthetic=true`, filtered out from BI stats) execute the full critical path for each of the 4 APIs and *Dienekes Plaza Web*:
1. Login (`/auth`) and JWT token acquisition.
2. Writing and immediately reading a stats batch (`/stats`).
3. Simulating a test purchase (`/payments` in sandbox mode).


* Failure in 2 locations simultaneously is treated as equivalent to a **SEV-1** alarm.

---

### 9.4. Chaos Engineering and Regular *GameDays* (AWS FIS)

Disaster Recovery plans (RTO 15 min) and *Circuit Breaker* policies that are not regularly tested under load will fail on the day of a real outage.

* **Continuous Resilience Testing (AWS Fault Injection Service — FIS):**
* In the **Perf/Opt (1:1)** environment weekly, and in **Production** monthly during low-traffic windows (controlled with on-call SREs present), we run automated FIS experiments:
* **Availability Zone Outage Simulation (AZ Blackhole):** cutting off network traffic in `eu-central-1a` for 15 minutes and verifying that ALB, ECS, Valkey, and Aurora absorb traffic in the remaining 2 AZs without losing 99.5% SLI.
* **Aurora Writer Instance Failover:** forcing database leader promotion and measuring RDS Proxy connection pause masking time (target: < 3 s).
* **ElastiCache (Valkey) Node Failure:** restarting the primary shard and verifying database resilience against transient cache miss spikes.
* **Google Play API Latency Injection (+5 s latency):** verifying that the Circuit Breaker correctly shifts payments into asynchronous mode.




* **Quarterly *GameDays*:** full exercise of cross-region failover (`eu-central-1` -> `eu-west-1`) measuring actual RTO with a stopwatch (target: under 7 minutes) and verifying the cold cache warm-up procedure.

---

### 9.5. Batch Parameters for Terraform / Gemini CLI (Section 9)

```hcl
locals {
  observability_config = {
    adot_collector_image = "public.ecr.aws/aws-observability/aws-otel-collector:v0.41.0"
    xray_sampling = {
      error_rate       = 1.0   # 100% of 5xx/429 errors and SLO breaches
      baseline_rate    = 0.005 # 0.5% of successful requests
    }
    log_retention_days = 14
  }

  slo_burn_rate_alerts = {
    sev1_fast_burn = { burn_rate = 14.4, long_window_min = 60,  short_window_min = 5 }
    sev2_med_burn  = { burn_rate = 6.0,  long_window_min = 360, short_window_min = 30 }
    sev3_slow_burn = { burn_rate = 1.0,  long_window_min = 1440, short_window_min = 120 }
  }

  synthetics_locations = ["eu-central-1", "eu-west-1", "eu-west-3", "eu-north-1"]
}
```
