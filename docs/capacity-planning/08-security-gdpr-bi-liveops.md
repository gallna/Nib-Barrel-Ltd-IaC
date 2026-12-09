## Section 8: Security, Compliance (GDPR), Analytical Pipeline (BI), and LiveOps

### 8.1. Identity Management, Encryption, and Secrets

With 134M player accounts and 44 engineers, access to data must be rigorously isolated both from the public network and between individual services:

1. **Principle of Least Privilege per ECS Service:**
* Each of the 13 ECS services has its own **IAM Task Role**. For example: the `service-stats` container has permissions exclusively to write to its API's specific SQS queue and Valkey cluster — it has zero permissions for payment databases or secrets of other games.


2. **Encryption in Transit and at Rest (Multi-Region KMS):**
* We enforce **TLS 1.3** on all ALBs, CloudFront, and internal connections (ECS -> RDS Proxy, ECS -> Valkey).
* All Aurora databases, SQS queues, DynamoDB tables, and S3 buckets are encrypted with **AWS KMS Customer Managed Keys (CMK)** in the **Multi-Region (`mrk-*`)** variant, guaranteeing immediate decryption of data in Ireland (`eu-west-1`) upon DR failover.


3. **Automatic Credential Rotation (AWS Secrets Manager):**
* ECS containers do not store database passwords in environment variables. They authenticate to **Amazon RDS Proxy** using **IAM Database Authentication** (short-lived cryptographic tokens valid for 15 minutes), and technical passwords between RDS Proxy and Aurora are rotated automatically every 30 days by Secrets Manager without interrupting active sessions.



---

### 8.2. Protection Against Bots, Fraud, and API Abuse

Mobile games at a scale of 75M MAU are a constant target for bot farms, *credential stuffing* attacks on `/auth`, and score manipulation attempts on `/stats`:

1. **Device Integrity Verification (Google Play Integrity API):**
* During login (`/auth`) and prior to purchase initiation (`/payments`), the Android client submits a token from the **Google Play Integrity API**. The server verifies that the request originates from the original game binary downloaded from the Google Play store and run on an unmodified device (blocking emulators and rooted scripts).


2. **Protection Against *Replay Attacks* on `/stats` and `/payments`:**
* Every state-modifying request contains `X-Request-Timestamp` and `X-Request-Nonce` headers along with an HMAC signature. The server rejects requests older than **60 seconds**, and stores spent `Nonce` values in Valkey (with TTL = 65 s), preventing interception and replay of the same score batch.


3. **Multi-Layered Edge Filtering (AWS WAF):**
* **Geo-blocking / Anomaly Detection:** automatic throttling of traffic from data centers (AWS/GCP/Azure IP ranges — mobile and web players connect from carrier networks, not datacenters).
* **Managed Rule Groups:** protection against OWASP Top 10, SQL Injection, and known botnets at the ALB and CloudFront levels.



---

### 8.3. GDPR Compliance in European Infrastructure

Processing Personal Identifiable Information (PII: IP addresses, device identifiers, Google/email account bindings, payment history) requires solutions resilient to legal audits:

1. **Hard Geographic Lockdown (AWS Organizations SCP):**
* Across the entire AWS organization, we apply a **Service Control Policy (SCP)** blocking the creation of any resources outside the `eu-central-1` and `eu-west-1` regions (except for global edge services IAM/CloudFront/Route53). This provides 100% legal assurance that player data will not leave the EU.


2. **Right to Be Forgotten (*Crypto-Shredding*):**
* Deleting a player account from the live Aurora and DynamoDB databases is straightforward, but GDPR also requires removing their data from backups and S3 archives. Because backups are immutable, we use **Crypto-Shredding**:
* Player PII is encrypted with a user-specific **Data Encryption Key (DEK)** stored in a separate `player_encryption_keys` table in DynamoDB.
* When a player requests account deletion (GDPR Art. 17), we delete their records from Aurora and **destroy their DEK key in DynamoDB**. Consequently, their data across all backups and S3 archives becomes cryptographically unreadable and useless.




3. **Immutable Audit Trail (Compliance Vault):**
* All administrator access logs (**AWS CloudTrail**) and financial transaction ledgers are forwarded to a dedicated audit account with **S3 Object Lock (Compliance Mode)** enabled for a retention period of 5 years (EU tax and accounting regulations requirement).



---

### 8.4. Isolated Analytical Pipeline (BI) and LiveOps (Remote Config)

With 44 engineers and 6 games, business analysts and game designers will daily analyze retention (D1/D7/D30), game balance, and store conversion.

#### The Rule of Zero Analytical Queries on Production Aurora:

* **Event Streaming:**
* ECS containers and *Transactional Outbox* processes send telemetry and business events directly to **Amazon Data Firehose** (without burdening SQL databases).
* Firehose automatically buffers events (every 60 seconds or 64 MB), converts them on the fly to column-oriented **Apache Parquet** format, and writes them to the **Amazon S3 (Data Lake)** data warehouse in **Apache Iceberg** format (partitioned by `game_id/year/month/day`).
* BI teams query this data using **Amazon Athena** or **Amazon Redshift Serverless** — even the most complex analytical query scanning billions of rows has **0% impact** on production game performance.



#### LiveOps and Feature Flags (AWS AppConfig):

* Instead of deploying new ECS container images to change in-game event parameters, enable a new store bundle, or activate emergency mode (`DR_WARMUP_MODE`), we use **AWS AppConfig**:
* ECS containers maintain a local AppConfig agent (sidecar) that fetches configuration within milliseconds from local memory.
* Configuration deployments pass through **automatic JSON schema validators** and are deployed progressively (e.g., *Canary 10% for 5 minutes*) with automatic rollback if CloudWatch error rates spike.



---

### 8.5. Batch Parameters for Terraform / Gemini CLI (Section 8)

```hcl
locals {
  allowed_eu_regions = ["eu-central-1", "eu-west-1"]

  security_controls = {
    kms_multi_region      = true
    secrets_rotation_days = 30
    waf_rate_limit_5min   = 3000 # Max 3,000 requests per 5 min from single IP (10 req/s)
    audit_retention_years = 5
  }

  analytics_pipeline = {
    firehose_buffer_size_mb   = 64
    firehose_buffer_interval  = 60 # seconds
    storage_format            = "PARQUET"
    table_format              = "ICEBERG"
    s3_lifecycle_glacier_days = 180
  }

  appconfig_deployment = {
    growth_factor       = 20.0
    deployment_duration = 5  # minutes
    bake_time           = 5   # minutes to observe alarms before approval
  }
}
```
