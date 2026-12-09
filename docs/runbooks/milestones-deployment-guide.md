# Master Runbook: End-to-End Milestones Deployment Guide (M1–M6)

* **Cel dokumentu:** Kompletna instrukcja orkiestracji wdrożenia infrastruktury IaC (OpenTofu / Terraform) krok po kroku przez wszystkie 6 kamieni milowych (**M1 do M6**).
* **Zgodność architektoniczna:** NFR Baseline, Sizing Model (46 313 Peak RPS), ADR-001 do ADR-012, ISO/IEC 27001:2022.
* **Główny katalog operacyjny:** `environments/perf-opt` (baza testowa 1:1) oraz kolejne środowiska `shared-services`, `dev`, `staging`, `prod`.

---

## 1. Macierz Kamieni Milowych (Milestones Matrix)

| Milestone | Tytuł etapu | Warstwy stanu / Moduły | Główne zasoby AWS | Runbook dedykowany |
| :--- | :--- | :--- | :--- | :--- |
| **M1** | Fundamenty, Sieć/Edge, Service Quotas & Szkielet Observability | `00-foundation`, `01-network-edge`, `observability-security` | AWS Organizations, SCP, Multi-Region KMS, ES256 JWT, Service Quotas (10k vCPU), 2x VPC /16, Global Accelerator, Route 53 ARC, CloudFront, WAF, AMP, AMG | `docs/runbooks/m1-foundation-network-observability.md` |
| **M2** | Warstwa Danych i DR Failover GameDay | `02-data-stateful` | 4x Aurora Global DB (PostgreSQL/MySQL Graviton db.r8g, I/O-Optimized), RDS Proxy, Valkey Cluster Mode, DynamoDB Global Tables, SQS Write-Behind & Reconciliation, Kinesis BI | `docs/runbooks/dr-failover-gameday.md` |
| **M3** | Thin Vertical Slice (`/stats` przy 41,2k RPS) | `03-compute-apps` (Slice) | ECS Fargate ARM64 dla API #1 i API #3, ALB, OTel ADOT sidecar, worker `stats_batch_upsert`, testy k6 | `docs/runbooks/load-testing-46k-rps.md` (Sekcja 3) |
| **M4** | Pełna Warstwa Compute i Canary Deployments | `03-compute-apps` (Full) | 13 odizolowanych serwisów w 5 klastrach ECS (do 273 zadań), workery Transactional Outbox i Reconciliation, AWS AppConfig LiveOps, CodeDeploy Canary z auto-rollbackiem w 15 s | `docs/runbooks/load-testing-46k-rps.md` (Sekcja 4–6) |
| **M5** | Chaos Engineering (FIS), Observability & Środowiska | `observability-security`, `environments/*` | X-Ray Tail-Based Sampling, SLO Burn Rate Alarms, AWS FIS Chaos Experiments, wdrożenie `shared-services`, `dev`, `staging`, `perf-opt`, `prod` | `docs/runbooks/chaos-fis-and-go-live-checklist.md` |
| **M6** | Zautomatyzowany Nadzór ISO 27001 i WORM Log Archive | `00-foundation`, `observability-security` | Konta `log-archive` i `security-tooling`, S3 Object Lock (Compliance 365 dni), SCP chroniące logi i S3, AWS Config Conformance Pack ISO 27001, AWS Security Hub | `docs/runbooks/iso27001-audit-evidence-extraction.md` |

---

## 2. Kolejność Wykonywania Poleceń Terraform Apply

Wdrożenie realizowane jest sekwencyjnie, aby zapobiec cyklom zależności i zagwarantować pełną obserwowalność i zgodność audytową od pierwszego kroku.

```text
  +-------------------------------------------------------------------------------+
  |  KROK 1: MILESTONE 1 (Fundamenty, Sieć / Edge, Quotas, Szkielet Monitoringu)  |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  KROK 2: MILESTONE 2 (Warstwa Danych: Aurora Global, Valkey, DynamoDB, SQS)   |
  |  + Walidacja DR Failover GameDay (RTO ≤ 15 min, RPO ≤ 5 s)                    |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  KROK 3: MILESTONE 3 (Thin Vertical Slice /stats dla API #1 i #3)             |
  |  + Test k6 wzorca Cache-Aside + Write-Behind przy 41,2k RPS                   |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  KROK 4: MILESTONE 4 (Pełna Warstwa Compute: 13 Usług w 5 Klastrach)          |
  |  + AppConfig LiveOps, CodeDeploy Canary, Outbox & Test Szczytowy 46 313 RPS   |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  KROK 5: MILESTONE 5 (Chaos FIS, X-Ray Sampling, Wdrożenie Wszystkich Kont)  |
  |  + Production Readiness Review (Bramka PRR)                                   |
  +-------------------------------------------------------------------------------+
                                          |
                                          v
  +-------------------------------------------------------------------------------+
  |  KROK 6: MILESTONE 6 (Zautomatyzowany Nadzór ISO 27001, WORM Log Archive)     |
  |  + Ekstrakcja Dowodów Audytowych (Lead Time < 1h, AWS Security Hub)           |
  +-------------------------------------------------------------------------------+
```

---

## 3. Komendy Wykonawcze per Milestone

Wszystkie komendy dla etapów M1–M4 wykonujemy domyślnie w katalogu środowiska referencyjnego `environments/perf-opt`:

```bash
cd environments/perf-opt
```

### Milestone 1: Fundamenty, Sieć/Edge i Observability

```bash
# Inicjalizacja i weryfikacja
terraform init
terraform validate

# Targeted apply dla Milestone 1
terraform apply \
  -target=module.foundation \
  -target=module.vpc_core_gaming_primary \
  -target=module.vpc_standard_gaming_primary \
  -target=module.vpc_core_gaming_dr \
  -target=module.vpc_standard_gaming_dr \
  -target=module.edge_routing \
  -target=module.observability_security

# Opcja dla lokalnego emulatora (wyłączenie Service Quotas i replik Multi-Region KMS):
# terraform apply -target=... -var="enable_service_quotas=false" -var="enable_dr_replicas=false" -var="manage_default_security_group=false"
```

### Milestone 2: Warstwa Danych i Test DR GameDay

```bash
# Targeted apply dla warstwy bazy danych i pamięci podręcznej M2
terraform apply \
  -target=module.aurora_global \
  -target=module.valkey_dynamodb \
  -target=aws_cloudwatch_metric_stream.amp_stream \
  -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
  -target=aws_iam_role.metric_stream_role \
  -target=aws_iam_role.firehose_amp_role \
  -target=aws_s3_bucket.amp_firehose_backup

# Wykonanie procedury DR GameDay (szczegóły w docs/runbooks/dr-failover-gameday.md)
./../../scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_1-global"
```

### Milestone 3: Thin Vertical Slice (`/stats` przy 41,2k RPS)

```bash
# Targeted apply dla wycinka /stats na klastrach API #1 oraz API #3
terraform apply \
  -target=module.compute_ecs[\"api_1\"] \
  -target=module.compute_ecs[\"api_3\"]

# Uruchomienie dedykowanego testu k6 dla ścieżki /stats
export TEST_MODE="stats"
./../../scripts/load-test/run-load-test.sh
```

### Milestone 4: Pełna Warstwa Compute i Wdrożenia Canary

```bash
# Aplikacja wszystkich 13 usług, workerów i włączenie CodeDeploy Canary
terraform apply \
  -target=module.compute_ecs \
  -var="enable_canary_deployment=true"

# Uruchomienie pełnego testu obciążeniowego 46 313 Peak RPS
export TEST_MODE="full"
./../../scripts/load-test/run-load-test.sh
```

### Milestone 5: Pełne Observability, Chaos FIS i Rozwinięcie Środowisk

```bash
# 1. Zastosowanie pełnego modułu Observability i Chaos w perf-opt
cd environments/perf-opt
terraform apply -target=module.observability_security

# 2. Propagacja kodu na wszystkie środowiska kont AWS
cd ../shared-services && terraform init && terraform apply -auto-approve
cd ../dev && terraform init && terraform apply -var="enable_service_quotas=false" -auto-approve
cd ../staging && terraform init && terraform apply -auto-approve
cd ../perf-opt && terraform init && terraform apply -var="enable_canary_deployment=true" -auto-approve
cd ../prod && terraform init && terraform apply -var="enable_canary_deployment=true" -auto-approve

# 3. Wykonanie checklisty Production Readiness Review (docs/runbooks/chaos-fis-and-go-live-checklist.md)
```

### Milestone 6: Zautomatyzowany Nadzór ISO 27001 i WORM Log Archive

```bash
# 1. Rozszerzenie modułu foundation o konta log-archive, security-tooling, SCP guardrails, WORM S3 i CloudTrail
cd environments/shared-services # lub konto Management
terraform apply -target=module.foundation

# 2. Aktywacja AWS Config Conformance Pack (ISO/IEC 27001:2022) i AWS Security Hub
cd ../perf-opt
terraform apply -target=module.observability_security -var="enable_compliance_framework=true"

# 3. Ekstrakcja dowodów audytowych (szczegóły w docs/runbooks/iso27001-audit-evidence-extraction.md)
export AWS_PROFILE="gm-security-tooling"
aws securityhub get-standards-control --region eu-central-1 --standards-subscription-arn "<ISO_ARN>"
```

---

## 4. Wycofanie i Czyszczenie (Teardown Order)

W przypadku konieczności pełnego zniszczenia infrastruktury, niszczenie wykonuj w odwrotnej kolejności warstw:
1. `terraform destroy -target=module.compute_ecs` (warstwa obliczeniowa)
2. `terraform destroy -target=module.aurora_global -target=module.valkey_dynamodb` (warstwa danych)
3. `terraform destroy -target=module.edge_routing -target=module.observability_security` (routing i monitoring)
4. `terraform destroy -target=module.vpc_core_gaming_dr -target=module.vpc_standard_gaming_dr -target=module.vpc_core_gaming_primary -target=module.vpc_standard_gaming_primary` (sieć VPC)
5. `terraform destroy -target=module.foundation` (fundamenty i KMS)
