Działaj jako Principal Cloud Architect i Lead Security & Compliance Engineer. Rozbuduj produkcyjne repozytorium IaC (Terraform / OpenTofu) dla naszej infrastruktury gamingowej na AWS, realizując WYŁĄCZNIE **Milestone 6 (M6)**.

### Kontekst (Single Source of Truth)
Przeczytaj TYLKO poniższe pliki z repozytorium:
- `README.md`
- `docs/requirements/nfr-baseline.md` (Sekcja 5: ISO/IEC 27001:2022)
- `docs/adr/ADR-008.md` (Izolacja Kont AWS Organizations)
- `docs/adr/ADR-009.md` (Crypto-Shredding / RODO)
- `docs/adr/ADR-012.md` (Zautomatyzowany Nadzór ISO 27001, Centralny WORM Log Archive i AWS Security Hub)
- `docs/governance/iso27001-compliance-framework.md`
- `docs/governance/tagging-policy.md`
- `docs/runbooks/iso27001-audit-evidence-extraction.md`
- `modules/foundation/` (`main.tf`, `variables.tf`, `outputs.tf`)
- `modules/observability-security/` (`main.tf`, `variables.tf`, `outputs.tf`)

### Zakres Milestone 6 (M6): Zautomatyzowany Nadzór Zgodności ISO 27001, WORM Log Archive i Security Hub
1. **Rozszerzenie Struktury Kont (`modules/foundation`):**
   - Dodaj do AWS Organizations dedykowaną jednostkę organizacyjną `Security-OU` oraz dwa konta: `log-archive` (skarbiec dowodów audytowych) oraz `security-tooling` (centralne operacje SOC/SRE).
   - Wprowadź twarde guardrails w **Service Control Policies (SCP)**:
     - Bezwzględny zakaz wyłączania logowania audytowego (`cloudtrail:StopLogging`, `cloudtrail:DeleteTrail`, `config:StopConfigurationRecorder`, itp.).
     - Wymuszenie `S3 Block Public Access` na poziomie konta i zakaz tworzenia publicznych bucketów.
     - Zakaz opuszczania organizacji AWS (`organizations:LeaveOrganization`).
2. **Centralny WORM Log Archive (`modules/foundation` lub dedykowany moduł/konfiguracja):**
   - Utwórz centralne wiadro S3 dla logów audytowych w koncie `log-archive` z włączoną ochroną **S3 Object Lock w trybie Compliance** (retencja 365 dni) oraz dedykowaną polityką KMS CMK.
   - Skonfiguruj organizacyjny **AWS CloudTrail** obejmujący wszystkie konta i regiony (`eu-central-1`, `eu-west-1`), zrzucający skompresowane i zaszyfrowane logi do bucketu WORM.
3. **Ciągłe Zbieranie Dowodów (Continuous Compliance) w `modules/observability-security`:**
   - Skonfiguruj **AWS Config** (konfiguracja recordera dla wszystkich zasobów w regionie) oraz wdrożenie pakietu zgodności **AWS Config Conformance Pack dla ISO/IEC 27001:2022**.
   - Włącz **AWS Security Hub** z aktywnymi standardami:
     - `standards/iso-iec-27001-2022`
     - `standards/cis-aws-foundations-benchmark/v/1.4.0`
   - Dodaj zmienną warunkową `enable_compliance_framework = true` (aby umożliwić wyłączenie na emulatorze AWS w środowiskach deweloperskich).
4. **Weryfikacja i Narzędzia Operacyjne:**
   - Zweryfikuj zgodność z runbookiem [`docs/runbooks/iso27001-audit-evidence-extraction.md`](../../docs/runbooks/iso27001-audit-evidence-extraction.md).
   - Uruchom lokalną walidację (`make fmt`, `make validate`, `tflint`, `checkov`).
5. zaktualizuj Komendy Wykonawcze terraform w sekcji "Milestone 6" [docs/runbooks/milestones-deployment-guide.md](../../docs/runbooks/milestones-deployment-guide.md) jeśli potrzeba.


### Reguły wykonania
- Nie psuj Developer Experience: inżynierowie w `dev` i `perf-opt` muszą zachować pełną swobodę działania; guardrails chronią wyłącznie fundamenty audytowe.
- Podsumuj utworzone/zmodyfikowane pliki, wskaż kolejność `terraform apply` i ZATRZYMAJ SIĘ.
