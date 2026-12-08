# Runbook: DR Failover GameDay (RTO ≤ 15 min)

Ten dokument opisuje procedurę testowania awaryjnego przełączenia na region zapasowy (DR) - tzw. DR GameDay. Naszym celem jest osiągnięcie czasu **RTO ≤ 15 min (typowo ok. 6,5 min)**.

## Etapy Przełączenia (Failover)

### Krok 1: Weryfikacja awarii
- Sprawdź alarmy w Amazon Managed Grafana (AMG) / PagerDuty.
- Zweryfikuj, że metryki Aurora i ECS wskazują na niedostępność strefy `eu-central-1`.

### Krok 2: Uruchomienie przełączenia bazy danych (Aurora Global Database)
Używamy AWS Systems Manager Automation lub naszego skryptu DR.
```bash
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_1-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_2-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_3-global"
./scripts/dr-gameday/dr-failover.sh "aurora-perf-opt-api_4-global"
```
Czas przełączenia Aurory wynosi zazwyczaj ok. 1-2 minut. Klastry w regionie zapasowym `eu-west-1` zostaną wypromowane do roli primary.

### Krok 3: Progressive Ramp-Up dla zimnego cache'u Valkey
Klastry Valkey w regionie DR są "zimne" (nie posiadają danych zapisanych w cache, gdyż nie replikujemy cache'u cross-region).
Aplikacja wykorzystuje wzorzec *Cache-Aside*:
- Zapytania zaczną chybować (cache miss) i uderzać bezpośrednio do bazy danych RDS.
- Ponieważ bazy są wspomagane przez Amazon RDS Proxy, unikniemy natychmiastowego przeciążenia połączeniami.
- Aby zapobiec przeciążeniu we/wy bazy danych, musimy sterować ruchem i płynnie go zwiększać (Progressive Ramp-Up) na Load Balancerze w DR.

### Krok 4: Przełączenie ruchu DNS za pomocą Route 53 ARC
Wykorzystujemy Route 53 Application Recovery Controller (ARC), aby zmienić routing w Global Accelerator / CloudFront.
```bash
# Wyłączenie ruchu w eu-central-1
./scripts/dr-gameday/arc-routing-switch.sh <PrimaryControlARN> Off

# Włączenie ruchu w eu-west-1 (początkowo np. 10%, rosnąco z czasem do 100%)
./scripts/dr-gameday/arc-routing-switch.sh <DRControlARN> On
```
Przekierowanie Anycast zaktualizuje się globalnie w około 1-3 minuty.

## Weryfikacja po przełączeniu
- Zweryfikuj, że SLI w regionie zapasowym wynosi > 99,5%.
- Zaloguj się do aplikacji testowej, aby sprawdzić `Rywalizację` oraz `Płatności` i upewnić się, że *Transactional Outbox* z DynamoDB i SQS zachował integralność danych.
