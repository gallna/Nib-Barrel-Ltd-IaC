# Runbook: Milestone 5 (M5) — Chaos Engineering (AWS FIS), Observability i Production Readiness Review

* **Milestone:** M5 (`.ai/prompts/m5-chaos-fis-environments.md`)
* **Właściciel:** Observability/SRE Squad, Core Platform Squad, Security & Compliance
* **Środowiska:** `environments/shared-services`, `environments/dev`, `environments/staging`, `environments/perf-opt`, `environments/prod`
* **Warstwy stanu:** `observability-security` (X-Ray, SLO Burn Rate, FIS, Synthetics) oraz orkiestracja wszystkich kont AWS

---

## 1. Cel i Kontekst Architektoniczny

Etap M5 zamyka proces wdrożenia infrastruktury produkcyjnej:
1. **Zaawansowane Observability (`modules/observability-security`):**
   - **AWS X-Ray Tail-Based Sampling:** 100% próbkowania dla błędów (HTTP 5xx) i powolnych zapytań (naruszenia SLO p99) oraz 0,5% próbkowania ruchu normalnego (ADR-010).
   - **SLO Burn Rate Alerting:** alarmy wielookresowe dla ogólnego SLI (≥ 99,5%) oraz krytycznego `/payments` (SLO 99,99%, SEV-1 przy spalaniu 14.4x budżetu w oknie 5 minut).
   - **Syntetyczne Canaries (AWS Synthetics):** cykliczne sondowanie endpointów zdrowia we wszystkich strefach.
2. **Chaos Engineering (AWS FIS):**
   - Zautomatyzowane eksperymenty weryfikujące odporność architektury pod obciążeniem szczytowym **46 313 Peak RPS** (awaria strefy AZ, failover bazy danych, restart sharda Valkey, degradacja 3rd-party, awaria całego regionu).
3. **Wdrożenie Wielu Środowisk (`environments/`):**
   - Rozwinięcie pełnego łańcucha środowisk zgodnie z macierzą skali z Sekcji 10: `shared-services`, `dev` (skala 5%), `staging` (skala 15%, architektura 1:1 z DR), `perf-opt` (skala 100% pod testy wydajnościowe), `prod` (skala 100% z podwójnym regionem i restrykcyjnymi SCP).

---

## 2. Wdrażanie Środowisk (Terraform Apply dla Wszystkich Kont)

Wdrożenie realizowane jest zgodnie z łańcuchem promocji:

### Krok 2.1: Środowisko Narzędziowe (`shared-services`)
Zawiera globalne rejestry ECR, IAM OIDC pod GitHub Actions oraz centralne instancje monitoringu:

```bash
cd environments/shared-services
terraform init
terraform validate
terraform apply -auto-approve
```

### Krok 2.2: Środowisko Deweloperskie (`dev` — Skala 5%)
Środowisko pod szybką walidację PR i integrację zespołów (limity Service Quotas i repliki DR wyłączone):

```bash
cd environments/dev
terraform init
terraform validate
terraform apply \
  -var="enable_service_quotas=false" \
  -var="enable_dr_replicas=false" \
  -var="manage_default_security_group=false"
```

### Krok 2.3: Środowisko Przedprodukcyjne (`staging` — Skala 15%)
Architektoniczna kopia 1:1 środowiska produkcyjnego z aktywnym regionem DR (`eu-west-1`):

```bash
cd environments/staging
terraform init
terraform validate
terraform apply
```

### Krok 2.4: Środowisko Wydajnościowe (`perf-opt` — Skala 100%)
Aktywna baza do regularnych testów 46,3k RPS, FIS GameDays i benchmarków:

```bash
cd environments/perf-opt
terraform init
terraform validate
terraform apply -var="enable_canary_deployment=true"
```

### Krok 2.5: Środowisko Produkcyjne (`prod` — Skala 100%)
Produkcja z pełnym podniesieniem Service Quotas (10k vCPU Fargate), 5 klastrami ECS (do 273 zadań) i aktywną replikacją Global Database:

```bash
cd environments/prod
terraform init
terraform validate
terraform apply -var="enable_canary_deployment=true"
```

---

## 3. Scenariusze Eksperymentów AWS FIS (Chaos Engineering)

Eksperymenty FIS uruchamiane są cyklicznie w `perf-opt` (cotygodniowy GameDay) oraz `prod` (raz w miesiącu w oknie serwisowym).

### Eksperyment 1: Awaria Strefy Dostępności (AZ Blackhole)
* **Cel:** Symulacja odcięcia podsieci w strefie `eu-central-1a` na 15 minut podczas ruchu graczy.
* **Szablon FIS:** `gm-perf-opt-fis-az-blackhole`
* **Uruchomienie eksperymentu:**
```bash
TEMPLATE_ID=$(aws fis list-experiment-templates --query "experimentTemplates[?tags.Name=='gm-perf-opt-fis-az-blackhole'].id" --output text)
aws fis start-experiment --experiment-template-id "${TEMPLATE_ID}"
```
* **Oczekiwany rezultat:**
  - ALB natychmiast przestaje kierować ruch do instancji w `eu-central-1a`.
  - Serwisy ECS na Fargate w `eu-central-1b` i `eu-central-1c` przejmują 100% obciążenia.
  - ElastiCache Valkey i Aurora Global nie przerywają transakcji.
  - Spadek zewnętrznego SLI dostępności: **< 0,05%** (niewidoczny dla graczy).

---

### Eksperyment 2: Failover Instancji Writer Bazy Aurora
* **Cel:** Wymuszenie awarii głównego węzła bazy danych pod naporem zapytań `/payments` i `/stats`.
* **Wykonanie:**
```bash
aws rds failover-db-cluster \
  --db-cluster-identifier "aurora-perf-opt-api_1-primary" \
  --region eu-central-1
```
* **Oczekiwany rezultat:**
  - Amazon RDS Proxy buforuje zapytania przychodzące w kolejce połączeń.
  - Promocja repliki do roli Writera trwa **< 15 sekund**.
  - Liczba błędów HTTP 500 na endpointach API: **DOKŁADNIE ZERO** (`Target 5xx = 0`).

---

### Eksperyment 3: Utrata Sharda Valkey + Progressive Ramp-Up
* **Cel:** Restart głównego węzła Valkey i weryfikacja wzorca *Cache-Aside* przy masowym *Cache Miss*.
* **Wykonanie:**
```bash
aws elasticache reboot-cache-cluster \
  --cache-cluster-id "valkey-perf-opt-api-1-0001-001" \
  --region eu-central-1
```
* **Oczekiwany rezultat:**
  - Zapytania chybione uderzają do RDS Proxy (Reader Endpoint).
  - Pula połączeń RDS Proxy nie pozwala na przekroczenie `max_connections` w PostgreSQL.
  - SQS buforuje zapisy POST, a aplikacje stosują exponential backoff z losowym jitterem.

---

### Eksperyment 4: Wstrzyknięcie Opóźnień do Integracji Zewnętrznej (Google Play API)
* **Cel:** Weryfikacja działania mechanizmu Circuit Breaker i kolejki asynchronicznej rekoncyliacji płatności.
* **Wykonanie:** Symulacja 5-sekundowego opóźnienia i błędów 503 na porcie integracji płatności:
```bash
API1_ALB=$(cd environments/perf-opt && terraform output -json all_alb_dns_names | jq -r '.api_1')
curl -s "http://${API1_ALB}/v1/payments/simulate-upstream-outage?latency=5s&error_rate=50"
```
* **Oczekiwany rezultat:**
  - Po 5 błędnych transakcjach następuje otwarcie Circuit Breakera.
  - Płatności nie blokują wątków HTTP — klient otrzymuje potwierdzenie przyjęcia transakcji (`HTTP 202 Accepted`), a zadanie trafia do kolejki `sqs-perf-opt-api_1-payments`.
  - Worker `payments_reconciliation` przetwarza transakcje w tle.

---

### Eksperyment 5: Całkowity Failover Regionu (Route 53 ARC)
* **Cel:** Przełączenie 100% ruchu z Frankfurtu do Irlandii wg runbooka `docs/runbooks/dr-failover-gameday.md`.
* **Wykonanie i kryteria:** RTO < 15 minut, RPO < 5 sekund.

---

## 4. Production Readiness Review (Bramka Akceptacyjna PRR)

Przed skierowaniem ruchu graczy na nowo utworzone środowisko `prod` Core Platform Squad oraz Lead SRE muszą podpisać poniższą listę kontrolną:

### Filar 1: Observability & Alerting
- [ ] **Tail-Based Sampling w AWS X-Ray:** 100% próbkowania dla błędów i 0,5% dla ruchu bazowego.
  ```bash
  aws xray get-sampling-rules --query "SamplingRuleRecords[*].SamplingRule.{RuleName:RuleName,Rate:FixedRate}"
  ```
- [ ] **SLO Burn Rate Alarmy:** Alarm SEV-1 dla `/payments` (`gm-prod-slo-burn-sev1`) zintegrowany z kanałem SNS PagerDuty.
- [ ] **Syntetyczne Canaries:** Wszystkie 4 lokalizacje europejskie raportują stan `PASSED`.
  ```bash
  aws synthetics describe-canaries-last-run --query "CanariesLastRun[*].{Canary:CanaryName,Status:LastRun.Status.State}"
  ```

### Filar 2: Bezpieczeństwo i GDPR
- [ ] **Crypto-Shredding KMS (ADR-009):** Dedykowany klucz KMS pod GDPR Art. 17 utworzony w trybie Multi-Region.
- [ ] **Asymetryczny klucz JWT ES256 (ADR-006):** Klucz wygenerowany i zintegrowany z DynamoDB Global Table.
- [ ] **AWS WAFv2:** Reguła Rate Limiting (3 000 req / 5 min per IP) oraz ochrona OWASP / Log4j aktywne w trybie `BLOCK`.
- [ ] **SCPs:** Blokada tworzenia zasobów poza `eu-central-1` i `eu-west-1` aktywna na OU Gaming.

### Filar 3: Skalowanie i Limity (Peak 46 313 RPS)
- [ ] **Service Quotas:** Limit vCPU Fargate podniesiony do 10 000 vCPU w obu regionach.
- [ ] **ECS Flota Obliczeniowa:** 13 usług wdrożonych, minimalna liczba zadań ≥ 93, autoskalowanie do 273 zadań.
  ```bash
  aws ecs list-services --cluster gm-prod-api-1 --query "serviceArns"
  ```
- [ ] **RDS Proxy:** Pule połączeń skonfigurowane z `max_connections_percent = 90`.

### Filar 4: Resilience & Disaster Recovery
- [ ] **Replikacja Global Database:** `AuroraGlobalDBReplicationLag` < 1 000 ms.
- [ ] **DynamoDB Global Tables:** Stan replikacji w `eu-west-1` to `ACTIVE`.
- [ ] **Route 53 ARC:** Kontrolki routingu przetestowane i sprawne na płaszczyźnie danych.

### Filar 5: LiveOps & Continuous Delivery
- [ ] **AWS AppConfig:** Profile konfiguracyjne dla Load Sheddingu i bilansu gry zweryfikowane pod kątem JSON Schema.
- [ ] **AWS CodeDeploy:** Grupy canary `10% -> 50% -> 100%` z automatycznym cofaniem w < 15 s przetestowane w środowisku `staging`.
