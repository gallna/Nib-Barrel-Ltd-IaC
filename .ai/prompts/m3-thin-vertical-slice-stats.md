Działaj jako Principal Cloud Architect i Senior DevOps Engineer. Kontynuuj budowę repozytorium IaC (Terraform / OpenTofu), realizując WYŁĄCZNIE **Milestone 3 (M3)**.

### Kontekst (Single Source of Truth)
Przeczytaj TYLKO poniższe pliki (plus wygenerowane wcześniej `outputs.tf` z warstw `00`, `01`, `02` i `observability`):
- `docs/lld/module-contracts.md`
- `docs/hld/architecture.md`
- `docs/adr/ADR-003.md` (ECS na AWS Fargate ARM64 i izolacja per ścieżka)
- `docs/adr/ADR-005.md` (Wzorzec Write-Behind: Valkey + SQS + Batch Upsert dla `/stats`)
- `docs/adr/ADR-010.md` (OpenTelemetry ADOT)
- `docs/capacity-planning/sizing-model/01-architectural-assumptions.md`
- `docs/capacity-planning/sizing-model/03-compute-ecs-domain-isolation.md`
- `docs/capacity-planning/sizing-model/05-critical-business-paths.md`

### Zakres Milestone 3 (M3): Thin Vertical Slice (`/stats` przy 41,2k RPS)
1. Zaimplementuj reużywalny moduł `compute-ecs-fargate` (klastry ECS na **AWS Fargate ARM64 / Graviton**, ALB, autoskalowanie, sidecar **OpenTelemetry ADOT**), parametryzując usługi mapą (`for_each`), aby na tym etapie uruchomić **wyłącznie pionowy wycinek dla ścieżki `/stats`** (w szczególności dla klastrów **API #1 i API #3**, które generują >95% ruchu) wraz z workerem *Batch Upsert* (SQS -> Aurora co 2 s).
2. Przygotuj:
   - Definicję testu obciążeniowego (np. k6) oraz minimalny kontener referencyjny (echo/benchmark z SDK OTel, klientem Valkey/SQS i obsługą *Load Shedding*) w `scripts/load-test/`.
   - Trwały runbook operacyjny w **`docs/runbooks/load-testing-46k-rps.md`** ze szczegółową instrukcją symulacji szczytu **38,5–41,2 tys. RPS na `/stats`** (a docelowo **46 313 Peak RPS**) w środowisku `perf-opt` oraz kryteriami weryfikacji `sizing-model`.
   - Aktualizację kolejności `terraform apply` w `README.md`.

### Reguły wykonania
- Rozmiary vCPU/RAM, limity autoskalowania i konfiguracja *Write-Behind* muszą wynikać z dokumentacji.
- Uruchom lokalną walidację (`fmt`, `validate`, `tflint` / `checkov`).
- Podsumuj utworzone pliki oraz instrukcję uruchomienia testu obciążeniowego `/stats` po `terraform apply`, i ZATRZYMAJ SIĘ.