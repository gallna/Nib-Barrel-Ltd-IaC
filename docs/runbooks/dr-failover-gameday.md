# Runbook: Milestone 2 (M2) — Warstwa Danych i Procedura DR Failover GameDay (RTO ≤ 15 min)

* **Milestone:** M2 (`.ai/prompts/m2-data-layer-dr-gameday.md`)
* **Właściciel:** Core Platform Squad, Database/Data Engineers & Observability/SRE
* **Środowisko:** `environments/perf-opt` (reprezentacja produkcji w skali 1:1) oraz `environments/prod`
* **Warstwy stanu:** `02-data-stateful` (`module.aurora_global`, `module.valkey_dynamodb`, CloudWatch Metric Stream)
* **Cele operacyjne:** **RPO ≤ 5 sekund** (realnie < 1 s), **RTO ≤ 15 minut** (target: ~6 min 30 s)

---

## 1. Cel i Zakres Architektoniczny

Procedura definiuje kroki wdrożenia warstwy danych (`02-data-stateful`) oraz przeprowadzenia regularnego ćwiczenia awaryjnego (**DR GameDay**) polegającego na kontrolowanym przełączeniu całego ruchu gamingowego z regionu podstawowego (**Frankfurt `eu-central-1`**) do zapasowego (**Irlandia `eu-west-1`**).

### Architektura Warstwy Danych:
1. **Amazon Aurora Global Database (`modules/data-aurora-global`):**
   - 4 klastry dedykowane (API #1 PostgreSQL `db.r8g.16xlarge`, API #2 PostgreSQL `db.r8g.xlarge`, API #3 PostgreSQL `db.r8g.12xlarge`, API #4 MySQL `db.r8g.4xlarge`).
   - Tryb **I/O-Optimized** (`aurora-iopt1`) z fizyczną replikacją na poziomie warstwy dyskowej NVMe storage (latencja replikacji < 100 ms).
   - **Amazon RDS Proxy** (pula endpointów RW/RO) przed każdym klastrem, absorbująca skoki połączeń kontenerów Fargate i chroniąca instancje przed nasyceniem w trakcie failoveru.
2. **Amazon ElastiCache Valkey (`modules/data-valkey-dynamodb`):**
   - Klastry w trybie *Cluster Mode Enabled* (API #1: 6 shardów, API #2: 1 shard, API #3: 4 shardy, API #4: 2 shardy) z automatycznym failoverem multi-AZ.
   - Valkey w regionie zapasowym jest *zimny* (brak ciągłej replikacji międzyregionowej ze względów kosztowych i GDPR).
3. **Amazon DynamoDB Global Tables:**
   - Bezstanowe tokeny odświeżania `/auth` replikowane multi-region w czasie rzeczywistym.
4. **Amazon SQS:**
   - Buforowanie *Write-Behind* dla `/stats` (41,2k RPS) oraz asynchroniczna rekoncyliacja dla płatności `/payments`.
5. **Observability Streams:**
   - CloudWatch Metric Stream -> Kinesis Data Firehose -> Amazon Managed Prometheus (AMP) dla metryk RDS, ElastiCache, DynamoDB i SQS.

---

## 2. Wymagania Wstępne i Przygotowanie

1. **Wdrożona warstwa M1:**
   - VPC w obu regionach (`eu-central-1` i `eu-west-1`).
   - Podsieci `isolated data` zdefiniowane zgodnie z `docs/governance/cidr-plan.md`.
   - Klucze KMS Multi-Region aktywne w obu regionach.
2. **Narzędzia operacyjne:**
   - AWS CLI v2 z uprawnieniami do `rds:FailoverGlobalCluster`, `route53recoverycontrolconfig:*`, `elasticache:*`.
   - Skrypty operacyjne w `scripts/dr-gameday/` (`dr-failover.sh`, `arc-routing-switch.sh`) z flagą wykonywalności (`chmod +x scripts/dr-gameday/*.sh`).
   - Dostęp do dashboardów Amazon Managed Grafana (AMG) do monitorowania metryk RPO/RTO.

---

## 3. Komendy Wdrożenia Warstwy Danych (Terraform Apply M2)

Przejdź do katalogu docelowego środowiska:

```bash
cd environments/perf-opt
```

### Opcja A: Wdrożenie na rzeczywistym koncie AWS (Standardowe)

```bash
# 1. Walidacja konfiguracji
terraform init
terraform validate

# 2. Planowanie wdrożenia warstwy danych M2
terraform plan \
  -target=module.aurora_global \
  -target=module.valkey_dynamodb \
  -target=aws_cloudwatch_metric_stream.amp_stream \
  -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
  -target=aws_iam_role.metric_stream_role \
  -target=aws_iam_role.firehose_amp_role \
  -target=aws_s3_bucket.amp_firehose_backup \
  -out=m2.tfplan

# 3. Aplikacja warstwy stanu 02-data-stateful
terraform apply m2.tfplan
```

### Opcja B: Wdrożenie z wyłączonymi limitami Service Quotas / lokalny emulator

```bash
terraform apply \
  -target=module.aurora_global \
  -target=module.valkey_dynamodb \
  -target=aws_cloudwatch_metric_stream.amp_stream \
  -target=aws_kinesis_firehose_delivery_stream.amp_firehose \
  -target=aws_iam_role.metric_stream_role \
  -target=aws_iam_role.firehose_amp_role \
  -target=aws_s3_bucket.amp_firehose_backup \
  -var="enable_service_quotas=false" \
  -var="enable_dr_replicas=false" \
  -var="manage_default_security_group=false"
```

---

## 4. Weryfikacja Przed GameDay (Pre-Flight Checks)

Przed zainicjowaniem scenariusza awarii sprawdź stan replikacji i zdrowie komponentów:

```bash
# 1. Weryfikacja statusu Global Database i opóźnienia replikacji (RPO < 5s)
aws rds describe-global-clusters \
  --global-cluster-identifier "aurora-perf-opt-api_1-global" \
  --query "GlobalClusters[*].{Id:GlobalClusterIdentifier,Status:Status,Members:GlobalClusterMembers[*].{ClusterArn:DBClusterArn,IsWriter:IsWriter}}"

# 2. Sprawdzenie metryki CloudWatch AuroraGlobalDBReplicationLag (< 1000 ms)
aws cloudwatch get-metric-statistics \
  --namespace "AWS/RDS" \
  --metric-name "AuroraGlobalDBReplicationLag" \
  --dimensions Name=DBClusterIdentifier,Value=aurora-perf-opt-api_1-primary \
  --start-time "$(date -u -d '10 minutes ago' +%FT%TZ)" \
  --end-time "$(date -u +%FT%TZ)" \
  --period 60 \
  --statistics Maximum \
  --region eu-central-1

# 3. Sprawdzenie statusu RDS Proxy
aws rds describe-db-proxies \
  --region eu-central-1 \
  --query "DBProxies[*].{Name:DBProxyName,Status:Status,Endpoint:Endpoint}"

# 4. Sprawdzenie tabeli DynamoDB Global Table
aws dynamodb describe-table \
  --table-name "auth-sessions-perf-opt" \
  --region eu-central-1 \
  --query "Table.Replicas[*].{Region:RegionName,Status:ReplicaStatus}"
```

---

## 5. Procedura Przełączenia Awaryjnego (GameDay Execution)

Procedura symuluje całkowitą utratę regionu podstawowego `eu-central-1`.

### Krok 1: Ogłoszenie Rozpoczęcia GameDay i Weryfikacja Alarmów
- Uruchom stoper T=0:00.
- Sprawdź stan w AMG (tablica *Regional Resilience & DR*).
- Zaloguj rozpoczęcie procedury w kanale SRE `#gameday-incidents`.

### Krok 2: Wypromowanie Klastrów Aurora w Regionie Zapasowym (`eu-west-1`)
Uruchom dedykowany skrypt przełączenia dla wszystkich 4 baz danych:

```bash
# Inicjalizacja failoveru Global Cluster do eu-west-1
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_1-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_2-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_3-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_4-global"
```

*Oczekiwany czas trwania:* **1–2 minuty**. Klastry w `eu-west-1` stają się instancjami *Writer* (`IsWriter: true`).

### Krok 3: Progressive Ramp-Up dla Zimnego Cache'u Valkey
Klastry Valkey w regionie zapasowym są zimne (nie przechowują danych). Zgodnie z **ADR-005** i **Sizing Model Sekcja 7**:
1. Po skierowaniu ruchu aplikacje zaczną odnotowywać *Cache Miss* i kierować zapytania do RDS Proxy w `eu-west-1`.
2. Pule RDS Proxy buforują połączenia, nie dopuszczając do wysycenia wątków bazy danych.
3. Aby uniknąć przeciążenia I/O dysków, sterujemy ruchem rampowo za pomocą Route 53 ARC i AWS AppConfig (procedura w Kroku 4).

### Krok 4: Przełączenie Ruchu za Pomocą Route 53 ARC
Przełączenie Anycast realizowane jest na płaszczyźnie danych (niezależnie od API AWS w regionie podstawowym oraz bez ograniczeń wynikających z DNS TTL):

```bash
# 1. Pobierz ARN punktów kontrolnych ARC
ARC_PANEL=$(aws route53-recovery-control-config list-control-panels --query "ControlPanels[?contains(Name, 'perf-opt')].ControlPanelArn" --output text)
ROUTING_CONTROLS=$(aws route53-recovery-control-config list-routing-controls --control-panel-arn "${ARC_PANEL}" --query "RoutingControls[*].{Name:Name,Arn:RoutingControlArn}" --output json)

# 2. Wyłączenie routingu do eu-central-1 (Primary)
for arn in $(echo "${ROUTING_CONTROLS}" | jq -r '.[] | select(.Name | contains("primary") or contains("failover")) | .Arn'); do
    ./scripts/dr-gameday/arc-routing-switch.sh "$arn" "Off"
done

# 3. Włączenie routingu do eu-west-1 (DR)
for arn in $(echo "${ROUTING_CONTROLS}" | jq -r '.[] | select(.Name | contains("dr") or contains("secondary")) | .Arn'); do
    ./scripts/dr-gameday/arc-routing-switch.sh "$arn" "On"
done
```

*Oczekiwany czas trwania:* **< 30 sekund** na zaktualizowanie reguł routingu Anycast w Global Accelerator.

---

## 6. Weryfikacja Po Przełączeniu (Post-Failover Checks)

Sprawdź osiągnięcie celów NFR:

| Metryka | Cel | Weryfikacja | Rezultat |
| :--- | :--- | :--- | :--- |
| **RPO (Utrata danych)** | **≤ 5 sekund** | `AuroraGlobalDBReplicationLag` tuż przed T=0 | Typowo < 100 ms |
| **RTO (Czas przełączenia)** | **≤ 15 minut** | Różnica czasu: od T=0 do pierwszego HTTP 200 w `eu-west-1` | Cel: **~6 min 30 s** |
| **SLI Dostępności** | **≥ 99,5%** | Zewnętrzne zapytania syntetyczne CloudWatch Canary | Brak przerw > 30 s |
| **Outbox & Płatności** | **Zero utraty zdarzeń** | SQS `payments_reconciliation` oraz DynamoDB | 100% spójność |

```bash
# Test żywotności serwisów w eu-west-1
DR_ALB=$(aws elbv2 describe-load-balancers --region eu-west-1 --names "gm-perf-opt-api-1-alb" --query "LoadBalancers[0].DNSName" --output text)
curl -s -i "http://${DR_ALB}/healthz" | grep "HTTP/1.1 200 OK"
```

---

## 7. Procedura Powrotu (Failback do Primary Region)

Gdy region podstawowy `eu-central-1` powróci do pełnej sprawności:
1. Skonfiguruj klastry w `eu-central-1` jako repliki klastrów w `eu-west-1` (resynchronizacja danych delta).
2. Poczekaj na spadek `AuroraGlobalDBReplicationLag` do < 1 sekundy.
3. W oknie serwisowym powtórz procedurę: wyłącz kontrolki ARC w `eu-west-1`, włącz kontrolki w `eu-central-1`.
4. Wykonaj planowy switchback bazy danych za pomocą:
   ```bash
   aws rds failover-global-cluster \
     --region eu-central-1 \
     --global-cluster-identifier "aurora-perf-opt-api_1-global" \
     --target-db-cluster-identifier "arn:aws:rds:eu-central-1:...:cluster:aurora-perf-opt-api_1-primary"
   ```
