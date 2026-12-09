## Section 4: Data Layer, Caching, and Connection Management

### 4.1. Relational Database Architecture — Amazon Aurora Global Database

Instead of classic Amazon RDS (where cross-region replication relies on slower binary/WAL log shipping and frequently breaks strict RPO under heavy write traffic), we select **Amazon Aurora** with the **Global Database** feature:

* **Storage-Level Replication:** Aurora replicates data blocks directly between the storage layer in `eu-central-1` and `eu-west-1` with typical latency **below 1 second** (massive headroom against our **RPO ≤ 5 min** limit), without placing CPU load on the *Writer* instance nodes.
* **Aurora I/O-Optimized Mode:** At 41.2k req/s on `/stats` and continuous batch writes, the standard I/O billing model generates unpredictable costs and throughput throttling. *I/O-Optimized* delivers higher write throughput and lower p99 latencies.
* **Per-API Isolation (4 separate clusters):** Each of the 4 APIs gets its own independent Aurora cluster. Even if an unoptimized query appears in *Agrippa Mosa 2* on API #3, it will not impact *Pythodorus 3* (API #1) or payments in *Dienekes Plaza* (API #4).

#### Instance Class Selection and Read Replicas (Primary Region `eu-central-1` vs DR `eu-west-1`):

| DB Cluster | Engine | MAU | Primary Instance (Writer) `eu-central-1` | Read Replicas `eu-central-1` | Warm Standby Instances `eu-west-1` | Sizing Rationale |
| --- | --- | --- | --- | --- | --- | --- |
| **`aurora-api-1`** | Aurora PostgreSQL 16 | 75.0M | `db.r8g.16xlarge` (64 vCPU, 512 GB RAM) | **2x** `db.r8g.12xlarge` (48 vCPU, 384 GB ea.) | **1x** `db.r8g.16xlarge` (Headless/Reader) | Caches active indexes for 6.45M DAU in memory; two replicas in other AZs handle reporting reads and failover in < 30s. |
| **`aurora-api-2`** | Aurora PostgreSQL 16 | 1.0M | `db.r8g.xlarge` (4 vCPU, 32 GB RAM) | **1x** `db.r8g.xlarge` (4 vCPU, 32 GB RAM) | **1x** `db.r8g.xlarge` | Small database, but HA (Multi-AZ) and 15 min RTO requirement mandate an active replica in another AZ and a node in Ireland. |
| **`aurora-api-3`** | Aurora PostgreSQL 16 | 52.0M | `db.r8g.12xlarge` (48 vCPU, 384 GB RAM) | **2x** `db.r8g.8xlarge` (32 vCPU, 256 GB ea.) | **1x** `db.r8g.12xlarge` | Supports 2 games; 384 GB RAM holds the hot working set of profile and inventory tables. |
| **`aurora-api-4`** | Aurora MySQL 8.0 | 6.0M | `db.r8g.4xlarge` (16 vCPU, 128 GB RAM) | **1x** `db.r8g.4xlarge` (16 vCPU, 128 GB RAM) | **1x** `db.r8g.4xlarge` | Dedicated MySQL engine for Android + Web version; separate replica isolates BFF browser queries. |

*(Operational tip: In the DR region `eu-west-1`, we maintain a full-scale replica instance in Warm Standby mode. During failover, we don't spend 8–10 minutes scaling the instance up — the node is instantly ready for full production traffic).*

---

### 4.2. Connection Pool Management — Amazon RDS Proxy

With 273 Fargate containers at peak, if each container opened even 20 connections to the database, Aurora would receive over **5,400 simultaneous TCP sessions**. In PostgreSQL, every backend process consumes memory and imposes context-switching overhead, and during sudden database failovers, dropping thousands of connections causes tens of seconds of application hangs.

* **Decision:** In front of each Aurora cluster (in both `eu-central-1` and `eu-west-1`), we deploy **Amazon RDS Proxy** with two endpoints:
* **Read/Write Endpoint:** routes traffic exclusively from `payments` services and `/stats` batch-writing workers.
* **Read-Only Endpoint:** distributes read queries across *Aurora Readers*.


* **Critical Benefits for SLI 99.5%:**
* **Connection Multiplexing:** thousands of connections from ECS are multiplexed onto a few dozen persistent, pre-warmed connections to the database.
* **Sub-second Failover Masking:** during an Aurora *Writer* instance failure, RDS Proxy queues incoming queries (instead of throwing connection errors to ECS) and automatically repoints them to the newly promoted replica within **1–3 seconds**.



---

### 4.3. Caching Layer and Read Offloading — Amazon ElastiCache (Valkey)

The `/stats` path generates **41,219 req/s**. Without aggressive in-memory caching, no relational database can sustain a **p99 < 150 ms** latency at this scale.

* **Engine Selection:** **Amazon ElastiCache for Valkey 8** (an open-source Redis-compatible engine backed by AWS, offering higher multi-threaded I/O throughput).
* **Architecture:** **Cluster Mode Enabled (Multi-AZ)** with *Automatic Failover*, encryption in transit (TLS), and at rest (KMS). Dedicated cache cluster for each of the 4 APIs.

#### ElastiCache (Valkey) Cluster Sizing in the Primary Region:

| Cache Cluster | Supported API | Shards | Replicas / Shard | Node Type (Graviton) | Total RAM | Use Case |
| --- | --- | --- | --- | --- | --- | --- |
| **`valkey-api-1`** | API #1 (75M MAU) | 6 | 2 (Multi-AZ) | `cache.r7g.2xlarge` (52 GB) | **312 GB** | Player profiles, leaderboards (Sorted Sets), session counters, rate-limiting. |
| **`valkey-api-2`** | API #2 (1M MAU) | 1 | 2 (Multi-AZ) | `cache.r7g.large` (13 GB) | **13 GB** | Stats and sessions for *Theognis per Megara*. |
| **`valkey-api-3`** | API #3 (52M MAU) | 4 | 2 (Multi-AZ) | `cache.r7g.2xlarge` (52 GB) | **208 GB** | Segmented key prefixes (`g1:`, `g2:`) for both *Agrippa Mosa* games. |
| **`valkey-api-4`** | API #4 (6M MAU) | 2 | 2 (Multi-AZ) | `cache.r7g.xlarge` (26 GB) | **52 GB** | Shared Android + Web player state and BFF session tokens. |

---

### 4.4. Partitioning and Data Lifecycle Management (75M+ accounts)

In databases with tens of millions of active players, a single `player_stats_history` or `payment_transactions` table quickly grows to terabytes, degrading B-Tree index performance and `VACUUM` operations in PostgreSQL.

1. **Declarative Time Partitioning (`PARTITION BY RANGE`):**
* Event tables, match history, and payment logs are partitioned monthly (managed automatically by the `pg_partman` extension in PostgreSQL and event schedules in MySQL).
* Player profile tables (`players`, `player_balances`) with high update frequency (`UPDATE`) in PostgreSQL are configured with **`fillfactor = 80`** to enforce **HOT (Heap-Only Tuples)** optimization and prevent index fragmentation.


2. **Cold Data Archiving (Tiered Storage):**
* Partitions older than **90 days** are periodically exported in **Apache Parquet** format to **Amazon S3 (Glacier Instant Retrieval)** for audit and analytics purposes, then safely detached (`DETACH PARTITION`) from the live Aurora database. This keeps the operational database size in check and ensures lightning-fast backup restores.



---

### 4.5. Batch Parameters for Terraform / Gemini CLI (Section 4)

```hcl
locals {
  aurora_clusters = {
    api_1 = {
      engine         = "aurora-postgresql"
      engine_version = "16.4"
      primary_class  = "db.r8g.16xlarge"
      reader_class   = "db.r8g.12xlarge"
      reader_count   = 2
      dr_class       = "db.r8g.16xlarge"
      storage_type   = "aurora-iopt1"
    }
    api_2 = {
      engine         = "aurora-postgresql"
      engine_version = "16.4"
      primary_class  = "db.r8g.xlarge"
      reader_class   = "db.r8g.xlarge"
      reader_count   = 1
      dr_class       = "db.r8g.xlarge"
      storage_type   = "aurora-iopt1"
    }
    api_3 = {
      engine         = "aurora-postgresql"
      engine_version = "16.4"
      primary_class  = "db.r8g.12xlarge"
      reader_class   = "db.r8g.8xlarge"
      reader_count   = 2
      dr_class       = "db.r8g.12xlarge"
      storage_type   = "aurora-iopt1"
    }
    api_4 = {
      engine         = "aurora-mysql"
      engine_version = "8.0.mysql_aurora.3.07.1"
      primary_class  = "db.r8g.4xlarge"
      reader_class   = "db.r8g.4xlarge"
      reader_count   = 1
      dr_class       = "db.r8g.4xlarge"
      storage_type   = "aurora-iopt1"
    }
  }

  valkey_clusters = {
    api_1 = { node_type = "cache.r7g.2xlarge", shards = 6, replicas_per_shard = 2 }
    api_2 = { node_type = "cache.r7g.large",   shards = 1, replicas_per_shard = 2 }
    api_3 = { node_type = "cache.r7g.2xlarge", shards = 4, replicas_per_shard = 2 }
    api_4 = { node_type = "cache.r7g.xlarge",  shards = 2, replicas_per_shard = 2 }
  }
}
```
