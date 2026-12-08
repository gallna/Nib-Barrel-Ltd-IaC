# Runbook Operacyjny: Pełny Test Obciążeniowy Ekosystemu przy 46 313 Peak RPS & Canary Deployments

* **Wersja:** 2.0 (Milestone 4 — Pełna Warstwa Compute, LiveOps AppConfig & CodeDeploy Canary)
* **Właściciel:** Core Platform Squad, Security/IAM & Observability/SRE
* **Środowisko:** `perf-opt` (reprezentacja produkcji w skali 1:1)
* **Data aktualizacji:** 2026-12-08

---

## 1. Cel i Kontekst Biznesowy

Celem procedury jest całościowa empiryczna weryfikacja wielodomenowego modelu wydajnościowego (**Sizing Model**) przy jednoczesnym generowaniu pełnego ruchu szczytowego **46 313 Peak RPS** na wszystkie 13 usług w 5 klastrach ECS Fargate Graviton ARM64.

Test weryfikuje odporność poszczególnych domen na interferencję (*Blast Radius Protection*), automatyczne skalowanie do **273 zadań Fargate w szczycie**, zachowanie mechanizmów bezpieczeństwa (*Idempotency-Key*, bezstanowe JWT ES256, *Transactional Outbox*, rekoncyliacja płatności), zdalne sterowanie balansem i *Load Sheddingiem* przez **AWS AppConfig** oraz automatyczne wycofywanie wdrożeń kanarkowych przez **AWS CodeDeploy** po naruszeniu budżetu błędów SLI (ADR-011).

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

### Izolacja Klastrów i Alokacja Ruchu:
- **Klaster 1 (`api-1` / *Pythodorus 3* — 75M MAU):** 21 527 RPS na `/stats`, 2 274 RPS na `/auth`, 387 RPS na `/payments` (Min: 36 zadań, Max: 117 zadań)
- **Klaster 2 (`api-2` / *Theognis per Megara* — 1M MAU):** 668 RPS na `/stats`, 71 RPS na `/auth`, 12 RPS na `/payments` (Min: 9 zadań, Max: 20 zadań)
- **Klaster 3 (`api-3` / *Agrippa Mosa 1 & 2* — 52M MAU):** 15 353 RPS na `/stats`, 1 622 RPS na `/auth`, 276 RPS na `/payments` (Min: 30 zadań, Max: 87 zadań)
- **Klaster 4 (`api-4` / *Dienekes Plaza Android* — 6M MAU):** 3 671 RPS na `/stats`, 388 RPS na `/auth`, 66 RPS na `/payments` (Min: 12 zadań, Max: 34 zadań)
- **Klaster 5 (`web` / *Dienekes Plaza Web BFF* — 1M MAU):** 375 RPS na `/*` (Min: 6 zadań, Max: 15 zadań)
- **Łączna flota compute:** **93 zadania min**, skalowanie do **273 zadań max w szczycie**.

---

## 2. Kryteria Akceptacji i SLI/SLO Modelu

| Komponent / Metryka | Wartość Wymagana (SLO) | Pomiar / Źródło | Weryfikacja Architektury |
| :--- | :--- | :--- | :--- |
| **Opóźnienie p99 `/payments`** | **< 400 ms** | k6 / OTel / CloudWatch | Gwarancja ACID na instancji Writer + Outbox |
| **Dostępność SLI `/payments`** | **≥ 99,99%** (błędy < 0,01%) | CloudWatch ALB Target 5xx | Odizolowane zasoby przed skokami `/stats` |
| **Opóźnienie p99 `/auth`** | **< 100 ms** (cel < 35 ms) | k6 / OTel | Weryfikacja in-memory JWT ES256 (< 0,5 ms) |
| **Dostępność SLI `/auth`** | **≥ 99,95%** | CloudWatch ALB Target 5xx | Niezależność od baz SQL (DynamoDB Sessions) |
| **Opóźnienie p99 `/stats`** | **< 150 ms** | k6 / OTel | Valkey Cache Hit Ratio > 95% (< 2 ms) |
| **Dostępność SLI `/stats`** | **≥ 99,90%** | CloudWatch ALB Target 5xx | Buforowanie asynchroniczne SQS (< 15 ms) |
| **Skrajna Pojemność Fargate** | **273 zadania** w piku | ECS DesiredCount | Zgodność z sufitami w Sekcji 3.3 |
| **Transactional Outbox Worker** | **100% dostarczonych zdarzeń** | CloudWatch / BI S3 Lake | Brak utraconych zdarzeń finansowych |
| **Payments Idempotency** | **Zero duplikatów** transakcji | Valkey SET NX / SQL Unique | Sprawdzenie atomowe `Idempotency-Key` |
| **3rd-Party Reconciliation** | **Automatyczna rekoncyliacja** | SQS Reconciliation Queue | Obsługa opóźnień Google Play Billing |
| **AppConfig LiveOps Dynamic** | **Natychmiastowa zmiana limitu** | CloudWatch 429 Metrics | Zmiana parametrów bez restartu kontenerów |
| **CodeDeploy Canary Rollback** | **Cofnięcie w < 15 s** | CodeDeploy Events / Alarms | Ochrona budżetu błędów (ADR-011) |

---

## 3. Architektura Izolacji i Przepływ Ruchu

```text
                                [ Internet / Anycast Edge ]
                                             |
                                  AWS Global Accelerator
                                             |
                         +-------------------+-------------------+
                         |                                       |
                   (core-gaming VPC)                    (standard-gaming VPC)
             +-----------+-----------+             +-------------+-------------+
             |                       |             |             |             |
           ALB #1                  ALB #3        ALB #2        ALB #4        ALB Web
       (Pythodorus 3)          (Agrippa Mosa)   (Theognis)  (Dienekes App) (Dienekes Web)
             |                       |             |             |             |
     +-------+-------+               |             |             |             v
     |       |       |               |             |             |        [ service-web ]
     v       v       v               v             v             v        (min 6, max 15)
  /stats   /auth  /payments      (Podział na    (Podział na   (Podział na
  (ARM64) (ARM64) (ARM64)        3 serwisy)     3 serwisy)    3 serwisy)
     |       |       |
     |       |       +---> Valkey Idempotency (SET NX) -> Aurora Writer (ACID)
     |       |             +--> outbox_events -> [ worker-transactional_outbox ] -> BI Firehose
     |       |             +--> 3rd-party SQS  -> [ worker-payments_reconciliation ]
     |       |
     |       +-----------> In-Memory ES256 Verify -> DynamoDB Global Table (Sessions / TTL)
     |
     +-------------------> Valkey Cache-Aside (GET) -> Aurora Read Replica (Miss)
                           +--> Valkey Atomic Update (POST) -> SQS Buffer
                                +--> [ worker-stats_batch_upsert ] -> Aurora Writer (Upsert co 2s)
```

---

## 4. Przygotowanie i Walidacja Środowiska

### Krok 1: Weryfikacja Wdrożenia Pełnej Warstwy M4
Upewnij się, że środowisko `perf-opt` zostało skonfigurowane ze wszystkimi 13 usługami i 5 klastrami:

```bash
cd environments/perf-opt
terraform init
terraform validate

# Sprawdzenie wygenerowanych punktów ALB
terraform output all_alb_dns_names
```

### Krok 2: Probing Zdrowia Wszystkich Klastrów (`/healthz`)
Zweryfikuj stan wszystkich punktów wejściowych przed obciążeniem:

```bash
ALB_NAMES=$(terraform output -json all_alb_dns_names)

for cluster in api_1 api_2 api_3 api_4 web; do
    dns=$(echo "${ALB_NAMES}" | jq -r ".${cluster}")
    echo -n "Probing ${cluster} (${dns})... "
    status=$(curl -s -o /dev/null -w "%{http_code}" "http://${dns}/healthz" || echo "FAIL")
    if [ "$status" == "200" ]; then
        echo "[OK 200]"
    else
        echo "[FAILED: ${status}]"
    fi
done
```

---

## 5. Scenariusze Testowe (Procedura Wykonawcza)

### Scenariusz A: Pełny Test Ruchu Szczytowego (46 313 Peak RPS)

Uruchomienie rozproszonego testu z użyciem `scripts/load-test/full-envelope-load-test.js`:

```bash
# Uruchomienie pełnego runnera w trybie 'full'
export TEST_MODE="full"
./scripts/load-test/run-load-test.sh
```

#### Fazy Wykonania:
1. **00:00 – 02:00 (Warm-up):** Rampa od 2 000 do 15 000 RPS. Weryfikacja wstępnego rozgrzania pul połączeń RDS Proxy i Valkey.
2. **02:00 – 05:00 (Daytime Traffic):** 25 000 RPS. Wzrost DesiredCount w serwisach ECS.
3. **05:00 – 10:00 (Peak Ramp-up):** Płynny wzrost do **46 313 RPS**. Obserwacja autoskalowania do 273 zadań Fargate Graviton ARM64.
4. **10:00 – 20:00 (Steady State Peak):** 10 minut stałego naporu **46 313 RPS**.
   - Weryfikacja: p99 `/payments` < 400 ms, p99 `/auth` < 100 ms, p99 `/stats` < 150 ms.
   - Weryfikacja zerowej liczby konfliktów idempotencji i poprawnego działania outbox workera.
5. **20:00 – 23:00 (Cooldown & Scale-in):** Redukcja do 5 000 RPS i weryfikacja płynnego wygaszania zadań bez przerywania aktywnych transakcji.

---

### Scenariusz B: Zdalne Sterowanie LiveOps & Load Shedding przez AWS AppConfig

Sprawdzenie dynamicznej zmiany parametrów środowiskowych **bez restartu kontenerów ECS**:

1. **Obserwacja stanu wyjściowego:**
   Wszystkie kontenery działają z limitem `max_in_flight_requests = 500`. Przy 46,3k RPS wskaźnik HTTP 429 wynosi ~0%.
2. **Aktualizacja konfiguracji w AWS AppConfig:**
   Obniżenie limitu `max_in_flight_requests` do `200` w celu ochrony systemu przed spowolnieniem bazy danych:

```bash
CLUSTER="gm-perf-opt-api-1"
APP_ID=$(terraform output -json appconfig_application_ids | jq -r '.api_1')

# Utworzenie nowej wersji konfiguracji z obniżonym limitem
NEW_VERSION=$(aws appconfig create-hosted-configuration-version \
    --application-id "${APP_ID}" \
    --configuration-profile-id $(aws appconfig list-configuration-profiles --application-id "${APP_ID}" --query "Items[0].Id" --output text) \
    --content-type "application/json" \
    --content fileb://<(echo '{"load_shedding":{"enabled":true,"max_in_flight_requests":200,"shed_status_code":429,"retry_after_seconds":60},"game_balance":{"xp_multiplier":1.0,"gold_multiplier":1.0,"drop_rate_boost":false},"circuit_breakers":{"google_play_error_threshold_pct":20.0,"google_play_timeout_sec":3.0,"reconciliation_delay_sec":15},"dr_mode":{"warmup_active":false,"traffic_pct":100}}') \
    --query "VersionNumber" --output text)

# Uruchomienie wdrożenia kanarkowego AppConfig (growth 20% / 5 min)
aws appconfig start-deployment \
    --application-id "${APP_ID}" \
    --environment-id "perf-opt" \
    --deployment-strategy-id "${CLUSTER}-canary-strategy" \
    --configuration-profile-id $(aws appconfig list-configuration-profiles --application-id "${APP_ID}" --query "Items[0].Id" --output text) \
    --configuration-version "${NEW_VERSION}"
```

3. **Weryfikacja zachowania aplikacji:**
   - W ciągu kolejnych sekund kontenery pobierają nową konfigurację przez SDK / Agent.
   - Pojawiają się kontrolowane odpowiedzi `HTTP 429 Too Many Requests` z nagłówkiem `Retry-After: 60`.
   - **Liczba restartów zadań ECS wynosi DOKŁADNIE ZERO** (`Task Restarts = 0`).

---

### Scenariusz C: Wdrożenie Canary (AWS CodeDeploy) i Automatyczny Rollback (ADR-011)

Weryfikacja procedury bezpiecznego wdrażania kodu aplikacji w trybie `ECSCanary10Percent5Minutes` z automatycznym cofaniem przy naruszeniu budżetu błędów SLI:

1. **Inicjalizacja wdrożenia Canary (10% ruchu):**
   Wdrożenie nowego obrazu kontenera przez CodeDeploy:
```bash
aws deploy create-deployment \
    --application-name "gm-perf-opt-api-1-codedeploy-app" \
    --deployment-group-name "gm-perf-opt-api-1-payments-canary-dg" \
    --deployment-config-name "CodeDeployDefault.ECSCanary10Percent5Minutes" \
    --description "Test Canary deployment for /payments service"
```

2. **Obserwacja przesunięcia ruchu na ALB:**
   - CodeDeploy uruchamia zadania w grupie *Green Target Group*.
   - Weryfikuje zdrowie na porcie testowym (8080).
   - Przesuwa **10% ruchu produkcyjnego** na wersję Green przez 5 minut (*Bake Time*).

3. **Wstrzyknięcie syntetycznego błędu na zadaniach kanarkowych (Chaos Injection):**
   Wywołanie błędów 5XX na grupie Green w celu naruszenia alarmu SLO:
```bash
# Wstrzyknięcie błędów na porcie testowym lub ścieżce canary
curl -s "http://${API1_ALB}:8080/v1/payments/fault-inject"
```

4. **Weryfikacja automatycznego Rollbacku:**
   - Alarm CloudWatch `gm-perf-opt-api-1-payments-sli-error-budget` przechodzi w stan `ALARM`.
   - AWS CodeDeploy w czasie **< 15 sekund** automatycznie cofa ruch do wersji *Blue* (100% z powrotem na stabilną wersję).
   - Ruch produkcyjny na pozostałych 90% nie odnotowuje przestoju.
   - Budżet błędów nie zostaje wyczerpany.

---

## 6. Monitorowanie w Czasie Rzeczywistym

### Kluczowe Metryki PromQL w Amazon Managed Grafana (AMG):

1. **Ruch całkowity na sekundę (Per-Domain RPS):**
   ```promql
   sum(rate(http_requests_total[1m])) by (endpoint, cluster)
   ```

2. **Opóźnienie p99 na ścieżce płatności (`/payments`):**
   ```promql
   histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket{endpoint="payments_checkout"}[1m])) by (le)) * 1000
   ```
   *Wymóg:* Wykres poniżej **400 ms** (zielony).

3. **Weryfikacja autoryzacji in-memory (`/auth/verify`):**
   ```promql
   histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket{endpoint="auth_verify"}[1m])) by (le)) * 1000
   ```
   *Wymóg:* Wykres poniżej **35 ms** (typowe < 2 ms dla ES256).

4. **Odpowiedzi Load Shedding (HTTP 429):**
   ```promql
   sum(rate(http_requests_total{status="429"}[1m])) by (cluster)
   ```

5. **Wskaźnik powtórzeń Idempotency-Key (`SET NX` hits):**
   ```promql
   sum(rate(payments_idempotent_replays_total[1m]))
   ```

---

## 7. Wnioski i Kryteria Gotowości do Milestone 5 (Go / No-Go)

Procedura uznana jest za zakończoną sukcesem, jeśli:
- [ ] System przyjął i ustabilizował pełny ruch **46 313 Peak RPS** na wszystkich 13 usługach.
- [ ] Zmierzone opóźnienia p99 spełniły wymagania: `/payments` < 400 ms, `/auth` < 100 ms, `/stats` < 150 ms.
- [ ] Całkowite zewnętrzne SLI dostępności wyniosło **≥ 99,50%** (błędy 5xx < 0,5%), a wewnętrzne SLI `/payments` osiągnęło **≥ 99,99%**.
- [ ] Flota ECS Fargate ARM64 Graviton przeskalowała się automatycznie w oparciu o Target Tracking do **273 zadań**.
- [ ] Zmiana parametrów *Load Shedding* przez AWS AppConfig zaczęła obowiązywać natychmiast bez restartowania kontenerów.
- [ ] Symulacja awarii kanarka CodeDeploy zakończyła się automatycznym wycofaniem ruchu w czasie **< 15 sekund**.
