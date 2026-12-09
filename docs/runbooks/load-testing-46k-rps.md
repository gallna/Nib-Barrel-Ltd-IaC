# Runbook: Milestone 3 & 4 (M3–M4) — Testy Obciążeniowe 41,2k–46,3k RPS, LiveOps i Wdrożenia Canary

* **Milestones:** M3 (`.ai/prompts/m3-thin-vertical-slice-stats.md`) & M4 (`.ai/prompts/m4-full-compute-canary.md`)
* **Właściciel:** Core Platform Squad, Application Engineers & Observability/SRE
* **Środowisko:** `environments/perf-opt` (reprezentacja produkcji w skali 1:1)
* **Warstwy stanu:** `03-compute-apps` (`module.compute_ecs`, `modules/compute-ecs-fargate`)

---

## 1. Cel i Kontekst Architektoniczny

Etapy M3 i M4 wdrażają warstwę obliczeniową na klastrach **Amazon ECS na AWS Fargate ARM64 (Graviton)**:

### Podział na Etapy:
1. **Milestone 3 (Thin Vertical Slice):**
   - Wdrożenie wyłącznie pionowego wycinka dla ścieżki `/stats` na klastrach generujących >95% ruchu: **API #1 (*Pythodorus 3*)** oraz **API #3 (*Agrippa Mosa*)**.
   - Weryfikacja wzorca *Cache-Aside + Write-Behind*: zapytania GET serwowane z ElastiCache Valkey (< 2 ms), mutacje POST buforowane atomowo w Amazon SQS i asynchronicznie zapisywane partiami (*Batch Upsert*, do 500 rekordów co 2 s) do instancji Aurora Writer.
   - Test obciążeniowy k6 do poziomu **38,5–41,2 tys. RPS na `/stats`**.
2. **Milestone 4 (Pełna Warstwa Compute i Canary Deployments):**
   - Rozszerzenie do kompletnego ekosystemu **13 odizolowanych serwisów w 5 klastrach ECS** (`api-1`, `api-2`, `api-3`, `api-4`, `web`).
   - Wdrożenie workerów *Transactional Outbox* (`/payments` -> S3 BI Data Lake) oraz rekoncyliacji 3rd-party (Google Play Billing).
   - Autoskalowanie Target Tracking do **273 zadań Fargate w szczycie** (minimum 93 zadania).
   - Dynamiczny LiveOps i *Load Shedding* przez **AWS AppConfig** (zmiana progów i parametrów w locie bez restartu kontenerów).
   - Stopniowe wdrożenia kanarkowe (**AWS CodeDeploy Canary 10% -> 50% -> 100%**) z automatycznym rollbackiem w czasie **< 15 s** po naruszeniu budżetu błędów SLI (ADR-011).
   - Pełny test obciążeniowy ekosystemu przy **46 313 Peak RPS**.

### Rozkład Ruchu Szczytowego w Ekosystemie (46 313 Peak RPS):

```text
+----------------------------------------------------------------------------------------------------------+
|                                        PEŁNY ENVELOPE (46 313 Peak RPS)                                  |
+--------------------+---------------------+--------------------+--------------------+---------------------+
| Ścieżka / Domena   | Udział w Ruchu      | Szczytowy RPS      | Docelowe SLO       | Docelowe Opóźnienie |
+--------------------+---------------------+--------------------+--------------------+---------------------+
| /stats             | 88,99%              | 41 219 RPS         | 99,90%             | p99 < 150 ms        |
| /auth              |  9,40%              |  4 355 RPS         | 99,95%             | p99 < 100 ms        |
| /payments          |  1,60%              |    741 RPS         | 99,99% (Krytyczne) | p99 < 400 ms        |
| Dienekes Web (BFF) |  0,81% (sub-kanał)  |    375 RPS         | 99,50%             | p99 < 250 ms        |
+--------------------+---------------------+--------------------+--------------------+---------------------+
```

---

## 2. Wymagania Wstępne i Budowa Obrazu Aplikacji

1. **Wdrożone warstwy M1 i M2:**
   - Sieć, KMS, Service Quotas, Aurora Global Database, Valkey, DynamoDB i SQS aktywne w `perf-opt`.
2. **Budowa kontenera referencyjnego (Sample Benchmark App):**
   W katalogu `scripts/load-test/app/` znajduje się referencyjna aplikacja w Go z obsługą OpenTelemetry, klienta Valkey, SQS, AppConfig oraz endpointów `/stats`, `/auth`, `/payments` i `/healthz`:
   ```bash
   cd scripts/load-test/app
   docker build -t sample-gaming-app:latest .
   cd ../../..
   ```

---

## 3. Milestone 3: Wdrożenie i Test Wycinka `/stats` (41,2k RPS)

### Krok 3.1: Komendy Terraform Apply dla Milestone 3
Wdrożenie dedykowanych klastrów API #1 i API #3 dla wycinka `/stats` oraz workera `stats_batch_upsert`:

```bash
cd environments/perf-opt

terraform init
terraform validate

# Targeted apply dla Milestone 3 (API #1 oraz API #3)
terraform plan \
  -target=module.compute_ecs[\"api_1\"] \
  -target=module.compute_ecs[\"api_3\"] \
  -out=m3.tfplan

terraform apply m3.tfplan
```

*Wersja z własnym obrazem kontenera lub na emulatorze:*
```bash
terraform apply \
  -target=module.compute_ecs[\"api_1\"] \
  -target=module.compute_ecs[\"api_3\"] \
  -var="stats_container_image=sample-gaming-app:latest" \
  -var="enable_service_quotas=false" \
  -var="manage_default_security_group=false"
```

### Krok 3.2: Weryfikacja Punktów Wejściowych dla M3
```bash
# Sprawdzenie wyjść kompatybilności wstecznej dla M3
terraform output stats_slice_alb_dns_names

# Probowanie zdrowia /healthz
API1_ALB=$(terraform output -json stats_slice_alb_dns_names | jq -r '.api_1')
curl -s -i "http://${API1_ALB}/healthz" | grep "200 OK"
```

### Krok 3.3: Uruchomienie Testu Obciążeniowego `/stats` (Mode 'stats')
Symulacja szczytu **41 219 RPS** skierowanego na ścieżkę `/stats` w API #1 i API #3:

```bash
export TEST_MODE="stats"
./scripts/load-test/run-load-test.sh
```

### Krok 3.4: Kryteria Akceptacji Milestone 3
- [ ] Opóźnienie p99 dla `/stats` < 150 ms (Valkey hit < 2 ms).
- [ ] Dostępność SLI `/stats` ≥ 99,90%.
- [ ] Głębokość kolejki SQS `stats` pozostaje stabilna (worker `stats_batch_upsert` opróżnia do 500 zdarzeń co 2 s).
- [ ] Brak błędów połączeń w RDS Proxy.

---

## 4. Milestone 4: Wdrożenie Pełnej Warstwy Compute (13 Usług, AppConfig, Canary)

### Krok 4.1: Komendy Terraform Apply dla Milestone 4
Wdrożenie kompletu 5 klastrów ECS (`api-1`, `api-2`, `api-3`, `api-4`, `web`), 13 odizolowanych usług, workerów Outbox i Payments Reconciliation, aplikacji AWS AppConfig LiveOps oraz grup CodeDeploy Canary:

```bash
cd environments/perf-opt

# Planowanie pełnej warstwy obliczeniowej z włączonym Canary
terraform plan \
  -target=module.compute_ecs \
  -var="enable_canary_deployment=true" \
  -out=m4.tfplan

# Aplikacja pełnego ekosystemu Compute
terraform apply m4.tfplan
```

*Wersja bez targetów (pełne zsynchronizowanie stanu środowiska `perf-opt`):*
```bash
terraform apply -var="enable_canary_deployment=true"
```

### Krok 4.2: Weryfikacja Wszystkich 13 Usług i Punktów Wejściowych ALB
```bash
# Odczyt wszystkich adresów ALB
terraform output all_alb_dns_names

# Probowanie wszystkich 5 punktów wejściowych
ALB_NAMES=$(terraform output -json all_alb_dns_names)
for cluster in api_1 api_2 api_3 api_4 web; do
    dns=$(echo "${ALB_NAMES}" | jq -r ".${cluster}")
    echo -n "Probing ${cluster} (${dns})... "
    status=$(curl -s -o /dev/null -w "%{http_code}" "http://${dns}/healthz" || echo "FAIL")
    echo "[HTTP ${status}]"
done
```

---

## 5. Scenariusze Testowe Milestone 4

### Scenariusz A: Pełny Test Ekosystemu przy 46 313 Peak RPS
Symulacja pełnego ruchu szczytowego na wszystkie domeny jednocześnie (`/stats`, `/auth`, `/payments`, `web`):

```bash
export TEST_MODE="full"
./scripts/load-test/run-load-test.sh
```

#### Fazy Wykonania:
1. **00:00 – 02:00 (Warm-up):** Rampa od 2 000 do 15 000 RPS. Weryfikacja wstępnego rozgrzania pul połączeń RDS Proxy i Valkey.
2. **02:00 – 05:00 (Daytime Traffic):** 25 000 RPS. Wzrost DesiredCount w serwisach ECS.
3. **05:00 – 10:00 (Peak Ramp-up):** Płynny wzrost do **46 313 RPS**. Obserwacja autoskalowania do 273 zadań Fargate Graviton ARM64.
4. **10:00 – 20:00 (Steady State Peak):** 10 minut stałego naporu **46 313 RPS**.
   - Weryfikacja: p99 `/payments` < 400 ms, p99 `/auth` < 100 ms, p99 `/stats` < 150 ms.
   - Weryfikacja zerowej liczby konfliktów idempotencji i sprawnego działania outbox workera.
5. **20:00 – 23:00 (Cooldown & Scale-in):** Redukcja do 5 000 RPS i weryfikacja płynnego wygaszania zadań bez przerywania aktywnych transakcji.

---

### Scenariusz B: Zdalne Sterowanie LiveOps & Load Shedding przez AWS AppConfig

Sprawdzenie dynamicznej modyfikacji parametrów środowiskowych **bez restartu kontenerów ECS**:

1. **Obserwacja stanu wyjściowego:**
   Wszystkie kontenery działają z limitem `max_in_flight_requests = 500`. Przy 46,3k RPS wskaźnik HTTP 429 wynosi ~0%.
2. **Aktualizacja konfiguracji w AWS AppConfig:**
   Obniżenie limitu `max_in_flight_requests` do `200` w celu natychmiastowej ochrony bazy danych:

```bash
CLUSTER="gm-perf-opt-api-1"
APP_ID=$(terraform output -json appconfig_application_ids | jq -r '.api_1')
PROFILE_ID=$(aws appconfig list-configuration-profiles --application-id "${APP_ID}" --query "Items[0].Id" --output text)

# Utworzenie nowej wersji konfiguracji z obniżonym limitem
NEW_VERSION=$(aws appconfig create-hosted-configuration-version \
    --application-id "${APP_ID}" \
    --configuration-profile-id "${PROFILE_ID}" \
    --content-type "application/json" \
    --content fileb://<(echo '{"load_shedding":{"enabled":true,"max_in_flight_requests":200,"shed_status_code":429,"retry_after_seconds":60},"game_balance":{"xp_multiplier":1.0,"gold_multiplier":1.0,"drop_rate_boost":false},"circuit_breakers":{"google_play_error_threshold_pct":20.0,"google_play_timeout_sec":3.0,"reconciliation_delay_sec":15},"dr_mode":{"warmup_active":false,"traffic_pct":100}}') \
    --query "VersionNumber" --output text)

# Uruchomienie wdrożenia AppConfig
aws appconfig start-deployment \
    --application-id "${APP_ID}" \
    --environment-id "perf-opt" \
    --deployment-strategy-id "AppConfig.AllAtOnce" \
    --configuration-profile-id "${PROFILE_ID}" \
    --configuration-version "${NEW_VERSION}"
```

3. **Weryfikacja zachowania aplikacji:**
   - W ciągu kilku sekund kontenery pobierają nową konfigurację.
   - Pojawiają się kontrolowane odpowiedzi `HTTP 429 Too Many Requests` z nagłówkiem `Retry-After: 60`.
   - **Liczba restartów kontenerów wynosi DOKŁADNIE ZERO** (`Task Restarts = 0`).

---

### Scenariusz C: Wdrożenie Canary (AWS CodeDeploy) i Automatyczny Rollback (ADR-011)

Weryfikacja procedury bezpiecznego wdrażania kodu w trybie `ECSCanary10Percent5Minutes` z automatycznym wycofywaniem po naruszeniu budżetu błędów SLI:

1. **Inicjalizacja wdrożenia Canary (10% ruchu):**
```bash
aws deploy create-deployment \
    --application-name "gm-perf-opt-api-1-codedeploy-app" \
    --deployment-group-name "gm-perf-opt-api-1-payments-canary-dg" \
    --deployment-config-name "CodeDeployDefault.ECSCanary10Percent5Minutes" \
    --description "Test Canary deployment for /payments service"
```

2. **Obserwacja przesunięcia ruchu na ALB:**
   - CodeDeploy powołuje zadania Green i testuje je na porcie 8080.
   - Przesuwa **10% ruchu** na wersję Green na 5 minut (*Bake Time*).

3. **Wstrzyknięcie syntetycznego błędu na zadaniach kanarkowych (Chaos Injection):**
```bash
API1_ALB=$(terraform output -json all_alb_dns_names | jq -r '.api_1')
curl -s "http://${API1_ALB}:8080/v1/payments/fault-inject"
```

4. **Weryfikacja automatycznego Rollbacku:**
   - Alarm CloudWatch `gm-perf-opt-api-1-payments-sli-error-budget` przechodzi w stan `ALARM`.
   - AWS CodeDeploy w czasie **< 15 sekund** automatycznie cofa ruch do stabilnej wersji Blue.
   - 90% ruchu produkcyjnego nie odnotowuje przestoju.

---

## 6. Kluczowe Metryki PromQL w Amazon Managed Grafana (AMG)

1. **Ruch całkowity na sekundę per domena:**
   ```promql
   sum(rate(http_requests_total[1m])) by (endpoint, cluster)
   ```
2. **Opóźnienie p99 dla `/payments` (< 400 ms):**
   ```promql
   histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket{endpoint="payments_checkout"}[1m])) by (le)) * 1000
   ```
3. **Opóźnienie p99 dla `/auth` (< 100 ms):**
   ```promql
   histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket{endpoint="auth_verify"}[1m])) by (le)) * 1000
   ```
4. **Odpowiedzi Load Shedding (HTTP 429):**
   ```promql
   sum(rate(http_requests_total{status="429"}[1m])) by (cluster)
   ```

---

## 7. Procedura Wycofania (Rollback Warstwy Compute)

```bash
cd environments/perf-opt

terraform destroy \
  -target=module.compute_ecs
```
