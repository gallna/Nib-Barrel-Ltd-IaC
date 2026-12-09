## Section 1: Architectural Assumptions and Capacity Planning

### 1.1. Mathematical Model and User Metric Verification

To calculate traffic, we assume the following operational constants:

* **Daily playtime ($T_{\text{play}}$):** $12\text{ min} = 720\text{ s}$ (out of $86\,400\text{ s}$ in a day).
* **Average concurrent users ($\text{Avg CCU}$):**

$$\text{Avg CCU} = \frac{\text{DAU} \times 720}{86\,400} = \frac{\text{DAU}}{120}$$


* **Peak traffic ($\text{Peak RPS}$):**

$$\text{Peak RPS} = \text{Avg CCU} \times 0.15\text{ req/s} \times 3.0 = \text{Avg CCU} \times 0.45$$



**Important Engineering Observation (DAU vs MAU Discrepancy):**
Comparing declared DAU with the value calculated from the formula ($\text{MAU} \times 8.6\%$) reveals two groups of games:

1. **Mature mass hits** (*Pythodorus 3*, *Agrippa Mosa*) have stickiness at ~8.0%, so the MAU formula (8.6%) provides a slight safety margin.
2. **Newer or niche titles** (*Theognis per Megara*, *Agrippa Mosa 2*, *Dienekes Plaza*) have real stickiness at **15–20%**.

**Architectural Decision:** In the table below, we present the exact formula result (for compliance with assumptions), but we size the infrastructure based on the **Sizing Envelope** ($\max(\text{DAU}_{\text{formula}}, \text{DAU}_{\text{declared}})$) to prevent throttling smaller games during peak hours.

| Game | Platform | API | MAU | DAU (decl.) | DAU (8.6% MAU) | Avg CCU (formula) | Peak RPS (formula) | Peak RPS (Sizing Envelope) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Pythodorus 3** | Android | API #1 | 75.0M | 6.00M | 6.45M | 53,750 | **24,187.5** | **24,188** |
| **Theognis per Megara** | Android | API #2 | 1.0M | 0.20M | 0.086M | 717 | **322.5** | **750** |
| **Agrippa Mosa** | Android | API #3 | 50.0M | 4.00M | 4.30M | 35,833 | **16,125.0** | **16,125** |
| **Agrippa Mosa 2** | Android | API #3 | 2.0M | 0.30M | 0.172M | 1,433 | **645.0** | **1,125** |
| **Dienekes Plaza** | Android | API #4 | 5.0M | 1.00M | 0.43M | 3,583 | **1,612.5** | **3,750** |
| **Dienekes Plaza Web** | Web | API #4 | 1.0M | 0.10M | 0.086M | 717 | **322.5** | **375** |
| **ECOSYSTEM TOTAL** | — | **4 APIs** | **134.0M** | **11.60M** | **11.524M** | **96,033** | **43,215.0** | **46,313** |

*(Note for Web service: for Dienekes Plaza Web, in addition to API #4 requests, approximately **375 req/s** of HTTP traffic should be added for the ECS front-end container itself).*

---

### 1.2. Traffic Decomposition per API and Endpoints (`/stats`, `/auth`, `/payments`)

In accordance with the traffic profile (**89.0% `/stats`**, **9.4% `/auth`**, **1.6% `/payments`**), the load across individual API clusters is distributed as follows (values in parentheses represent the safe *Sizing Envelope*):

| Cluster | Supported Games | DB Engine | Total Peak RPS | `/stats` (89.0%) | `/auth` (9.4%) | `/payments` (1.6%) |
| --- | --- | --- | --- | --- | --- | --- |
| **API #1** | Pythodorus 3 | Aurora PostgreSQL | **24,188** *(24,188)* | 21,527 *(21,527)* | 2,274 *(2,274)* | 387 *(387)* |
| **API #2** | Theognis per Megara | Aurora PostgreSQL | **323** *(750)* | 287 *(668)* | 30 *(71)* | 5 *(12)* |
| **API #3** | Agrippa Mosa + Mosa 2 | Aurora PostgreSQL | **16,770** *(17,250)* | 14,925 *(15,353)* | 1,576 *(1,622)* | 268 *(276)* |
| **API #4** | Dienekes Plaza (App + Web) | Aurora MySQL | **1,935** *(4,125)* | 1,722 *(3,671)* | 182 *(388)* | 31 *(66)* |
| **TOTAL** | **6 games (5 Android, 1 Web)** | — | **43,215** *(46,313)* | **38,461** *(41,219)* | **4,062** *(4,355)* | **691** *(741)* |

**Key Architectural Takeaways:**

1. **Scale Asymmetry:** API #1 and API #3 handle a combined **94.8%** of all traffic (40,958 req/s). API #2 and API #4 are an order of magnitude smaller, but must maintain identical resilience standards (DR, isolation) because failure of any of them breaks the shared SLI.
2. **Stats Read/Write Dominance:** Nearly **41.2k req/s** on `/stats` at peak means over **106 million requests per hour**. Hitting the relational database directly with every request (especially `UPDATE` statements on the same player rows) would cause row-level lock contention and IOPS exhaustion.
3. **Payment Criticality:** **741 req/s** on `/payments` is a relatively small volume for a modern relational database, but every rejected or duplicated request represents direct financial loss and customer complaints. This path must be physically isolated from `/stats` congestion.

---

### 1.3. SLI / SLO Model and Error Budget Management

The entry requirement is **SLI ≥ 99.5%** on a monthly basis (30 days = 43,200 minutes).

* **Total Monthly Error Budget (for 99.5%):** **216 minutes** (3 hours and 36 minutes) of downtime or server errors (HTTP 5xx / response time exceeded).
* **DR Impact:** Our RTO is **15 minutes**. This means a single full region failure and traffic switch to the standby region consumes **~7% of the entire monthly error budget**.

To ensure the external 99.5% threshold is never breached, we define internal **SLO (Service Level Objectives)** differentiated by endpoint business criticality:

| Path / Component | Internal SLO | Monthly Error Budget | Target Latency (p99) | Engineering Rationale |
| --- | --- | --- | --- | --- |
| **`/payments`** | **99.99%** | 4.32 min | < 400 ms | Financial transactions; zero tolerance for request loss. |
| **`/auth`** | **99.95%** | 21.60 min | < 100 ms | Game entry gateway; failure cuts off 100% of players. |
| **`/stats`** | **99.90%** | 43.20 min | < 150 ms | Highest volume; acceptable momentary queuing or graceful degradation. |
| **Dienekes Plaza Web** | **99.90%** | 43.20 min | < 250 ms | Presentation layer protected by CloudFront (cache). |

**SLI Definition (Success Rate):**


$$\text{SLI} = \frac{\text{Number of valid requests (HTTP 2xx/3xx/4xx excluding 429) below p99 latency threshold}}{\text{Total number of requests at ALB level}} \times 100\%$$

*(Note: HTTP 400/401/403 client errors do not consume our error budget, whereas `429 Too Many Requests` errors resulting from infrastructure overload do).*

---

### 1.4. Batch Parameters for Terraform / Gemini CLI (Section 1)

The following constants constitute the input contract (`variables.tf` / `locals.tf`) used to size subsequent infrastructure layers:

```hcl
locals {
  traffic_profile = {
    api_1 = { peak_rps = 24188, stats_rps = 21527, auth_rps = 2274, payments_rps = 387, db_engine = "aurora-postgresql" }
    api_2 = { peak_rps = 750,   stats_rps = 668,   auth_rps = 71,   payments_rps = 12,  db_engine = "aurora-postgresql" }
    api_3 = { peak_rps = 17250, stats_rps = 15353, auth_rps = 1622, payments_rps = 276, db_engine = "aurora-postgresql" }
    api_4 = { peak_rps = 4125,  stats_rps = 3671,  auth_rps = 388,  payments_rps = 66,  db_engine = "aurora-mysql" }
  }
  slo_targets = {
    external_sli = 0.995
    payments_slo = 0.9999
    auth_slo     = 0.9995
    stats_slo    = 0.9990
  }
}
```
