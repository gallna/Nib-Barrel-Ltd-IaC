Działaj jako Principal Cloud Architect i Senior DevOps Engineer. Zakończ budowę repozytorium IaC (Terraform / OpenTofu), realizując **Milestone 5 (M5)**.

### Kontekst (Single Source of Truth)
Przeczytaj poniższe pliki oraz pliki `variables.tf` / `outputs.tf` wszystkich modułów w `modules/`:
- `docs/requirements/nfr-baseline.md`
- `docs/lld/module-contracts.md`
- `docs/governance/tagging-policy.md`
- `docs/adr/ADR-001.md` (Multi-Region Warm Standby)
- `docs/adr/ADR-008.md` (Izolacja Kont AWS i Perf/Opt 1:1)
- `docs/adr/ADR-010.md` (Observability ADOT, AMP, AMG)
- `docs/adr/ADR-011.md` (Wdrożenia Canary)
- `docs/capacity-planning/sizing-model/01-architectural-assumptions.md`
- `docs/capacity-planning/sizing-model/07-resilience-ha-dr.md`
- `docs/capacity-planning/sizing-model/09-observability-sre-incidents.md`
- `docs/capacity-planning/sizing-model/10-environments-test-data.md`
- `docs/capacity-planning/sizing-model/12-tradeoffs-risks-evolution.md`

### Zakres Milestone 5 (M5): Pełne Observability, Chaos Engineering (FIS) i Środowiska (`environments/`)
1. Uzupełnij moduł `observability-security` o:
   - **AWS X-Ray** z regułami *Tail-Based Sampling* (100% błędów i powolnych zapytań, 0,5% ruchu normalnego — Sekcja 9).
   - Alertowanie oparte wyłącznie o **SLO Burn Rate** (dla ogólnego SLI ≥ 99,5% oraz krytycznego `/payments` SLO 99,99%) i testy syntetyczne.
   - Scenariusze eksperymentów **AWS Fault Injection Service (FIS)** weryfikujące odporność przy pełnym ruchu **46 313 Peak RPS** (awaria AZ, utrata cache'u Valkey + *Progressive Ramp-Up*, degradacja 3rd-party, failover regionu).
2. Skonfiguruj wszystkie docelowe środowiska w `environments/`: `shared-services`, `dev` (ephemeral pod PR), `staging` (skala 15%, 100% zgodności architektonicznej), `perf-opt` (skala 1:1) oraz `prod`, spinając **4 odizolowane warstwy stanu** per środowisko i stosując dokładne mnożniki skali z Sekcji 10.
3. Utwórz w **`docs/runbooks/chaos-fis-and-go-live-checklist.md`** kompletną listę scenariuszy FIS oraz bramkę akceptacyjną (*Production Readiness Review*) przed otwarciem ruchu produkcyjnego, a także sfinalizuj pełną instrukcję `terraform apply` w `README.md`.

### Reguły wykonania
- Nie zgaduj mnożników ani parametrów środowisk — użyj wyłącznie wartości z dokumentacji.
- Uruchom pełną walidację całego repozytorium (`make fmt`, `make validate`, skanowanie bezpieczeństwa).
- Podsumuj kompletny stan repozytorium oraz wskaż ewentualne miejsca wymagające ręcznego uzupełnienia sekretów/ID zewnętrznych.