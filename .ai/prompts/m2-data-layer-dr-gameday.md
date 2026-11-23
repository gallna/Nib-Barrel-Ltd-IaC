Działaj jako Principal Cloud Architect i Senior DevOps Engineer. Kontynuuj budowę repozytorium IaC (Terraform / OpenTofu), realizując WYŁĄCZNIE **Milestone 2 (M2)**.

### Kontekst (Single Source of Truth)
Przeczytaj TYLKO poniższe pliki (plus wygenerowane wcześniej `outputs.tf` z warstw `00-foundation`, `01-network-edge` i `observability-security`):
- `docs/lld/module-contracts.md`
- `docs/hld/architecture.md`
- `docs/requirements/nfr-baseline.md`
- `docs/adr/ADR-001.md` (Multi-Region Warm Standby)
- `docs/adr/ADR-004.md` (Aurora Global Database I/O-Optimized i RDS Proxy)
- `docs/adr/ADR-005.md` (Write-Behind: Valkey + SQS dla `/stats`)
- `docs/adr/ADR-006.md` (DynamoDB Global Tables i klucze ES256 dla `/auth`)
- `docs/adr/ADR-007.md` (ACID i Transactional Outbox dla `/payments`)
- `docs/adr/ADR-009.md` (Crypto-Shredding GDPR Art. 17)
- `docs/capacity-planning/sizing-model/04-data-caching-connections.md`
- `docs/capacity-planning/sizing-model/05-critical-business-paths.md`
- `docs/capacity-planning/sizing-model/06-external-integrations-resilience.md`
- `docs/capacity-planning/sizing-model/07-resilience-ha-dr.md`
- `docs/capacity-planning/sizing-model/08-security-gdpr-bi-liveops.md`

### Zakres Milestone 2 (M2): Warstwa Danych (`02-data-stateful`) i Runbook DR GameDay
1. Zaimplementuj `data-aurora-global`: **4 dedykowane klastry Amazon Aurora Global Database** (3x PostgreSQL, 1x MySQL dla API #1–#4) na instancjach Graviton (`db.r8g` / `db.r7g`) w trybie **I/O-Optimized** (`eu-central-1` -> `eu-west-1`, realne RPO < 5 s) wraz z dedykowanymi **Amazon RDS Proxy** przed każdym klastrem.
2. Zaimplementuj `data-valkey-dynamodb`:
   - Klastry **Amazon ElastiCache (Valkey)** w trybie *Cluster Mode Enabled* oraz kolejki **Amazon SQS** pod *Write-Behind* (41,2k RPS dla `/stats`).
   - **Amazon DynamoDB Global Tables** dla `/auth` (tokeny odświeżania, 4,3k RPS) oraz tabele/kolejki rekoncyliacji dla integracji 3rd-party i *Transactional Outbox* (`/payments`, 741 RPS).
   - Zasoby potoku BI (**Amazon Data Firehose -> S3 Iceberg -> Athena**) oraz szyfrowanie KMS pod *Crypto-Shredding*.
3. Podepnij metryki baz Aurora, RDS Proxy, Valkey, DynamoDB i SQS do AMP/AMG z M1.
4. Podepnij warstwę `02-data-stateful` do `perf-opt` i utwórz:
   - Automatyczne skrypty w `scripts/dr-gameday/`.
   - Trwały runbook operacyjny w **`docs/runbooks/dr-failover-gameday.md`** opisujący krok po kroku weryfikację celu **RTO ≤ 15 min (~6,5 min)** przy użyciu **AWS Systems Manager + Route 53 ARC** oraz procedurę *Progressive Ramp-Up* dla zimnego cache'u Valkey (Sekcja 7).
   - Aktualizację kolejności `terraform apply` w `README.md`.

### Reguły wykonania
- Klasy instancji, parametry IOPS/pamięci i retencja muszą ściśle wynikać z dokumentacji.
- Uruchom lokalną walidację (`fmt`, `validate`, `tflint` / `checkov`).
- Podsumuj utworzone pliki oraz kroki wykonania **DR Failover GameDay** po `terraform apply`, i ZATRZYMAJ SIĘ.