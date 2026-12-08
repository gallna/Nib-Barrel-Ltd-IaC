# Resilient AWS Gaming Infrastructure (IaC)

Kompletna infrastruktura jako kod (**OpenTofu / Terraform**) dla wieloregionowego ekosystemu **6 gier** (5 tytułów mobilnych Android oraz 1 wersja Web) na platformie AWS w Europie.

System został zaprojektowany dla skali **134M MAU** i szczytowego obciążenia **46 313 Peak RPS** (*Sizing Envelope*), gwarantując dostępność **SLI ≥ 99,5%**, **RPO ≤ 5 minut** oraz **RTO ≤ 15 minut** przy pełnej zgodności z RODO (GDPR).

---

## 1. Status Realizacji Projektu (Roadmap M1–M5)

Wdrożenie realizowane jest etapowo (*Walking Skeleton* + wczesna walidacja DR i obciążenia 46,3k RPS przed budową pozostałych usług):

- [x] **M1: Fundamenty, Sieć/Edge, Service Quotas i Szkielet Observability** (`foundation`, `network-vpc`, `edge-routing`, szkielet `observability-security`, środowisko `perf-opt`)
- [x] **M2: Warstwa Danych i DR Failover GameDay** (`data-aurora-global`, `data-valkey-dynamodb` + runbook weryfikacji RPO/RTO)
- [x] **M3: Thin Vertical Slice** (`compute-ecs-fargate` na ECS Fargate ARM64 Graviton + worker Batch Upsert + test obciążeniowy k6 dla 38,5–41,2k RPS)
- [ ] **M4: Pełna Warstwa Compute i Canary** (13 serwisów w 5 klastrach, LiveOps AppConfig, CodeDeploy Canary)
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

* **Fundamenty i Governance:** **AWS Organizations** (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`), **SCP** blokujące regiony spoza UE, **IAM OIDC** dla GitHub Actions, klucze **Multi-Region AWS KMS** (w tym klucz pod *Crypto-Shredding* GDPR Art. 17) oraz zautomatyzowane podnoszenie **AWS Service Quotas** (np. 10k vCPU Fargate per region).
* **Edge & Routing Globalny:** **AWS Global Accelerator** (Anycast IP) sterowany przez **Route 53 ARC** (przełączenie regionu w <30 s bez zależności od TTL DNS) oraz **Amazon CloudFront + AWS WAFv2** (rate limiting, ochrona OWASP / Log4j, Origin Failover) dla *Dienekes Plaza Web*.
* **Warstwa Obliczeniowa:** **Amazon ECS na AWS Fargate (ARM64 / Graviton)** podzielony na 5 klastrów i **13 odizolowanych serwisów** (osobne pule zasobów i autoskalowanie dla `/stats`, `/auth`, `/payments` oraz `web`).
* **Warstwa Danych i Cache:**
  * **API #1** (*Pythodorus 3* — 75M MAU): **Aurora PostgreSQL** (`db.r8g.16xlarge`) + **ElastiCache Valkey** (6 shardów).
  * **API #2** (*Theognis per Megara* — 1M MAU): **Aurora PostgreSQL** (`db.r8g.xlarge`) + **ElastiCache Valkey** (1 shard).
  * **API #3** (*Agrippa Mosa* + *Agrippa Mosa 2* — 52M MAU): **Aurora PostgreSQL** (`db.r8g.12xlarge`) + **ElastiCache Valkey** (4 shardy).
  * **API #4** (*Dienekes Plaza* Android + Web — 6M MAU): **Aurora MySQL** (`db.r8g.4xlarge`) + **ElastiCache Valkey** (2 shardy).
  * Wszystkie klastry chronione przez **Amazon RDS Proxy** (Endpointy RW/RO) oraz wspierane przez **DynamoDB Global Tables** (sesje `/auth`) i **Amazon SQS** (buforowanie *Write-Behind* dla `/stats`).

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
│   ├── foundation/                    # [M1] AWS Organizations, SCP, IAM/OIDC, Multi-Region KMS, Service Quotas
│   ├── network-vpc/                   # [M1] VPC /16 (core-gaming, standard-gaming), 3 AZ, 9 podsieci, NAT, Endpoints
│   ├── edge-routing/                  # [M1] Global Accelerator, Route 53 ARC, CloudFront, AWS WAFv2
│   ├── observability-security/        # [M1/M5] AMP, AMG, SNS, X-Ray Tail-Based Sampling, SLO Burn Rate, FIS
│   ├── data-aurora-global/            # [M2] Aurora Global Database (PG/MySQL), I/O-Optimized, RDS Proxy
│   ├── data-valkey-dynamodb/          # [M2] ElastiCache Valkey (Cluster Mode), DynamoDB Global Tables, SQS
│   └── compute-ecs-fargate/           # [M3/M4] Klastry ECS, Fargate ARM64, ALB Path Routing, CodeDeploy Canary
├── environments/                      # Konfiguracje środowisk z izolowanymi warstwami stanu
│   ├── shared-services/               # ECR, CI/CD, Managed Grafana
│   ├── dev/                           # Środowisko deweloperskie i Ephemeral PRs (skala 5%)
│   ├── staging/                       # Bramka przedprodukcyjna z aktywnym DR (skala 15%)
│   ├── perf-opt/                      # Wierna kopia produkcji w skali 1:1 (aktywna baza dla M1–M3)
│   └── prod/                          # Środowisko produkcyjne (Frankfurt + Irlandia)
├── scripts/                           # Narzędzia pomocnicze (testy DR GameDay, k6 load-tests, generator danych)
├── Makefile                           # Automatyzacja formatowania, walidacji i skanowania bezpieczeństwa
└── README.md                          # Ten plik

---

## 5. Kolejność wdrożenia warstw (Terraform)
1. `modules/foundation` (KMS, IAM, Service Quotas)
2. `modules/network-vpc` (VPC, Endpoints, NAT GW)
3. `modules/edge-routing` (Global Accelerator, Route 53 ARC, WAFv2)
4. `modules/observability-security` (AMP, AMG, SNS)
5. `modules/data-aurora-global` (Aurora Global DB, RDS Proxy RW/RO)
6. `modules/data-valkey-dynamodb` (Valkey, DynamoDB, SQS Write-Behind, BI Pipeline)
7. `modules/compute-ecs-fargate` (Klastry ECS, Fargate ARM64, ALB Path Routing, ADOT Sidecar, Autoscaling, Workery Batch Upsert)
8. Środowisko docelowe w `environments/perf-opt` (gdzie moduły są orkiestrowane; uruchom `terraform apply` tutaj)

---

## 6. Instrukcja Uruchomienia Testu Obciążeniowego `/stats` (Milestone 3)

Po zaaplikowaniu infrastruktury w środowisku `perf-opt` wykonaj poniższe kroki, aby zweryfikować zachowanie systemu pod obciążeniem **38,5k – 41,2k RPS** (oraz surge do **46 313 Peak RPS**):

```bash
# 1. Przejdź do katalogu środowiska i zweryfikuj wyjścia
cd environments/perf-opt
terraform output stats_slice_alb_dns_names

# 2. Sprawdź dostępność endpointów health check
API1_ALB=$(terraform output -json stats_slice_alb_dns_names | jq -r '.api_1')
curl -i "http://${API1_ALB}/healthz"

# 3. Uruchom test obciążeniowy k6 za pomocą dedykowanego runnera
cd ../..
./scripts/load-test/run-load-test.sh

# 4. Monitoruj metryki w czasie rzeczywistym
# Szczegółowa procedura, zapytania PromQL i progi akceptacji SLO p99 < 150 ms
# znajdują się w dedykowanym runbooku:
# docs/runbooks/load-testing-46k-rps.md
```


