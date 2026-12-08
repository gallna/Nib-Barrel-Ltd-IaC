# Nib-Barrel Reference Benchmark Container (`/stats` + Worker)

Ten mikrokontener stanowi minimalną referencyjną implementację serwisu `/stats` oraz workera *Batch Upsert* na architekturę **AWS Graviton ARM64**.

## Główne Funkcjonalności

1. **Dual Role (`SERVICE_ROLE`):**
   - `stats`: Serwer HTTP na porcie 8080 realizujący ścieżki `/v1/stats/*` oraz `/healthz`.
   - `worker-stats_batch_upsert`: Proces tła konsumujący wiadomości z kolejki Amazon SQS i wykonujący zbiorcze zapisy do relacyjnej bazy Aurora co 2 sekundy (do 500 rekordów).
2. **Wzorzec Cache-Aside + Write-Behind (ADR-005):**
   - `GET /v1/stats/:id`: Odczyt z Valkey (`X-Cache: HIT`). Przy braku klucza odczyt z bazy i zapis w cache z TTL 24h ± 15 min.
   - `POST /v1/stats/:id`: Atomowa inkrementacja statystyk w Valkey, asynchroniczne odłożenie zdarzenia w SQS i natychmiastowa odpowiedź `202 Accepted` (<15 ms).
3. **Load Shedding:**
   - Wbudowany ogranicznik współbieżności chroniący pętlę zdarzeń przed zalaniem przy skokach ruchu.
   - Jeśli liczba żądań w toku (`in_flight`) przekroczy `MAX_CONCURRENT_REQUESTS` (domyślnie 500 na zadanie), kontener natychmiast odrzuca nowe żądania kodem `429 Too Many Requests` z nagłówkiem `Retry-After: 1`, utrzymując SLO `p99 < 150 ms` dla żądań już przetwarzanych.
4. **Telemetria OpenTelemetry (ADR-010):**
   - Integracja z lokalnym sidecarem ADOT (`http://127.0.0.1:4317` / `http://127.0.0.1:4318`).

## Zmienne Środowiskowe

| Zmienna | Domyślna | Opis |
| :--- | :--- | :--- |
| `SERVICE_ROLE` | `stats` | Rola: `stats` lub `worker-stats_batch_upsert` |
| `PORT` | `8080` | Port HTTP serwera |
| `VALKEY_ENDPOINT` | `""` | Adres klastra Valkey (ElastiCache) |
| `STATS_SQS_URL` | `""` | URL kolejki SQS Write-Behind |
| `RDS_PROXY_RW_ENDPOINT` | `""` | Read/Write endpoint RDS Proxy do Aurory |
| `RDS_PROXY_RO_ENDPOINT` | `""` | Read-Only endpoint RDS Proxy do replik |
| `MAX_CONCURRENT_REQUESTS` | `500` | Próg odcinania ruchu (*Load Shedding*) |
| `BATCH_SIZE` | `500` | Maksymalna wielkość paczki workera |
| `FLUSH_WINDOW_SEC` | `2` | Okno czasowe zrzucania paczki do bazy (sekundy) |

## Budowanie i Publikacja (ECR)

```bash
# Budowanie wieloplatformowe dla Graviton (ARM64)
docker buildx build --platform linux/arm64 -t gm-stats-benchmark:latest scripts/load-test/app/

# Tagowanie i push do ECR w shared-services
aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin <ACCOUNT_ID>.dkr.ecr.eu-central-1.amazonaws.com
docker tag gm-stats-benchmark:latest <ACCOUNT_ID>.dkr.ecr.eu-central-1.amazonaws.com/gm-perf-opt-stats:latest
docker push <ACCOUNT_ID>.dkr.ecr.eu-central-1.amazonaws.com/gm-perf-opt-stats:latest
```
