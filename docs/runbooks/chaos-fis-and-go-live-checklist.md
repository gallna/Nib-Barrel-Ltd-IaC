# Chaos Engineering (FIS) & Go-Live Checklist

## 1. Scenariusze Eksperymentów AWS FIS

Poniższe eksperymenty są uruchamiane cyklicznie w środowisku `perf-opt` (raz w tygodniu) oraz `prod` (raz w miesiącu poza godzinami szczytu):

1. **Awaria AZ (AZ Blackhole):**
   - **Cel:** Odcięcie ruchu w `eu-central-1a` na 15 minut.
   - **Oczekiwany rezultat:** ALB, ECS, Valkey i Aurora automatycznie przekierowują ruch do `eu-central-1b` i `eu-central-1c`. Przezroczyste dla graczy, spadek SLI < 0.1%.

2. **Failover bazy Aurora (Writer Node):**
   - **Cel:** Wymuszenie przełączenia lidera (failover) na replikę.
   - **Oczekiwany rezultat:** RDS Proxy kolejkuje zapytania i wznawia połączenie w czasie < 3 sekund. Brak błędów HTTP 5xx.

3. **Utrata Cache'u (Valkey) + Progressive Ramp-Up:**
   - **Cel:** Restart głównego sharda, wymuszający "Cache Miss" dla ogromnej liczby kluczy.
   - **Oczekiwany rezultat:** Baza Aurora absorbuje uderzenie, autoskalowanie ECS dokłada instancje, aplikacje stosują mechanizm jitter/backoff.

4. **Degradacja 3rd-Party (Google Play API):**
   - **Cel:** Wstrzyknięcie 5 s opóźnienia do wywołań API zewnętrznego (płatności).
   - **Oczekiwany rezultat:** Otwarcie Circuit Breakera po kilku błędach. Płatności przechodzą w tryb asynchroniczny z wpisem do kolejki.

5. **Region Failover (DR Gameday):**
   - **Cel:** Całkowite wyłączenie środowiska w `eu-central-1` i skierowanie ruchu do `eu-west-1` (Route53 ARC).
   - **Oczekiwany rezultat:** RTO poniżej 15 minut (cel: 7 min), system pomyślnie rozgrzewa cache.

## 2. Production Readiness Review (Bramka Akceptacyjna)

Przed wpuszczeniem ruchu graczy na nowo zbudowane środowisko `prod` należy sprawdzić:
- [ ] **Observability:** X-Ray z Tail-Based Sampling włączony, AMP i AMG poprawnie zbierają dane.
- [ ] **Alertowanie:** Alarmy oparte na SLO Burn Rate dla `/payments` działają i weryfikują progi 14.4x (SEV-1).
- [ ] **Testy syntetyczne:** Canaries we wszystkich 4 lokalizacjach europejskich są 'Zielone'.
- [ ] **Bezpieczeństwo:** Zasady WAF Rate Limit (3000 req/5min) w trybie BLOCK.
- [ ] **Skalowanie:** Minimalne liczby zadań ECS pokrywają się ze skalą obliczeniową z Sekcji 10 (od 93 zadań).
- [ ] **DR:** Replikacja bazy danych (Global Aurora) opóźniona maksymalnie o kilkanaście milisekund.
