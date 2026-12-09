# Nib-Barrel Reference Benchmark Container (`/stats` + Worker)

This micro-container provides a minimal reference implementation of the `/stats` service and the *Batch Upsert* worker for the **AWS Graviton ARM64** architecture.

## Core Features

1. **Dual Role (`SERVICE_ROLE`):**
   - `stats`: HTTP server on port 8080 handling `/v1/stats/*` and `/healthz` endpoints.
   - `worker-stats_batch_upsert`: Background process consuming messages from an Amazon SQS queue and performing batch writes to the Aurora relational database every 2 seconds (up to 500 records).
2. **Cache-Aside + Write-Behind Pattern (ADR-005):**
   - `GET /v1/stats/:id`: Read from Valkey (`X-Cache: HIT`). On cache miss, read from database and populate cache with TTL 24h ± 15 min.
   - `POST /v1/stats/:id`: Atomic increment of statistics in Valkey, asynchronous event queueing in SQS, and immediate `202 Accepted` response (<15 ms).
3. **Load Shedding:**
   - Built-in concurrency limiter protecting the event loop from flooding during traffic surges.
   - If in-flight requests (`in_flight`) exceed `MAX_CONCURRENT_REQUESTS` (default: 500 per task), the container immediately rejects new requests with `429 Too Many Requests` and `Retry-After: 1`, maintaining `p99 < 150 ms` SLO for requests already in processing.
4. **OpenTelemetry Telemetry (ADR-010):**
   - Integration with local ADOT sidecar (`http://127.0.0.1:4317` / `http://127.0.0.1:4318`).

## Environment Variables

| Variable | Default | Description |
| :--- | :--- | :--- |
| `SERVICE_ROLE` | `stats` | Role: `stats` or `worker-stats_batch_upsert` |
| `PORT` | `8080` | HTTP server port |
| `VALKEY_ENDPOINT` | `""` | Valkey cluster address (ElastiCache) |
| `STATS_SQS_URL` | `""` | Write-Behind SQS queue URL |
| `RDS_PROXY_RW_ENDPOINT` | `""` | RDS Proxy Read/Write endpoint for Aurora |
| `RDS_PROXY_RO_ENDPOINT` | `""` | RDS Proxy Read-Only endpoint for replicas |
| `MAX_CONCURRENT_REQUESTS` | `500` | Traffic shedding threshold (*Load Shedding*) |
| `BATCH_SIZE` | `500` | Maximum worker batch size |
| `FLUSH_WINDOW_SEC` | `2` | Database flush time window (seconds) |

## Build and Push (ECR)

```bash
# Multi-platform build for Graviton (ARM64)
docker buildx build --platform linux/arm64 -t gm-stats-benchmark:latest scripts/load-test/app/

# Tag and push to ECR in shared-services
aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin <ACCOUNT_ID>.dkr.ecr.eu-central-1.amazonaws.com
docker tag gm-stats-benchmark:latest <ACCOUNT_ID>.dkr.ecr.eu-central-1.amazonaws.com/gm-perf-opt-stats:latest
docker push <ACCOUNT_ID>.dkr.ecr.eu-central-1.amazonaws.com/gm-perf-opt-stats:latest
```
