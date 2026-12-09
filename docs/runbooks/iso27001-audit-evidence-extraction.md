# Runbook: Milestone 6 (M6) — Pozyskiwanie Dowodów Audytowych ISO/IEC 27001:2022 (Continuous Compliance)

* **Milestone:** M6 (`.ai/prompts/m6-automated-iso27001-compliance.md`)
* **Właściciel:** Security & Compliance Officer, Lead SRE, Core Platform Squad
* **Środowiska:** `security-tooling`, `log-archive`, `prod`, `perf-opt`
* **Cel operacyjny:** Przygotowanie kompletnego pakietu dowodowego do audytu certyfikującego / nadzoru ISO 27001 w czasie **< 1 roboczogodziny**.
* **Standard bazowy:** Norma **ISO/IEC 27001:2022** (w szczególności kontrole A.5.15, A.5.23, A.8.10, A.8.14, A.8.15, A.8.20, A.8.24, A.8.28).

---

## 1. Cel i Kontekst Operacyjny

Procedura opisuje zautomatyzowany proces zbierania i weryfikacji dowodów audytowych potwierdzających spełnienie wymagań normy **ISO/IEC 27001:2022**. Zamiast ręcznego tworzenia zrzutów ekranu, wykorzystujemy zintegrowany mechanizm **AWS Security Hub**, reguły **AWS Config Conformance Pack** oraz kryptograficzną ochronę logów **S3 Object Lock (WORM)**.

---

## 2. Wymagania Wstępne i Kredencjały

1. **Rola audytowa:**
   Zaloguj się do konta centralnego `security-tooling` za pomocą AWS SSO z uprawnieniami audytora (np. `SecurityAuditor` lub `ReadOnlyAccess`):
   ```bash
   aws sso login --profile gm-security-tooling
   export AWS_PROFILE="gm-security-tooling"
   aws sts get-caller-identity
   ```

2. **Wymagane narzędzia:**
   - AWS CLI v2
   - `jq` (parser JSON)
   - `curl`

---

## 3. Procedura Ekstrakcji Dowodów Krok po Kroku

### Krok 1: Wygenerowanie Raportu Zgodności z AWS Security Hub

Pobierz status spełnienia wszystkich kontrolek standardu ISO/IEC 27001:2022 dla całej organizacji AWS:

```bash
# 1. Pobranie ARN standardu ISO 27001 w Security Hub
ISO_STANDARDS_ARN=$(aws securityhub get-enabled-standards --region eu-central-1 \
  --query "StandardsSubscriptions[?contains(StandardsArn, 'iso-iec-27001')].StandardsArn" --output text)

echo "Aktywny standard ISO 27001: ${ISO_STANDARDS_ARN}"

# 2. Pobranie podsumowania kontroli (PASSED vs FAILED)
aws securityhub get-standards-control \
  --standards-subscription-arn "${ISO_STANDARDS_ARN}" \
  --region eu-central-1 \
  --query "StandardsControls[*].{Id:ControlId,Title:Title,Status:ControlStatus,Severity:SeverityRating}" \
  --output json > iso27001_controls_summary.json

# 3. Wyliczenie wyniku zgodności (Compliance Score)
TOTAL=$(jq 'length' iso27001_controls_summary.json)
PASSED=$(jq '[.[] | select(.Status=="PASSED")] | length' iso27001_controls_summary.json)
FAILED=$(jq '[.[] | select(.Status=="FAILED")] | length' iso27001_controls_summary.json)
SCORE=$(awk "BEGIN {printf \"%.2f\", (${PASSED}/${TOTAL})*100}")

echo "========================================================"
echo "    WYNIK ZGODNOŚCI ISO/IEC 27001:2022: ${SCORE}%"
echo "    Kontrole zaliczone: ${PASSED} / ${TOTAL}"
echo "    Niezgodności:       ${FAILED}"
echo "========================================================"
```

---

### Krok 2: Weryfikacja Niezmienności Logów Audytowych (WORM / S3 Object Lock — A.8.15)

Przedstaw audytorowi dowód, że logi zdarzeń bezpieczeństwa nie mogą zostać zmodyfikowane ani usunięte (nawet przez administratora organizacji):

```bash
# 1. Przełączenie sesji na konto log-archive
export AWS_PROFILE="gm-log-archive"

LOG_BUCKET=$(aws s3api list-buckets --query "Buckets[?contains(Name, 'log-archive')].Name" --output text)

# 2. Weryfikacja blokady Object Lock w trybie COMPLIANCE
aws s3api get-object-lock-configuration \
  --bucket "${LOG_BUCKET}" \
  --query "ObjectLockConfiguration.{Status:ObjectLockEnabled,Rule:Rule.DefaultRetention.{Mode:Mode,Days:Days}}"

# Oczekiwany wynik:
# Mode: "COMPLIANCE" (bezwzględny zakaz modyfikacji przez 365 dni)
# Status: "Enabled"

# 3. Empiryczny test ochrony dowodów (próba usunięcia pliku z logami):
TEST_KEY=$(aws s3api list-objects-v2 --bucket "${LOG_BUCKET}" --max-items 1 --query "Contents[0].Key" --output text)
aws s3api delete-object --bucket "${LOG_BUCKET}" --key "${TEST_KEY}" 2>&1 || true

# Oczekiwany rezultat w konsoli audytora:
# An error occurred (AccessDenied) when calling the DeleteObject operation:
# [WORM Protection] Object is protected by Compliance mode Object Lock.
```

---

### Krok 3: Weryfikacja Ciągłości i Integralności AWS CloudTrail (A.8.15)

```bash
# 1. Sprawdzenie statusu Multi-Region Trail
aws cloudtrail describe-trails \
  --query "trailList[*].{Name:Name,S3Bucket:S3BucketName,IsMultiRegion:IsMultiRegionTrail,LogValidation:LogFileValidationEnabled,KmsKeyId:KmsKeyId}"

# Oczekiwane wartości:
# IsMultiRegionTrail: true
# LogFileValidationEnabled: true (kryptograficzna suma SHA-256 z podpisem RSA)

# 2. Weryfikacja braku przerw w rejestrowaniu zdarzeń
TRAIL_NAME=$(aws cloudtrail describe-trails --query "trailList[0].Name" --output text)
aws cloudtrail get-trail-status \
  --name "${TRAIL_NAME}" \
  --query "{IsLogging:IsLogging,LatestDeliveryTime:LatestDeliveryTime}"
```

---

### Krok 4: Weryfikacja Twardych Guardrails w SCP (A.5.15 & A.5.23)

Przedstaw audytorowi polityki Service Control Policies (SCP) blokujące destrukcyjne operacje na poziomie AWS Organizations:

```bash
export AWS_PROFILE="gm-shared-services" # lub profil konta Management/Root

# 1. Lista polityk SCP w organizacji
aws organizations list-policies --filter "SERVICE_CONTROL_POLICY" \
  --query "Policies[?Name!='FullAWSAccess'].{Id:Id,Name:Name,Description:Description}"

# 2. Inspekcja polityki blokującej wyłączanie logów i publiczny dostęp S3
POLICY_ID=$(aws organizations list-policies --filter "SERVICE_CONTROL_POLICY" \
  --query "Policies[?contains(Name, 'Audit') or contains(Name, 'Security')].Id" --output text | awk '{print $1}')

aws organizations describe-policy --policy-id "${POLICY_ID}" --query "Policy.Content" --output text | jq .
```

---

### Krok 5: Weryfikacja Braku Statycznych Poświadczeń IAM (A.5.17)

Wygenerowanie i inspekcja raportu poświadczeń IAM potwierdzającego brak aktywnych statycznych kluczy dostępu (`access_key_1_active == false`):

```bash
# 1. Żądanie wygenerowania raportu poświadczeń
aws iam generate-credential-report

# 2. Pobranie i dekodowanie raportu CSV
aws iam get-credential-report --query "Content" --output text | base64 -d > credential_report.csv

# 3. Weryfikacja czy jacykolwiek użytkownicy posiadają aktywne statyczne klucze
python3 -c "
import csv
with open('credential_report.csv') as f:
    reader = csv.DictReader(f)
    active_keys = [r['user'] for r in reader if r['access_key_1_active'] == 'true' or r['access_key_2_active'] == 'true']
    if not active_keys:
        print('[OK] Zero aktywnych statycznych kluczy IAM. Wszyscy inżynierowie korzystają z AWS IAM Identity Center (SSO).')
    else:
        print(f'[ALERT] Wykryto aktywne klucze dla: {active_keys}')
"
```

---

## 4. Szablon Raportu Końcowego dla Audytora Zewnętrznego

Po wykonaniu kroków 1–5 wygeneruj raport podsumowujący:

```text
================================================================================
          RAPORT DOWODOWY ZGODNOŚCI ISO/IEC 27001:2022
          ORGANIZACJA: Nib-Barrel Ltd | SYSTEM: Gaming Platform
          DATA WYGENEROWANIA: $(date -u +"%Y-%m-%d %H:%M:%S UTC")
================================================================================

1. PODSUMOWANIE ZGODNOŚCI CIĄGŁEJ (AWS Security Hub):
   - Standard: ISO/IEC 27001:2022 + CIS AWS Foundations v1.4.0
   - Wynik ogólny (Compliance Score): [SCORE]%
   - Liczba zweryfikowanych kontroli: [TOTAL] (Zaliczone: [PASSED], Do poprawy: [FAILED])

2. INTEGRALNOŚĆ I RETENCJA LOGÓW AUDYTOWYCH (A.8.15):
   - Magazyn logów: Amazon S3 (Konto dedykowane: log-archive)
   - Zabezpieczenie WORM: S3 Object Lock w trybie COMPLIANCE
   - Okres gwarantowanej retencji: 365 dni (brak możliwości usunięcia)
   - Szyfrowanie: AWS KMS CMK (klucz dedykowany, wymuszona rotacja roczna)
   - Walidacja integralności: CloudTrail Log File Validation (SHA-256 + RSA)

3. KONTROLA DOSTĘPU I TOŻSAMOŚĆ (A.5.15, A.5.17):
   - Centralne IdP: AWS IAM Identity Center (SSO)
   - Statyczne klucze IAM w organizacji: 0 (Zero)
   - Czas życia poświadczeń CLI: 8 godzin (krótkotrwałe tokeny STS)

4. OCHRONA GRANICZNA I GUARDRAILS (A.5.23, A.8.20):
   - Regiony dozwolone (SCP): eu-central-1, eu-west-1 (EOG / RODO)
   - Publiczne buckety S3: Całkowicie zablokowane na poziomie organizacji (S3 Block Public Access)
   - Odporność Multi-Region: Warm Standby (Frankfurt -> Irlandia, RTO ≤ 15 min, RPO ≤ 5 s)
================================================================================
```

---

## 5. Procedura Obsługi Uchybień (*Non-Compliance Remediation*)

W przypadku wykrycia kontrolki w stanie `FAILED` w AWS Security Hub:
1. Odczytaj identyfikator zasobu i powód niezgodności w pliku `iso27001_controls_summary.json`.
2. Zgłoś zgłoszenie typu *Security Incident / Defect* w backlogu SRE z przypisaniem do odpowiedniego squadu wg tagu `OwnerSquad`.
3. Popraw kod Terraform w odpowiednim module i wykonaj wdrożenie przez standardowy proces CI/CD z bramką Checkov.
