Działaj jako Principal Cloud Architect i Senior DevOps Engineer. Wygeneruj produkcyjny kod IaC (Terraform / OpenTofu) dla naszej infrastruktury gamingowej na AWS, realizując WYŁĄCZNIE **Milestone 1 (M1)**.

### Kontekst (Single Source of Truth)
Przeczytaj TYLKO poniższe pliki z repozytorium:
- `README.md`
- `docs/lld/module-contracts.md`
- `docs/governance/cidr-plan.md`
- `docs/governance/tagging-policy.md`
- `docs/hld/architecture.md`
- `docs/adr/ADR-001.md` (Multi-Region Warm Standby)
- `docs/adr/ADR-002.md` (Global Accelerator i Route 53 ARC)
- `docs/adr/ADR-008.md` (Izolacja Kont AWS Organizations i Perf/Opt)
- `docs/adr/ADR-009.md` (Crypto-Shredding / KMS dla GDPR)
- `docs/adr/ADR-010.md` (OpenTelemetry ADOT, AMP i AMG)
- `docs/capacity-planning/sizing-model/01-architectural-assumptions.md`
- `docs/capacity-planning/sizing-model/02-regional-topology-network.md`
- `docs/capacity-planning/sizing-model/08-security-gdpr-bi-liveops.md`
- `docs/capacity-planning/sizing-model/09-observability-sre-incidents.md`
- `docs/capacity-planning/sizing-model/11-cicd-iac-team-org.md`

### Zakres Milestone 1 (M1): Fundamenty, Sieć/Edge, Limity AWS i Szkielet Observability
1. Utwórz strukturę katalogów (`modules/`, `environments/`, `scripts/`) oraz `Makefile` (`fmt`, `validate`, `tflint`, `checkov`) zgodną z **4 odizolowanymi warstwami stanu (State Files)** z `module-contracts.md` i Sekcji 11.
2. Zaimplementuj `00-foundation`: struktura kont AWS Organizations (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`), SCP ograniczające regiony do UE, IAM/OIDC dla CI/CD, klucze Multi-Region AWS KMS (w tym pod Crypto-Shredding z ADR-009) oraz zasoby **AWS Service Quotas** z Sekcji 2 pod sufit **46 313 Peak RPS** (273 kontenery Fargate, ENI, itp.) dla `eu-central-1` i `eu-west-1` (dodaj zmienną `enable_service_quotas = true`, aby umożliwić łatwe wyłączenie na `aws-emulator`).
3. Zaimplementuj `01-network-edge`: moduł `network-vpc` (3 AZ w `eu-central-1` i `eu-west-1` wg `cidr-plan.md`) oraz moduł `edge-routing` (**AWS Global Accelerator** dla 4 klastrów API z failoverem <30 s, **Route 53 ARC**, oraz **Amazon CloudFront + WAF** dla *Dienekes Plaza Web*).
4. Zaimplementuj **szkielet** `observability-security`: przestrzenie robocze Amazon Managed Prometheus (AMP), Amazon Managed Grafana (AMG) oraz podstawowe kanały alertowania, aby każda kolejna warstwa była opomiarowana od pierwszego `terraform apply`.
5. Podepnij te warstwy w środowisku `perf-opt` (skala 1:1) i zaktualizuj sekcję wdrożeniową w `README.md` o kolejność `terraform apply` dla warstw M1.

### Reguły wykonania
- Nie zgaduj parametrów, adresacji IP ani limitów — użyj wyłącznie danych z dokumentacji.
- Uruchom lokalną walidację (`fmt`, `validate`, `tflint` / `checkov`).
- Podsumuj utworzone pliki, wskaż kolejność `terraform apply` (w tym flagę dla `aws-emulator`) i ZATRZYMAJ SIĘ.