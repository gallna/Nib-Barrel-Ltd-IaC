# Resilient AWS Gaming Infrastructure (IaC)

Kompletna infrastruktura jako kod (**OpenTofu / Terraform**) dla wieloregionowego ekosystemu **6 gier** (5 tytułów mobilnych Android oraz 1 wersja Web) na platformie AWS w Europie.

System został zaprojektowany dla skali **134M MAU** i szczytowego obciążenia **46 313 Peak RPS** (*Sizing Envelope*), gwarantując dostępność **SLI ≥ 99,5%**, **RPO ≤ 5 minut** oraz **RTO ≤ 15 minut** przy pełnej zgodności z RODO (GDPR).

---

## 1. Status Realizacji Projektu (Roadmap M1–M5)

Wdrożenie realizowane jest etapowo (*Walking Skeleton* + wczesna walidacja DR i obciążenia 46,3k RPS przed budową pozostałych usług):

- [x] **M1: Fundamenty, Sieć/Edge, Service Quotas i Szkielet Observability** (`foundation`, `network-vpc`, `edge-routing`, szkielet `observability-security`, środowisko `perf-opt`)
- [x] **M2: Warstwa Danych i DR Failover GameDay** (`data-aurora-global`, `data-valkey-dynamodb` + runbook weryfikacji RPO/RTO)
- [x] **M3: Thin Vertical Slice** (`compute-ecs-fargate` na ECS Fargate ARM64 Graviton + worker Batch Upsert + test obciążeniowy k6 dla 38,5–41,2k RPS)
- [x] **M4: Pełna Warstwa Compute i Canary** (13 odizolowanych serwisów w 5 klastrach ECS Fargate ARM64, LiveOps AppConfig, workery Transactional Outbox i rekoncyliacji 3rd-party, autoskalowanie do 273 zadań i wdrożenia CodeDeploy Canary z automatycznym rollbackiem)
- [ ] **M5: Pełne Observability, Chaos Engineering (FIS) i Środowiska** (X-Ray Tail-Based Sampling, SLO Burn Rate, AWS FIS, spięcie `shared-services`, `dev`, `staging`, `perf-opt`, `prod`)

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
│   │   └── tagging-policy.md          # Obowiązkowe tagi i konwencja nazewnictwa zasobów
│   ├── adr/
│   │   └── ADR-001.md ... ADR-011.md  # Rejestr Decyzji Architektonicznych (Architecture Decision Records)
│   └── runbooks/                      # Trwałe procedury operacyjne SRE (DR GameDay, Load Test, FIS Go-Live)
├── modules/                           # Reużywalne moduły OpenTofu / Terraform
│   ├── foundation/                    # [M1/M4] AWS Organizations, SCP, Multi-Region KMS, ES256 JWT, Service Quotas
│   ├── network-vpc/                   # [M1] VPC /16 (core-gaming, standard-gaming), 3 AZ, 9 podsieci, NAT, Endpoints
│   ├── edge-routing/                  # [M1] Global Accelerator, Route 53 ARC, CloudFront, AWS WAFv2
│   ├── observability-security/        # [M1/M5] AMP, AMG, SNS, X-Ray Tail-Based Sampling, SLO Burn Rate, FIS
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

## 5. Kolejność wdrożenia warstw (Terraform)

Wdrożenie infrastruktury realizowane jest sekwencyjnie w 4 niezależnych warstwach stanu (*State Layers*), eliminując zależności cykliczne:

1. **Warstwa 00 — Fundamenty (`00-foundation`):**
   - Moduł: `modules/foundation`
   - Zasoby: Klucze Multi-Region KMS (General, Crypto-Shredding, asymetryczny klucz ES256 do podpisywania JWT), role IAM OIDC, AWS Organizations, Service Quotas.
2. **Warstwa 01 — Sieć i Brzeg (`01-network-edge`):**
   - Moduły: `modules/network-vpc`, `modules/edge-routing`
   - Zasoby: VPC `/16` (`core-gaming`, `standard-gaming` w `eu-central-1` i `eu-west-1`), NAT Gatewaye z pulą EIP, endpointy AWS PrivateLink, AWS Global Accelerator, Route 53 ARC, CloudFront i reguły AWS WAFv2.
3. **Warstwa 02 — Dane i Stan (`02-data-stateful`):**
   - Moduły: `modules/data-aurora-global`, `modules/data-valkey-dynamodb`
   - Zasoby: 4 klastry Aurora Global Database (I/O-Optimized), pule połączeń RDS Proxy (RW/RO), 4 klastry ElastiCache Valkey (Cluster Mode), DynamoDB Global Tables (sesje uwierzytelniania), kolejki SQS (*Write-Behind* oraz *Payments Reconciliation*), potok BI Kinesis Firehose do S3.
4. **Warstwa 03 — Obliczenia i Aplikacje (`03-compute-apps`):**
   - Moduły: `modules/compute-ecs-fargate`, `modules/observability-security`
   - Zasoby: 5 klastrów ECS Fargate Graviton ARM64 (`api-1`, `api-2`, `api-3`, `api-4`, `web`), 13 odizolowanych usług z routingiem po ścieżkach na ALB (`/stats`, `/auth`, `/payments`, `/*`), workery *Batch Upsert*, *Transactional Outbox* oraz *Payments Reconciliation*, aplikacje AWS AppConfig LiveOps z walidacją schematów JSON, reguły autoskalowania Target Tracking (do 273 zadań) oraz grupy wdrożeniowe AWS CodeDeploy Canary (`10% -> 50% -> 100%`) z automatycznym rollbackiem.
5. **Orkiestracja w środowisku (`environments/perf-opt`):**
   - Wszystkie moduły są spinane w katalogu środowiska docelowego (`cd environments/perf-opt`).
   - Polecenie `terraform apply` wykonuje się na tym poziomie po wcześniejszej walidacji.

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
