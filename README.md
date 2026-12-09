# Resilient AWS Gaming Infrastructure (IaC)

Kompletna infrastruktura jako kod (**OpenTofu / Terraform**) dla wieloregionowego ekosystemu **6 gier** (5 tytułów mobilnych Android oraz 1 wersja Web) na platformie AWS w Europie.

System został zaprojektowany dla skali **134M MAU** i szczytowego obciążenia **46 313 Peak RPS** (*Sizing Envelope*), gwarantując dostępność **SLI ≥ 99,5%**, **RPO ≤ 5 minut** oraz **RTO ≤ 15 minut** przy pełnej zgodności z RODO (GDPR).

---

## 1. Status Realizacji Projektu (Roadmap M1–M6)

Wdrożenie realizowane jest etapowo (*Walking Skeleton* + wczesna walidacja DR i obciążenia 46,3k RPS przed budową pozostałych usług):

- [x] **M1: Fundamenty, Sieć/Edge, Service Quotas i Szkielet Observability** (`foundation`, `network-vpc`, `edge-routing`, szkielet `observability-security`, środowisko `perf-opt`)
- [x] **M2: Warstwa Danych i DR Failover GameDay** (`data-aurora-global`, `data-valkey-dynamodb` + runbook weryfikacji RPO/RTO)
- [x] **M3: Thin Vertical Slice** (`compute-ecs-fargate` na ECS Fargate ARM64 Graviton + worker Batch Upsert + test obciążeniowy k6 dla 38,5–41,2k RPS)
- [x] **M4: Pełna Warstwa Compute i Canary** (13 odizolowanych serwisów w 5 klastrach ECS Fargate ARM64, LiveOps AppConfig, workery Transactional Outbox i rekoncyliacji 3rd-party, autoskalowanie do 273 zadań i wdrożenia CodeDeploy Canary z automatycznym rollbackiem)
- [x] **M5: Pełne Observability, Chaos Engineering (FIS) i Środowiska** (X-Ray Tail-Based Sampling, SLO Burn Rate, AWS FIS, spięcie `shared-services`, `dev`, `staging`, `perf-opt`, `prod`)
- [ ] **M6: Zautomatyzowany Nadzór Zgodności ISO 27001 i WORM Log Archive** (konta `log-archive` i `security-tooling`, S3 Object Lock w trybie Compliance 365 dni, SCP chroniące logi i S3, AWS Config Conformance Pack ISO 27001, AWS Security Hub)

---

## 2. Kluczowe Parametry i Cele Operacyjne (SLA / SLO)

| Parametr | Wartość docelowa | Realna wydajność architektury |
| :--- | :--- | :--- |
| **Skala użytkowników** | 134,0M MAU / 11,6M DAU | ~96k–103k jednoczesnych graczy (CCU) |
| **Szczytowy ruch (Peak RPS)** | 43 215 RPS (wzór) | **46 313 RPS** (*Sizing Envelope*) |
| **Zewnętrzne SLI (Dostępność)** | **≥ 99,5%** (maks. 216 min/mies.) | Wewnętrzne SLO: `/payments` **99,99%**, `/auth` **99,95%**, `/stats` **99,90%** |
| **Recovery Point Objective (RPO)** | **≤ 5 minut** | **< 5 sekund** (Aurora Global DB + DynamoDB Global Tables + SQS) |
| **Recovery Time Objective (RTO)** | **≤ 15 minut** | **~6 minut 30 sekund** (Warm Standby + Route 53 ARC) |
| **Regiony AWS (GDPR)** | Wyłącznie EOG | Primary: **`eu-central-1`** (Frankfurt) \| DR: **`eu-west-1`** (Irlandia) |

---

## 3. Przegląd Architektury i Obsługiwanych Gier

Architektura opiera się na sprawdzonych usługach zarządzanych AWS (*boring technology*) z rygorystyczną izolacją *blast radius* per gra oraz per ścieżka biznesowa (`/stats` 89%, `/auth` 9,4%, `/payments` 1,6%):

* **Fundamenty i Governance:** **AWS Organizations** (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`), **SCP** blokujące regiony spoza UE, **IAM OIDC** dla GitHub Actions, klucze **Multi-Region AWS KMS** (w tym dedykowany klucz pod *Crypto-Shredding* GDPR Art. 17 oraz asymetryczny klucz ES256 do podpisywania tokenów JWT per ADR-006) oraz zautomatyzowane podnoszenie **AWS Service Quotas** (np. 10k vCPU Fargate per region).
* **Edge & Routing Globalny:** **AWS Global Accelerator** (Anycast IP) sterowany przez **Route 53 ARC** (przełączenie regionu w <30 s bez zależności od TTL DNS) oraz **Amazon CloudFront + AWS WAFv2** (rate limiting, ochrona OWASP / Log4j, Origin Failover) dla *Dienekes Plaza Web*.
* **Warstwa Obliczeniowa:** **Amazon ECS na AWS Fargate (ARM64 / Graviton)** podzielony na 5 klastrów i **13 odizolowanych serwisów** (osobne pule zasobów i autoskalowanie dla `/stats`, `/auth`, `/payments` oraz `web`).
* **Warstwa Danych i Cache:**
  * **API #1** (*Pythodorus 3* — 75M MAU): **Aurora PostgreSQL** (`db.r8g.16xlarge`) + **ElastiCache Valkey** (6 shardów).
  * **API #2** (*Theognis per Megara* — 1M MAU): **Aurora PostgreSQL** (`db.r8g.xlarge`) + **ElastiCache Valkey** (1 shard).
  * **API #3** (*Agrippa Mosa* + *Agrippa Mosa 2* — 52M MAU): **Aurora PostgreSQL** (`db.r8g.12xlarge`) + **ElastiCache Valkey** (4 shardy).
  * **API #4** (*Dienekes Plaza* Android + Web — 6M MAU): **Aurora MySQL** (`db.r8g.4xlarge`) + **ElastiCache Valkey** (2 shardy).
  * Wszystkie klastry chronione przez **Amazon RDS Proxy** (Endpointy RW/RO) oraz wspierane przez **DynamoDB Global Tables** (sesje `/auth`) i **Amazon SQS** (buforowanie *Write-Behind* dla `/stats` oraz rekoncyliacja 3rd-party dla `/payments`).
* **LiveOps & Safe Continuous Delivery:**
  * **AWS AppConfig:** dynamiczne sterowanie balansem rozgrywki i mechanizmem *Load Shedding* (zmiana progów przeciążeniowych w locie bez restartu kontenerów).
  * **AWS CodeDeploy (ECS Canary):** stopniowe wdrożenia canary (`10% -> 50% -> 100%` w trybie `ECSCanary10Percent5Minutes`) z automatycznym wycofywaniem w 15 sekund po naruszeniu budżetu błędów SLI.

---

## 4. Struktura Repozytorium i Ważne Lokalizacje

```text
.
├── .ai/
│   └── prompts/                       # Wersjonowane prompty (Prompt-as-Code) dla kolejnych Milestones (M1–M5)
├── docs/                              # Single Source of Truth (Architektura, Wyliczenia, Governance, Runbooki)
│   ├── requirements/
│   │   └── nfr-baseline.md            # Surowe wymagania biznesowe, metryki gier i cele SLA/DR
│   ├── capacity-planning/
│   │   └── sizing-model/              # Rozbity na 12 plików model wydajnościowy (01-... do 12-...)
│   ├── hld/
│   │   └── architecture.md            # High-Level Design, diagramy przepływów i model Warm Standby
│   ├── lld/
│   │   └── module-contracts.md        # Kontrakty wejść/wyjść modułów oraz podział warstw stanu
│   ├── governance/
│   │   ├── cidr-plan.md               # Plan adresacji IPAM (/16 per VPC) dla wszystkich kont AWS
│   │   ├── tagging-policy.md          # Obowiązkowe tagi i konwencja nazewnictwa zasobów
│   │   └── iso27001-compliance-framework.md # Ramy zgodności ISO 27001:2022 i Macierz SoA
│   ├── adr/
│   │   └── ADR-001.md ... ADR-012.md  # Rejestr Decyzji Architektonicznych (Architecture Decision Records)
│   └── runbooks/                      # Trwałe procedury operacyjne SRE (M1–M6, DR GameDay, Load Test, FIS Go-Live)
│       ├── m1-foundation-network-observability.md  # [M1] Fundamenty, sieć, edge, limity i monitoring
│       ├── dr-failover-gameday.md                  # [M2] Warstwa danych i weryfikacja RPO/RTO
│       ├── load-testing-46k-rps.md                 # [M3/M4] Wycinek /stats oraz pełny pik 46,3k RPS z Canary
│       ├── chaos-fis-and-go-live-checklist.md      # [M5] Scenariusze FIS, X-Ray i bramka PRR
│       ├── iso27001-audit-evidence-extraction.md   # [M6] Pozyskiwanie dowodów ISO 27001 i WORM S3 Object Lock
│       └── milestones-deployment-guide.md          # Przewodnik wdrożeniowy end-to-end krok po kroku
├── modules/                           # Reużywalne moduły OpenTofu / Terraform
│   ├── foundation/                    # [M1/M4/M6] AWS Organizations, SCP, Multi-Region KMS, ES256 JWT, Service Quotas
│   ├── network-vpc/                   # [M1] VPC /16 (core-gaming, standard-gaming), 3 AZ, 9 podsieci, NAT, Endpoints
│   ├── edge-routing/                  # [M1] Global Accelerator, Route 53 ARC, CloudFront, AWS WAFv2
│   ├── observability-security/        # [M1/M5/M6] AMP, AMG, SNS, X-Ray, SLO Burn Rate, FIS, Config, Security Hub
│   ├── data-aurora-global/            # [M2] Aurora Global Database (PG/MySQL), I/O-Optimized, RDS Proxy
│   ├── data-valkey-dynamodb/          # [M2/M4] ElastiCache Valkey, DynamoDB Global Tables, SQS Write-Behind & Reconciliation
│   └── compute-ecs-fargate/           # [M3/M4] Klastry ECS, Fargate ARM64, ALB Routing, AppConfig LiveOps, CodeDeploy Canary
├── environments/                      # Konfiguracje środowisk z izolowanymi warstwami stanu
│   ├── shared-services/               # ECR, CI/CD, Managed Grafana
│   ├── dev/                           # Środowisko deweloperskie i Ephemeral PRs (skala 5%)
│   ├── staging/                       # Bramka przedprodukcyjna z aktywnym DR (skala 15%)
│   ├── perf-opt/                      # Wierna kopia produkcji w skali 1:1 (aktywna baza dla M1–M4)
│   └── prod/                          # Środowisko produkcyjne (Frankfurt + Irlandia)
├── scripts/                           # Narzędzia pomocnicze (testy DR GameDay, k6 load-tests, sample app)
├── Makefile                           # Automatyzacja formatowania, walidacji i skanowania bezpieczeństwa
└── README.md                          # Ten plik
```

---

## 5. Kolejność wdrożenia warstw i komendy Terraform per Milestone

Wdrożenie infrastruktury realizowane jest sekwencyjnie w 4 niezależnych warstwach stanu (*State Layers*), eliminując zależności cykliczne. Wszystkie kroki dla etapów M1–M4 realizowane są w katalogu środowiska referencyjnego `environments/perf-opt`:

```bash
cd environments/perf-opt
terraform init
terraform validate
```

### Krok 1 — Milestone 1 (M1): Fundamenty, Sieć/Edge i Szkielet Observability
- **Moduły:** `modules/foundation`, `modules/network-vpc`, `modules/edge-routing`, `modules/observability-security`
- **Runbook operacyjny:** [`docs/runbooks/m1-foundation-network-observability.md`](docs/runbooks/m1-foundation-network-observability.md)
- **Polecenie wdrożenia (Standardowe):**
  ```bash
  terraform apply \
    -target=module.foundation \
    -target=module.vpc_core_gaming_primary \
    -target=module.vpc_standard_gaming_primary \
    -target=module.vpc_core_gaming_dr \
    -target=module.vpc_standard_gaming_dr \
    -target=module.edge_routing \
    -target=module.observability_security
  ```
- *Flagi dla emulatora AWS:* dodaj `-var="enable_service_quotas=false" -var="enable_dr_replicas=false" -var="manage_default_security_group=false"`.

### Krok 2 — Milestone 2 (M2): Warstwa Danych i Test DR GameDay
- **Moduły:** `modules/data-aurora-global`, `modules/data-valkey-dynamodb` + Kinesis/CloudWatch Metric Streams
- **Runbook operacyjny:** [`docs/runbooks/dr-failover-gameday.md`](docs/runbooks/dr-failover-gameday.md)
- **Polecenie wdrożenia:**
  ```bash
  terraform apply \
    -target=module.aurora_global \
    -target=module.valkey_dynamodb \
    -target=aws_cloudwatch_metric_stream.amp_stream \
    -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
    -target=aws_iam_role.metric_stream_role \
    -target=aws_iam_role.firehose_amp_role \
    -target=aws_s3_bucket.amp_firehose_backup
  ```
- **Weryfikacja DR:** uruchomienie skryptu `./../../scripts/dr-gameday/dr-failover.sh` i weryfikacja RTO ≤ 15 min oraz RPO ≤ 5 s.

### Krok 3 — Milestone 3 (M3): Thin Vertical Slice (`/stats` przy 41,2k RPS)
- **Moduły:** `modules/compute-ecs-fargate` (klastry API #1 oraz API #3, worker `stats_batch_upsert`)
- **Runbook operacyjny:** [`docs/runbooks/load-testing-46k-rps.md`](docs/runbooks/load-testing-46k-rps.md) (Sekcja 3)
- **Polecenie wdrożenia:**
  ```bash
  terraform apply \
    -target=module.compute_ecs[\"api_1\"] \
    -target=module.compute_ecs[\"api_3\"]
  ```
- **Weryfikacja obciążeniowa:** `./../../scripts/load-test/run-load-test.sh` w trybie `export TEST_MODE="stats"`.

### Krok 4 — Milestone 4 (M4): Pełna Warstwa Compute i Wdrożenia Canary
- **Moduły:** `modules/compute-ecs-fargate` (komplet 13 usług w 5 klastrach, workery Outbox i Reconciliation, AWS AppConfig LiveOps, AWS CodeDeploy Canary)
- **Runbook operacyjny:** [`docs/runbooks/load-testing-46k-rps.md`](docs/runbooks/load-testing-46k-rps.md) (Sekcje 4–6)
- **Polecenie wdrożenia:**
  ```bash
  terraform apply \
    -target=module.compute_ecs \
    -var="enable_canary_deployment=true"
  ```
- **Weryfikacja obciążeniowa i LiveOps:** pełny pik 46 313 Peak RPS (`export TEST_MODE="full"`), zmiana parametrów AppConfig w locie oraz symulacja rollbacku CodeDeploy w <15 s.

### Krok 5 — Milestone 5 (M5): Chaos FIS, Observability i Rozwinięcie Środowisk
- **Moduły:** `modules/observability-security` (X-Ray Tail-Based Sampling, alarmy SLO Burn Rate, eksperymenty AWS FIS), orkiestracja kont AWS
- **Runbook operacyjny:** [`docs/runbooks/chaos-fis-and-go-live-checklist.md`](docs/runbooks/chaos-fis-and-go-live-checklist.md) oraz [`docs/runbooks/milestones-deployment-guide.md`](docs/runbooks/milestones-deployment-guide.md)
- **Polecenie wdrożenia w perf-opt oraz na wszystkich kontach:**
  ```bash
  # 1. Zastosowanie pełnego modułu Observability & FIS w perf-opt
  terraform apply -target=module.observability_security

  # 2. Propagacja na kolejne środowiska
  cd ../shared-services && terraform init && terraform apply -auto-approve
  cd ../dev && terraform init && terraform apply -var="enable_service_quotas=false" -auto-approve
  cd ../staging && terraform init && terraform apply -auto-approve
  cd ../prod && terraform init && terraform apply -var="enable_canary_deployment=true" -auto-approve
  ```

### Krok 6 — Milestone 6 (M6): Zautomatyzowany Nadzór ISO 27001 i WORM Log Archive
- **Moduły:** `modules/foundation` (konta `log-archive` i `security-tooling`, SCP guardrails), `modules/observability-security` (AWS Config Conformance Pack ISO 27001, AWS Security Hub)
- **Runbook operacyjny:** [`docs/runbooks/iso27001-audit-evidence-extraction.md`](docs/runbooks/iso27001-audit-evidence-extraction.md)
- **Polecenie wdrożenia:**
  ```bash
  # 1. Rozszerzenie organizacji o konta bezpieczeństwa i guardrails SCP
  cd environments/shared-services
  terraform apply -target=module.foundation

  # 2. Wdrożenie AWS Config Conformance Pack i Security Hub
  cd ../perf-opt
  terraform apply -target=module.observability_security -var="enable_compliance_framework=true"
  ```
- **Weryfikacja audytowa:** wygenerowanie raportu zgodności ISO 27001 w czasie < 1 roboczogodziny wg runbooka audytowego.

---

## 6. Instrukcja Uruchomienia Testów Obciążeniowych (Milestone 3 & 4)

Po zaaplikowaniu infrastruktury w środowisku `perf-opt` wykonaj poniższe kroki w celu empirycznej weryfikacji architektury:

### A. Pełny Test Ekosystemu przy 46 313 Peak RPS (Milestone 4):
Test uruchamia symulację pełnego ruchu na wszystkie 13 usług jednocześnie (`/stats` 41,2k RPS, `/auth` 4,3k RPS, `/payments` 741 RPS, `web` 375 RPS):

```bash
# 1. Przejdź do katalogu środowiska i zweryfikuj wyjścia ALB
cd environments/perf-opt
terraform output all_alb_dns_names

# 2. Uruchom pełny test k6 (Full Compute Envelope)
cd ../..
export TEST_MODE="full"
./scripts/load-test/run-load-test.sh
```

### B. Test Pionowego Wycinka `/stats` przy 41,2k RPS (Milestone 3 — Thin Slice):
Test skupiony wyłącznie na weryfikacji wzorca *Cache-Aside + Write-Behind* na dwóch największych klastrach API #1 i API #3:

```bash
export TEST_MODE="stats"
./scripts/load-test/run-load-test.sh
```

### C. Weryfikacja LiveOps & Load Shedding (AWS AppConfig) oraz CodeDeploy Canary:
Szczegółowe instrukcje dynamicznej modyfikacji parametrów przeciążeniowych w locie (bez restartu kontenerów) oraz symulacji automatycznego rollbacku wdrożenia kanarkowego po naruszeniu budżetu błędów SLI znajdują się w runbooku operacyjnym:
- **`docs/runbooks/load-testing-46k-rps.md`**
