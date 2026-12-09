## Section 6: External Integrations (3rd-Party), Shared Identity, and Client Resilience

### 6.1. Isolating External Dependencies (*3rd-Party SPOFs*)

The `/auth` and `/payments` paths must communicate with external systems: **Google Play Games Services** (OAuth token verification), **Google Play Developer API** (Android receipt verification), and **Web payment gateways** (e.g., Stripe / Adyen for *Dienekes Plaza Web*). Without isolation, a 10-second Google-side latency would block ECS container threads and take down our API.

#### Protection Mechanisms at the External Boundary:

1. **Dedicated Thread Pools and Hard Timeouts:** HTTP calls to external providers use a separate connection pool with a rigorous time limit (**Connection Timeout = 1.5 s**, **Read Timeout = 3.0 s**).
2. **Per-Provider Circuit Breaker (in Valkey):** If the error or timeout rate from Google Play Billing exceeds **20% in a 10-second window**, the Circuit Breaker trips to `OPEN` and immediately switches the payment path to asynchronous mode (*Pending Verification*).
3. **Asynchronous Payment Reconciliation (Webhook + Polling):**
* When a payment gateway or Google API responds slowly or returns `503`, the API records the transaction with status `PENDING_EXTERNAL`, pushes a task to the **SQS Reconciliation Queue** (with delays of 15s -> 60s -> 300s), and informs the game client that the purchase is processing.
* Additionally, we listen to **Google Play Real-Time Developer Notifications (RTDN)** (via Pub/Sub -> HTTPS Webhook on ALB) and Web gateway webhooks to instantly record chargebacks, cancellations, and delayed payments.



---

### 6.2. Shared Identity and Data Isolation (API #3 and API #4)

Two of our clusters support more than one channel or title:

* **API #3:** shared by *Agrippa Mosa* (50M MAU) and *Agrippa Mosa 2* (2M MAU).
* **API #4:** shared by *Dienekes Plaza* (Android, 5M MAU) and *Dienekes Plaza Web* (1M MAU).

#### Account Architecture and Cross-Contamination Protection:

1. **Unified Player ID (UUIDv7) + Federated Identities:**
* Each account receives an internal identifier `player_id` (UUIDv7, time-sortable, which prevents B-Tree index fragmentation in PostgreSQL and MySQL).
* In the `player_identities` table (stored in DynamoDB Global Tables for rapid login), we map external identifiers (`google_play_id`, `email_hash`, `apple_id`) to a single `player_id`.
* **For API #4 (Cross-Platform Android + Web):** a player logging in on Android and in a browser receives the same `player_id`, sharing progression and wallet. In the Web layer (BFF), the JWT token is stored in an encrypted `HttpOnly; Secure; SameSite=Strict` cookie with CSRF protection, while the Android client submits the same token in the `Authorization: Bearer` header.


2. **Domain Isolation in API #3 (*Agrippa Mosa* vs *Agrippa Mosa 2*):**
* **Shared Account, Separate Progress:** Both games share the `accounts` table (a single player login in the *Agrippa Mosa* universe), but stats, inventory, and payment tables have separate SQL schemas (`schema_mosa1`, `schema_mosa2`) and separate SQS queues for `/stats`.
* **Resource Budget Protection:** We embed an `app_id` field (`mosa_1` vs `mosa_2`) within JWT headers. If the new *Agrippa Mosa 2* game generates an unexpected request flood due to a client-side bug, the Valkey rate-limiter throttles traffic exclusively for `app_id = mosa_2`, protecting 50M players in *Agrippa Mosa*.



---

### 6.3. Mobile Client Resilience (*Client-Side Resilience Contract*)

With 11.6 million mobile players daily, the most common source of artificial DDoS attacks against our own servers is poorly written network code in the game client following connection loss (e.g., a train exiting a tunnel).

We introduce a mandatory **SDK Network Contract** for all 5 Android games and the Web client:

1. **Exponential Backoff + Full Jitter:**
* Upon a network error, timeout, or HTTP status `503`/`429`, the client must not retry immediately.
* Retry delay is calculated via formula: $\text{sleep} = \text{random}(0, \min(\text{cap}, \text{base} \times 2^{\text{attempt}}))$ (where $\text{base} = 500\text{ ms}$, $\text{cap} = 30\text{ s}$, max 5 attempts). This spreads out retry waves over time and eliminates the *Thundering Herd* effect.


2. **Local `/stats` Event Buffer on Device:**
* Since `/stats` accounts for 89% of traffic, the game client does not send every single event individually. Events are batched in a local SQLite database on the device and sent in batches every **15–30 seconds** (or at match end) using **Gzip/Brotli** compression and a `Batch-Id` header (preventing deduplication issues upon retry).
* If the server returns `429 Too Many Requests` with a `Retry-After: 60` header, the client pauses stats transmission for 60 seconds without disrupting gameplay for the player.


3. **On-Device Payment Queue:**
* The purchase token received from Google Play Billing is immediately stored in persistent device storage before being sent to `/payments`. The client retries transmission with the exact same `Idempotency-Key` until receiving a `CONFIRMED` or `REJECTED` status from our API (it never consumes the purchase in Google Play before confirming storage in our database).



---

### 6.4. Batch Parameters for Terraform / Gemini CLI (Section 6)

```hcl
locals {
  reconciliation_queues = {
    for api_key in ["api_1", "api_2", "api_3", "api_4"] : api_key => {
      delay_seconds              = 15
      visibility_timeout_seconds = 60
      max_receive_count          = 5 # Retries with backoff up to 15 min
      message_retention_seconds  = 1209600 # 14 days for manual DLQ inspection
    }
  }

  client_rate_limits_per_minute = {
    stats_per_player    = 30  # Avg 9/min; 30/min provides over 3x peak headroom
    auth_per_ip         = 20  # Protection against brute-force / credential stuffing
    payments_per_player = 10  # Protection against payment SDK error loops
  }
}
```
