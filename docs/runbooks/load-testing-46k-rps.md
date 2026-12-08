# Runbook Operacyjny: Test Obciążeniowy `/stats` przy 41,2k – 46,3k RPS

* **Wersja:** 1.0 (Milestone 3 — Thin Vertical Slice)
* **Właściciel:** Core Platform Squad & Observability/SRE
* **Środowisko:** `perf-opt` (reprezentacja produkcji w skali 1:1)
* **Data:** 2026-12-08

---

## 1. Cel i Kontekst Biznesowy

Celem procedury jest empiryczna weryfikacja założeń modelu wydajnościowego (**Sizing Model**) oraz zachowania wzorca **Cache-Aside + Write-Behind** przy skrajnym obciążeniu.

Ścieżka `/stats` odpowiada za **89,0%** całego ruchu ekosystemu 6 gier Nib-Barrel:
- **Szczyt bazowy (Model):** **38 461 RPS**
- **Szczyt bezpieczny (Sizing Envelope):** **41 219 RPS** (ponad 106 mln żądań/h)
- **Skrajny Envelope całego ekosystemu:** **46 313 RPS**

W Milestone 3 uruchamiamy pionowy wycinek (*Thin Vertical Slice*) dla dwóch największych klastrów:
- **API #1 (*Pythodorus 3*):** **21 527 RPS** na `/stats` (58,4% ruchu)
- **API #3 (*Agrippa Mosa* 1 & 2):** **15 353 RPS** na `/stats` (41,6% ruchu)
- **Łącznie API #1 + API #3:** **36 880 RPS** (ponad 95% całego ruchu ścieżki statystyk).

---

## 2. Kryteria Akceptacji i Weryfikacja Sizing Model

Podczas trwania testu system musi spełnić poniższe twarde wskaźniki SLI/SLO:

| Metryka / Komponent | Próg akceptacji (SLO) | Pomiar / Źródło | Weryfikacja modelu |
| :--- | :--- | :--- | :--- |
| **Opóźnienie p99 (GET `/stats`)** | **< 150 ms** | k6 / OTel / CloudWatch ALB | Potwierdzenie czasu odpowiedzi Valkey (< 2 ms) |
| **Opóźnienie p99 (POST `/stats`)** | **< 50 ms** (cel < 15 ms) | k6 / OTel | Potwierdzenie asynchronicznego zapisu w SQS |
| **Wskaźnik dostępności (SLI)** | **≥ 99,90%** (błędy 5xx < 0,1%) | CloudWatch ALB HTTP 5xx | Zgodność z Error Budgetem ścieżki `/stats` |
| **Liczba zadań ECS (API #1)** | **54 zadania** w szczycie (max 90) | ECS Service DesiredCount | Zgodność z Sekcją 3 Sizing Model |
| **Liczba zadań ECS (API #3)** | **39 zadań** w szczycie (max 65) | ECS Service DesiredCount | Zgodność z Sekcją 3 Sizing Model |
| **Średnie CPU kontenerów ECS** | **~50% – 55%** | CloudWatch ECSServiceAverageCPU | 45% zapasu na Garbage Collection i skoki |
| **Valkey Cache Hit Ratio** | **> 95%** | ElastiCache Valkey Metrics | Ochrona bazy relacyjnej przed zimnymi odczytami |
| **Opóźnienie zrzutu workera SQS** | **≤ 2 sekundy** | CloudWatch / Worker Logs | Gwarancja RPO < 5 sekund |
| **Zapytania do bazy Aurora Writer** | **< 100 zapytań wsadowych/s** | Performance Insights / RDS | Zastąpienie 41,2k pojedynczych UPDATE |
| **Load Shedding (Surge Test)** | HTTP 429 przy `in_flight > 500` | k6 / Application Logs | Ochrona przed kaskadową awarią pętli zdarzeń |

---

## 3. Architektura Przepływu Testowego

```text
[ Generator Obciążenia k6 ] (Rozproszone instancje w VPC)
           |
           | 41,2k - 46,3k RPS (60% GET / 40% POST)
           v
+-----------------------------------------------------------+
| Application Load Balancer (Path Routing /v1/stats/*)      |
+-----------------------------------------------------------+
           |
           v
+-----------------------------------------------------------+
| Amazon ECS Fargate ARM64 (service-stats, 400 RPS/task)    |
| [ App Container ] <---> [ ADOT OTel Sidecar ]             |
+-----------------------------------------------------------+
       |                                      |
       | GET (Cache-Aside, Hit > 95%)         | POST (Atomic update + SQS push)
       v                                      v
+-----------------------+              +-----------------------+
| ElastiCache Valkey    |              | Amazon SQS Queue      |
| (Cluster Mode Graviton|              | (Write-Behind Buffer) |
+-----------------------+              +-----------------------+
                                                  |
                                                  | Paczki co 2 s (do 500 rekordów)
                                                  v
                                       +-----------------------+
                                       | ecs-worker-stats      |
                                       +-----------------------+
                                                  |
                                                  | BATCH UPSERT (~80 qps)
                                                  v
                                       +-----------------------+
                                       | Amazon RDS Proxy (RW) |
                                       +-----------------------+
                                                  |
                                                  v
                                       +-----------------------+
                                       | Aurora Global DB      |
                                       | (PostgreSQL 16 Writer)|
                                       +-----------------------+
```

---

## 4. Przygotowanie Środowiska (Krok po Kroku)

### Krok 1: Wdrożenie i Walidacja Infrastruktury
Przed rozpoczęciem testu upewnij się, że cała warstwa Milestone 3 została zaaplikowana:

```bash
cd environments/perf-opt
terraform init
terraform apply -auto-approve

# Weryfikacja wyjść ALB
terraform output stats_slice_alb_dns_names
```

### Krok 2: Sprawdzenie Zdrowia Usług i Komunikacji
Zweryfikuj punkty końcowe `/healthz` obu klastrów:

```bash
API1_ALB=$(terraform output -json stats_slice_alb_dns_names | jq -r '.api_1')
API3_ALB=$(terraform output -json stats_slice_alb_dns_names | jq -r '.api_3')

curl -i "http://${API1_ALB}/healthz"
curl -i "http://${API3_ALB}/healthz"
```
Oczekiwana odpowiedź: `HTTP/1.1 200 OK` z ciałem `{"status":"healthy","service":"stats",...}`.

### Krok 3: Pre-Warming Cache Valkey (Opcjonalnie)
Aby odwzorować warunki produkcyjne (gdzie 80% ruchu trafia w rozgrzany zestaw 100k aktywnych graczy), uruchom skrypt wstępnego załadowania profili:

```bash
python3 -c "
import urllib.request, json, random
for alb in ['${API1_ALB}', '${API3_ALB}']:
    for i in range(1000):
        url = f'http://{alb}/v1/stats/usr_prewarm_{i}'
        req = urllib.request.Request(url, data=b'{\"score_delta\":10}', headers={'Content-Type':'application/json'})
        urllib.request.urlopen(req)
print('[OK] Cache primed')
"
```

---

## 5. Przebieg Testu Obciążeniowego

Do wygenerowania 41 219 – 46 313 RPS zalecane jest uruchomienie k6 z 2–4 maszyn EC2 `c7g.2xlarge` (Graviton) w podsieciach publicznych tego samego VPC, aby wyeliminować narzut publicznego internetu i ograniczenia portów lokalnej stacji.

### Profil Fazy Testowej (`stats-load-test.js`):
1. **Faza 1 (00:00 – 02:00): Rozgrzewka (Warm-up)**
   - Wzrost z 1 000 do 10 000 RPS.
   - Otwarcie pul połączeń TCP/HTTP, stabilizacja sidecarów ADOT.
2. **Faza 2 (02:00 – 05:00): Ruch Dzienny (Moderate Load)**
   - Wzrost z 10 000 do 20 000 RPS.
   - Pierwsze skalowanie ECS w oparciu o `ALBRequestCountPerTarget` i CPU.
3. **Faza 3 (05:00 – 10:00): Rampa do Szczytu (Peak Ramp-up)**
   - Wzrost z 20 000 do **41 219 RPS** (szczyt `/stats`).
   - Obserwacja autoskalowania do ~54 zadań w API #1 i ~39 zadań w API #3.
4. **Faza 4 (10:00 – 20:00): Stabilny Szczyt (Steady State Peak — 10 min)**
   - Utrzymanie stałego obciążenia **41 219 RPS**.
   - Sprawdzenie opóźnień p99, głębokości kolejki SQS i przepustowości workera.
5. **Faza 5 (20:00 – 23:00): Test Przeciążeniowy Envelope (Surge Stress)**
   - Skok do **46 313 RPS** (maksymalny sizing envelope ekosystemu).
   - Weryfikacja sufitu `max_capacity` oraz aktywacji mechanizmu *Load Shedding* (kody HTTP 429).
6. **Faza 6 (23:00 – 26:00): Wygaszenie i Skalowanie w Dół (Cooldown)**
   - Spadek do 5 000 RPS.
   - Weryfikacja poprawnego działania `scale_in_cooldown` (300 s) i braku przedwczesnego ubijania zadań.

### Uruchomienie Skryptu Automatycznego:

```bash
export API1_BASE_URL="http://${API1_ALB}"
export API3_BASE_URL="http://${API3_ALB}"

# Uruchomienie dedykowanego runnera
./scripts/load-test/run-load-test.sh
```

---

## 6. Monitorowanie w Czasie Rzeczywistym

### Zapytania PromQL (Amazon Managed Grafana / Prometheus):

1. **RPS na sekundę per klaster:**
   ```promql
   sum(rate(http_requests_total{job="nib-barrel-stats"}[1m])) by (cluster)
   ```

2. **Opóźnienie p99 na ścieżce odczytu (`stats_get`):**
   ```promql
   histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket{endpoint="stats_get"}[1m])) by (le)) * 1000
   ```
   *Wymóg:* Linia wykresu musi znajdować się poniżej poziomu **150 ms**.

3. **Opóźnienie p99 na ścieżce zapisu (`stats_post`):**
   ```promql
   histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket{endpoint="stats_post"}[1m])) by (le)) * 1000
   ```
   *Wymóg:* Linia wykresu musi znajdować się poniżej **50 ms** (typowo 8–15 ms).

4. **Liczba odrzuconych zapytań przez Load Shedding (HTTP 429):**
   ```promql
   sum(rate(http_requests_total{status="429"}[1m]))
   ```

### Inspekcja Kolejek SQS i Workerów z Poziomu AWS CLI:

```bash
# Głębokość kolejki SQS dla API #1
aws sqs get-queue-attributes \
    --queue-url $(terraform output -json stats_sqs_queue_urls | jq -r '.api_1') \
    --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible \
    --region eu-central-1

# Monitorowanie liczby aktywnych zadań w klastrach ECS
aws ecs describe-services \
    --cluster gm-perf-opt-api-1 \
    --services gm-perf-opt-api-1-stats gm-perf-opt-api-1-worker-stats_batch_upsert \
    --query "services[*].{Name:serviceName,Running:runningCount,Desired:desiredCount}" \
    --output table \
    --region eu-central-1
```

---

## 7. Kryteria Przerwania Testu (Abort / Circuit Breaker)

Dyżurny SRE / Inżynier Prowadzący ma obowiązek natychmiast zatrzymać test obciążeniowy w przypadku wystąpienia któregokolwiek ze zdarzeń:

1. **Przekroczenie p99 > 300 ms** utrzymujące się przez dłużej niż 60 sekund na operacjach odczytu.
2. **Wskaźnik błędów HTTP 5xx > 1,0%** (oznaczający awarię procesów kontenerowych, brak wolnych gniazd sieciowych lub wyciek pamięci).
3. **Obciążenie CPU instancji Aurora Writer > 80%** (wskazujące na problem z paczkowaniem w SQS lub brak indeksów w tabeli statystyk).
4. **Pojawienie się wiadomości w Dead Letter Queue (DLQ)** kolejki SQS.

### Procedura Awaryjna Przerwania:
```bash
# Natychmiastowe przerwanie k6
pkill -f k6 || docker kill $(docker ps -q --filter ancestor=grafana/k6)

# Sprawdzenie stanu klastra
aws ecs list-tasks --cluster gm-perf-opt-api-1 --desired-status RUNNING --region eu-central-1
```

---

## 8. Wnioski i Kryteria Gotowości do Milestone 4 (Go / No-Go)

Po zakończeniu testu i wygenerowaniu raportu końcowego, zespół zatwierdza przejście do **Milestone 4 (M4 — Full Compute & Canary)**, jeśli:
- [ ] Ścieżka `/stats` przyjęła szczytowe obciążenie **41 219 RPS** bez utraty danych.
- [ ] Zmierzony czas odpowiedzi `p99` na `/stats` wyniósł **< 150 ms**.
- [ ] Worker *Batch Upsert* efektywnie skompresował ruch zapisu z 16k–21k zdarzeń/s do poniżej **100 zapytań SQL/s** na instancji Writer.
- [ ] Autoskalowanie poprawnie przeskalowało serwisy Fargate ARM64 w górę do wartości szczytowych (~54 zadań dla API #1, ~39 zadań dla API #3) oraz bezpiecznie zredukowało zasoby po teście.
- [ ] Mechanizm *Load Shedding* poprawnie zabezpieczył aplikację przed kaskadową awarią przy próbie przesterowania do 46,3k+ RPS.
