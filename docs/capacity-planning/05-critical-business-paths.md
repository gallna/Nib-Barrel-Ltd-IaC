## Section 5: Architecture of Critical Business Paths (`/stats`, `/auth`, `/payments`)

### 5.1. The `/stats` Path (89.0% of traffic — 41,219 Peak RPS)

**Goal:** **p99 < 150 ms** latency, **99.90%** SLO, guarantee of *Read-Your-Own-Writes* (player immediately sees their score after a match) without overwhelming the relational database with thousands of row-level locks.

#### Flow Architecture (Cache-Aside + Write-Behind Pattern):

1. **Reading Stats (`GET /v1/stats/*`):**
* The `service-stats` service queries the **ElastiCache (Valkey)** cluster (response time < 2 ms, target *Cache Hit Ratio* > 95%).
* On a *Cache Miss* (e.g., a player returning after a few days), the request routes via **RDS Proxy (Read-Only)** to an Aurora read replica, and the result is stored in Valkey with **TTL = 24 hours** (for hot profiles) and random *jitter* (±15 min) to prevent simultaneous key expiration (*Cache Stampede*).


2. **Writing Stats (`POST/PUT /v1/stats/*`):**
* **Step 1 (Immediate Visibility):** The container atomically updates the player state in **Valkey** (e.g., `HINCRBY` / `ZADD` operations for leaderboards).
* **Step 2 (Asynchronous Buffering):** The container pushes a state change event to a dedicated **Amazon SQS** queue (separate queue per API) and immediately returns `202 Accepted` / `200 OK` to the player (< 15 ms total).
* **Step 3 (Batch Write to Aurora):** A dedicated, lightweight worker process (`ecs-worker-stats`) pulls messages in batches, groups them in memory for a **maximum of 2 seconds** (or until 500 unique players are collected), and executes a single bulk query against the Aurora *Writer* instance:
* PostgreSQL: `INSERT INTO player_stats ... ON CONFLICT (player_id) DO UPDATE SET ...`
* MySQL (API #4): `INSERT INTO player_stats ... ON DUPLICATE KEY UPDATE ...`





**Why does this work with RPO ≤ 5 min?**
The latency between a request being accepted by the API and durable storage in Aurora averages **2–4 seconds** (leaving over 4 minutes of headroom against the 5-minute RPO limit). At the same time, we replace **41,219 small writes/s** with about **80–100 optimized batch queries/s**. If the database temporarily slows down, the SQS queue safely absorbs the traffic (*backpressure*), and failed batches after 3 attempts go to a **Dead Letter Queue (DLQ)** for automatic retry.

---

### 5.2. The `/auth` Path (9.4% of traffic — 4,355 Peak RPS)

**Goal:** **p99 < 100 ms** latency, **99.95%** SLO, resilience against login avalanches following game updates (*Thundering Herd*).

#### Stateless Architecture and Session Sharing:

1. **On-the-fly Request Verification (Zero DB queries):**
* Upon login, the player receives a short-lived **Access Token (JWT, valid for 15 minutes)** signed asynchronously with the **ES256 (ECDSA P-256)** algorithm and a long-lived **Refresh Token (valid for 30 days)**.
* ECS containers fetch the public key from **AWS Secrets Manager / KMS** at startup and cache it in RAM. Every subsequent `/stats` or `/payments` call verifies the JWT signature locally in **< 0.5 ms**, without touching the database or network.


2. **Login and Token Refresh in Amazon DynamoDB Global Tables:**
* Instead of burdening relational Aurora with continuous session writes, login states, *Refresh Tokens*, and revoked session lists are stored in **Amazon DynamoDB** in **On-Demand** mode with **Global Tables** replication enabled between `eu-central-1` and `eu-west-1`.
* **Operational Benefit:** DynamoDB provides single-digit latencies (2–5 ms) during any traffic spike, native **TTL** automatically purges expired sessions without system overhead, and cross-region replication operates in *Active-Active* mode (< 1 s). During a region failure, players do not need to log in again.



---

### 5.3. The `/payments` Path (1.6% of traffic — 741 Peak RPS)

**Goal:** **p99 < 400 ms** latency, **99.99%** SLO, **ACID** guarantees, and an absolute ban on double-charging players or losing purchased items.

#### Idempotent Execution + Transactional Outbox Pattern:

1. **Enforced Inlet Idempotency:**
* Game client/Web must send an `Idempotency-Key` header (UUIDv7 generated upon clicking "Buy").
* The `service-payments` service checks this key in **Valkey** (`SET key "IN_PROGRESS" NX EX 300`). If a client retries an identical request (e.g., due to a dropped connection in the subway), the API returns the saved result of the previous transaction instead of processing the payment a second time.


2. **External Verification and ACID Transaction in Aurora:**
* Upon successful verification of the purchase token with the Google Play Developer API or Web payment gateway (isolation details in Section 6), the service opens a transaction on the **Aurora Writer** instance (via RDS Proxy Read/Write) and executes three operations within a single `BEGIN ... COMMIT` block:
1. Inserts a record into `payment_transactions` (with `UNIQUE (idempotency_key)` and `UNIQUE (external_transaction_id)` constraints as the final barrier at the SQL engine level).
2. Updates premium currency balance / player inventory in the `player_wallets` table.
3. Records the billing event in the `outbox_events` table (**Transactional Outbox**).




3. **Asynchronous Event Distribution:**
* A lightweight background process reads new rows from `outbox_events` and publishes them to analytics/audit queues, marking them as dispatched. Consequently, even temporary unavailability of reporting systems will never roll back a player's purchase transaction.



---

### 5.4. Summary of Pattern Separation per Path

| Path | Consistency Model | Primary Read Store | Primary Write Store | Strategy During DB Overload |
| --- | --- | --- | --- | --- |
| **`/stats`** | *Eventual Consistency* (< 4s) | ElastiCache (Valkey) | Valkey -> SQS -> Aurora (Batch) | Buffering in SQS (queue grows, API still returns `202 OK`). |
| **`/auth`** | *Strong / Multi-Region* | ECS Local Memory (JWT) | DynamoDB Global Tables | Complete independence from Aurora; auth works even during SQL outages. |
| **`/payments`** | *Strict ACID* | Aurora Writer (RDS Proxy) | Aurora Writer (RDS Proxy) | Priority connection pool access; shedding `/stats` traffic upon degradation. |

---

### 5.5. Batch Parameters for Terraform / Gemini CLI (Section 5)

```hcl
locals {
  stats_queues = {
    api_1 = { visibility_timeout = 30, max_receive_count = 3, batch_size = 500, flush_window_sec = 2 }
    api_2 = { visibility_timeout = 30, max_receive_count = 3, batch_size = 100, flush_window_sec = 2 }
    api_3 = { visibility_timeout = 30, max_receive_count = 3, batch_size = 500, flush_window_sec = 2 }
    api_4 = { visibility_timeout = 30, max_receive_count = 3, batch_size = 200, flush_window_sec = 2 }
  }

  dynamodb_auth_tables = {
    billing_mode     = "PAY_PER_REQUEST" # On-Demand for sudden login spikes
    ttl_attribute    = "expires_at"
    replica_regions  = ["eu-central-1", "eu-west-1"]
    point_in_time_recovery = true
  }
}
```
