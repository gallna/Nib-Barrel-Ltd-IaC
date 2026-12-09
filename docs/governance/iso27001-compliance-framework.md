# Cloud Governance: Ramy Ciągłej Zgodności ISO/IEC 27001:2022 (Compliance Framework)

* **Status:** Obowiązujący
* **Właściciel:** Core Platform Squad, Security & Compliance Officer, Lead SRE
* **Powiązane decyzje:** ADR-008 (Izolacja Kont), ADR-009 (Crypto-Shredding), ADR-012 (Zautomatyzowany Nadzór ISO 27001)

---

## 1. Cel i Filozofia *Continuous Compliance*

Celem niniejszego standardu jest zapewnienie pełnej zgodności ekosystemu gamingowego z normą **ISO/IEC 27001:2022** przy jednoczesnym zachowaniu zwinności inżynieryjnej (*Developer Experience* — DX):

1. **Code-First Compliance:** Zgodność jest implementowana bezpośrednio w kodzie Terraform i politykach chmurowych, a nie na statycznych kartkach papieru.
2. **Automated Evidence Collection:** Wszystkie dowody audytowe są zbierane automatycznie przez **AWS Config** i **AWS Security Hub**, eliminując ręczne przygotowywanie zrzutów ekranu.
3. **Niezmienność i Integralność Dowodów (WORM):** Logi audytowe są chronione kryptograficznie przed modyfikacją lub usunięciem przez dedykowane konto `log-archive` i mechanizm **S3 Object Lock**.
4. **Guardrails w SCP zamiast restrykcji narzędziowych:** Ochrona krytycznych fundamentów bezpieczeństwa (logi, regiony, szyfrowanie) na poziomie organizacji AWS, pozostawiając inżynierom pełną swobodę w tworzeniu i testowaniu usług w kontach `dev` i `perf-opt`.

---

## 2. Topologia Kont Bezpieczeństwa w AWS Organizations

Zgodnie z ADR-008 i ADR-012 organizacja AWS obejmuje dedykowane konta z separacją obowiązków (*Separation of Duties*):

```text
                               AWS Organizations (Root)
                                          │
       ┌──────────────────┬───────────────┴───────────────┬──────────────────┐
       │                  │                               │                  │
 ┌─────▼─────┐     ┌──────▼──────┐                 ┌──────▼──────┐    ┌──────▼──────┐
 │ Core OU   │     │ Security OU │                 │ Workloads OU│    │ Non-Prod OU │
 └─────┬─────┘     └──────┬──────┘                 └──────┬──────┘    └──────┬──────┘
       │                  │                               │                  │
 ┌─────▼──────────┐ ┌─────▼──────────┐ ┌─────────────┐ ┌──▼───────┐   ┌──────▼──────┐
 │shared-services │ │log-archive     │ │security-    │ │prod      │   │dev          │
 │(ECR, CI/CD)    │ │(WORM S3, Trail)│ │tooling (Sec │ │(Frankfurt│   │staging      │
 └────────────────┘ └────────────────┘ │Hub, Config) │ │+ Ireland)│   │perf-opt     │
                                       └─────────────┘ └──────────┘   └─────────────┘
```

### Role Kont Bezpieczeństwa:
1. **Konto `log-archive`:**
   - Dedykowany skarbiec na logi audytowe (AWS CloudTrail, VPC Flow Logs, logi dostępu S3/ALB).
   - Brak dostępu interaktywnego dla inżynierów (dostęp wyłącznie przez ściśle audytowane role Break-Glass z wieloosobową autoryzacją MFA).
   - Wiadro S3 z blokadą **S3 Object Lock w trybie Compliance** (retencja 365 dni) oraz **MFA Delete**.
2. **Konto `security-tooling`:**
   - Konto centralne dla zespołu Security Operations / SRE.
   - Skonfigurowany agregator **AWS Security Hub** zbierający ustalenia (*findings*) ze wszystkich pozostałych kont.
   - Wdrożony pakiet reguł **AWS Config Conformance Pack: ISO/IEC 27001:2022**.

---

## 3. Twarde Guardrails w Service Control Policies (SCP)

Polityki SCP egzekwowane są na poziomie Root lub OU i są nadrzędne wobec jakichkolwiek uprawnień IAM wewnątrz kont:

1. **Zakaz wyłączania logowania (CloudTrail & Config):**
   - Blokada akcji: `cloudtrail:StopLogging`, `cloudtrail:DeleteTrail`, `config:DeleteConfigRule`, `config:StopConfigurationRecorder`.
2. **Wymuszenie S3 Block Public Access:**
   - Blokada tworzenia publicznych bucketów S3 oraz wyłączania flag publicznego dostępu na poziomie konta (`s3:PutAccountPublicAccessBlock`).
3. **Ograniczenie Regionów (GDPR / Suwerenność):**
   - Blokada tworzenia zasobów poza regionami EOG (`eu-central-1`, `eu-west-1`), z wyłączeniem usług globalnych (IAM, Route 53, CloudFront, Global Accelerator).
4. **Zakaz opuszczania organizacji:**
   - Blokada `organizations:LeaveOrganization` na wszystkich kontach członkowskich.

---

## 4. Dostęp Inżynierski i Tożsamość (Developer Experience)

W celu eliminacji podatności związanych z wyciekiem długoterminowych kluczy dostępu (`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY`):
* Wszystkie interakcje z konsolą AWS i CLI odbywają się za pośrednictwem **AWS IAM Identity Center**.
* Inżynierowie logują się za pomocą:
  ```bash
  aws sso login --profile gm-perf-opt
  ```
* Poświadczenia CLI to krótkotrwałe tokeny STS o ważności od 1 do 8 godzin.
* Na maszynach deweloperskich i serwerach CI/CD obowiązuje bezwzględny zakaz przechowywania statycznych kluczy IAM w plikach `~/.aws/credentials`.

---

## 5. Macierz Mapowania Kontroli ISO/IEC 27001:2022 (Statement of Applicability — SoA)

Poniższa tabela stanowi deklarację sposobu realizacji wymagań załącznika A normy ISO/IEC 27001:2022 w kodzie infrastruktury Nib-Barrel Ltd:

| Kontrola ISO 27001:2022 | Nazwa kontroli | Implementacja w kodzie IaC / AWS | Pliki źródłowe w repozytorium |
| :--- | :--- | :--- | :--- |
| **A.5.15** | Kontrola dostępu | AWS IAM Identity Center (SSO), role Least Privilege, brak kluczy statycznych | `modules/foundation/main.tf` |
| **A.5.17** | Informacje uwierzytelniające | Asymetryczny klucz KMS ES256 do podpisywania JWT, brak haseł w kodzie (Secrets Manager) | `modules/foundation/main.tf`, `modules/data-aurora-global/main.tf` |
| **A.5.23** | Bezpieczeństwo usług chmurowych | SCP wymuszające regiony UE i szyfrowanie, AWS Config Conformance Pack | `modules/foundation/main.tf`, `docs/adr/ADR-012.md` |
| **A.8.10** | Usuwanie informacji | Wzorzec Crypto-Shredding (KMS Multi-Region niszczący klucz per gracz), S3 Lifecycle | `modules/foundation/main.tf`, `docs/adr/ADR-009.md` |
| **A.8.12** | Zapobieganie wyciekowi danych | AWS WAFv2 (OWASP, Rate Limiting), izolowane podsieci danych, VPC Endpoints | `modules/edge-routing/main.tf`, `modules/network-vpc/main.tf` |
| **A.8.14** | Nadmiarowość zasobów | Multi-Region Warm Standby (Frankfurt -> Irlandia), Aurora Global DB, Route 53 ARC | `modules/data-aurora-global/main.tf`, `docs/adr/ADR-001.md`, `ADR-002.md` |
| **A.8.15** | Rejestrowanie zdarzeń | Centralny CloudTrail i VPC Flow Logs w koncie `log-archive` z S3 Object Lock (WORM) | `modules/foundation/main.tf`, `docs/adr/ADR-012.md` |
| **A.8.20** | Bezpieczeństwo sieci | Dwa VPC /16, podział na 9 podsieci (3 AZ), brak publicznych IP w warstwie App i Data | `modules/network-vpc/main.tf`, `docs/governance/cidr-plan.md` |
| **A.8.24** | Stosowanie kryptografii | Szyfrowanie KMS CMK w spoczynku (Aurora, Valkey, SQS, S3) i TLS 1.3 w tranzycie | `modules/data-aurora-global/main.tf`, `modules/edge-routing/main.tf` |
| **A.8.28** | Bezpieczne kodowanie i wdrożenia | Statyczna analiza kodu Checkov/TFLint w CI/CD, CodeDeploy Canary z auto-rollbackiem | `Makefile`, `modules/compute-ecs-fargate/codedeploy.tf`, `ADR-011.md` |
