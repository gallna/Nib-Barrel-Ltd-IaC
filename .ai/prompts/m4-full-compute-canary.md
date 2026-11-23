Działaj jako Principal Cloud Architect i Senior DevOps Engineer. Kontynuuj budowę repozytorium IaC (Terraform / OpenTofu), realizując WYŁĄCZNIE **Milestone 4 (M4)**.

### Kontekst (Single Source of Truth)
Przeczytaj TYLKO poniższe pliki (plus istniejący moduł `compute-ecs-fargate` z M3 oraz `outputs.tf` warstw `00`–`02`):
- `docs/lld/module-contracts.md`
- `docs/hld/architecture.md`
- `docs/adr/ADR-003.md` (ECS Fargate ARM64 i izolacja per ścieżka — 13 usług w 5 klastrach)
- `docs/adr/ADR-006.md` (Bezstanowe JWT ES256 i DynamoDB Global Tables dla `/auth`)
- `docs/adr/ADR-007.md` (Ścisły ACID, Idempotencja i Transactional Outbox dla `/payments`)
- `docs/adr/ADR-011.md` (Wdrożenia Canary CodeDeploy i migracje Expand-and-Contract)
- `docs/capacity-planning/sizing-model/03-compute-ecs-domain-isolation.md`
- `docs/capacity-planning/sizing-model/05-critical-business-paths.md`
- `docs/capacity-planning/sizing-model/06-external-integrations-resilience.md`
- `docs/capacity-planning/sizing-model/08-security-gdpr-bi-liveops.md`

### Zakres Milestone 4 (M4): Pełna warstwa obliczeniowa i wdrożenia Canary
1. Rozbuduj konfigurację `compute-ecs-fargate` o komplet **13 odizolowanych usług w 5 klastrach** (4 klastry API podzielone na `/stats` [41,2k RPS], `/auth` [4,3k RPS], `/payments` [741 RPS, SLO 99,99%] + 1 klaster dla *Dienekes Plaza Web*) wraz z workerem *Transactional Outbox* i kolejkowaniem rekoncyliacji 3rd-party.
2. Skonfiguruj **AWS AppConfig** dla warstwy LiveOps (zdalne sterowanie balansem gry i *Load Sheddingiem* bez restartu kontenerów, Sekcja 7 i 8) oraz integracje z KMS (klucze ES256 / Crypto-Shredding).
3. Skonfiguruj reguły routingu ALB, dedykowane polityki autoskalowania (do 273 zadań Fargate w szczycie) oraz wdrożenia **Canary (10% -> 50% -> 100%) przez AWS CodeDeploy** z automatycznym cofaniem po przekroczeniu budżetu błędów SLI (ADR-011).
4. Zaktualizuj `docs/runbooks/load-testing-46k-rps.md` o scenariusze pełnego ruchu **46 313 Peak RPS** (wszystkie ścieżki jednocześnie) oraz kolejność `terraform apply` w `README.md`.

### Reguły wykonania
- Zachowaj pełną kompatybilność ze zweryfikowanym w M3 serwisem `/stats`.
- Uruchom lokalną walidację (`fmt`, `validate`, `tflint` / `checkov`).
- Podsumuj utworzone pliki i ZATRZYMAJ SIĘ przed `terraform apply`.