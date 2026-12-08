import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

// ---------------------------------------------------------------------------------------------------------------------
// Nib-Barrel Gaming Platform: 46 313 Peak RPS Full Ecosystem Load Test
// Simulates concurrent traffic across all 13 services in 5 clusters (/stats, /auth, /payments, web)
// Architecture Decisions: ADR-003, ADR-006, ADR-007, ADR-011
// ---------------------------------------------------------------------------------------------------------------------

// Metric Trends per Critical Path
const statsLatency = new Trend('stats_latency_ms', true);
const authLatency = new Trend('auth_latency_ms', true);
const paymentsLatency = new Trend('payments_latency_ms', true);
const webLatency = new Trend('web_latency_ms', true);

// SLI Success Rates per SLO Tier
const statsSLIRate = new Rate('stats_sli_rate');       // Target >= 99.90%
const authSLIRate = new Rate('auth_sli_rate');         // Target >= 99.95%
const paymentsSLIRate = new Rate('payments_sli_rate'); // Target >= 99.99%
const overallSLIRate = new Rate('overall_sli_rate');   // Target >= 99.50%

// Operational Counters
const loadShedding429Counter = new Counter('load_shedding_429_total');
const idempotentPaymentsCounter = new Counter('payments_idempotent_replays');

// Cluster Target Base URLs
const API1_BASE_URL = __ENV.API1_BASE_URL || 'http://localhost:8080';
const API2_BASE_URL = __ENV.API2_BASE_URL || 'http://localhost:8080';
const API3_BASE_URL = __ENV.API3_BASE_URL || 'http://localhost:8081';
const API4_BASE_URL = __ENV.API4_BASE_URL || 'http://localhost:8080';
const WEB_BASE_URL  = __ENV.WEB_BASE_URL  || 'http://localhost:8080';

// Traffic Decomposition Weights (Total: 46 313 Peak RPS)
// /stats: 41 219 RPS (88.99%)
// /auth:   4 355 RPS ( 9.40%)
// /payments: 741 RPS ( 1.60%)
export const options = {
  scenarios: {
    full_compute_peak: {
      executor: 'ramping-arrival-rate',
      startRate: 2000,
      timeUnit: '1s',
      preAllocatedVUs: 3000,
      maxVUs: 25000,
      stages: [
        // Stage 1: Pre-warming & connections (0 to 15 000 RPS over 2 min)
        { target: 15000, duration: '2m' },
        // Stage 2: Normal daytime load (25 000 RPS over 3 min)
        { target: 25000, duration: '3m' },
        // Stage 3: Ramp up to Peak Envelope (46 313 RPS over 5 min)
        { target: 46313, duration: '5m' },
        // Stage 4: Sustain Peak Load (46 313 RPS for 10 min steady state)
        { target: 46313, duration: '10m' },
        // Stage 5: Autoscaling Scale-in verification (5 000 RPS over 3 min)
        { target: 5000, duration: '3m' },
      ],
    },
  },
  thresholds: {
    // Latency SLOs per Section 5 & NFR baseline
    'stats_latency_ms': ['p(95)<50', 'p(99)<150'],     // p99 < 150 ms
    'auth_latency_ms': ['p(95)<35', 'p(99)<100'],      // p99 < 100 ms
    'payments_latency_ms': ['p(95)<200', 'p(99)<400'], // p99 < 400 ms
    'web_latency_ms': ['p(95)<100', 'p(99)<250'],
    // Availability SLIs per SLO contract
    'stats_sli_rate': ['rate>0.9990'],                 // SLO 99.90%
    'auth_sli_rate': ['rate>0.9995'],                  // SLO 99.95%
    'payments_sli_rate': ['rate>0.9999'],              // SLO 99.99%
    'overall_sli_rate': ['rate>0.9950'],               // External SLI >= 99.50%
  },
};

export default function () {
  const rand = Math.random();

  if (rand < 0.8899) {
    // -----------------------------------------------------------------------
    // Path 1: /stats (88.99% => 41 219 Peak RPS)
    // -----------------------------------------------------------------------
    executeStatsRequest();
  } else if (rand < 0.9839) {
    // -----------------------------------------------------------------------
    // Path 2: /auth (9.40% => 4 355 Peak RPS)
    // -----------------------------------------------------------------------
    executeAuthRequest();
  } else if (rand < 0.9999) {
    // -----------------------------------------------------------------------
    // Path 3: /payments (1.60% => 741 Peak RPS, Strict ACID & Idempotency)
    // -----------------------------------------------------------------------
    executePaymentsRequest();
  } else {
    // -----------------------------------------------------------------------
    // Path 4: Dienekes Plaza Web (SSR / BFF)
    // -----------------------------------------------------------------------
    executeWebRequest();
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Subroutines for path simulation
// ---------------------------------------------------------------------------------------------------------------------

function selectClusterEndpoint() {
  const r = Math.random();
  // API #1: 52.2% | API #3: 37.2% | API #4: 8.9% | API #2: 1.6%
  if (r < 0.522) return { url: API1_BASE_URL, cluster: 'api_1' };
  if (r < 0.894) return { url: API3_BASE_URL, cluster: 'api_3' };
  if (r < 0.983) return { url: API4_BASE_URL, cluster: 'api_4' };
  return { url: API2_BASE_URL, cluster: 'api_2' };
}

function executeStatsRequest() {
  const target = selectClusterEndpoint();
  const playerNum = Math.floor(Math.random() * 200000);
  const playerId = `usr_${target.cluster}_${playerNum}`;

  // 60% Reads (GET Cache-Aside) vs 40% Writes (POST Write-Behind)
  if (Math.random() < 0.60) {
    const res = http.get(`${target.url}/v1/stats/${playerId}`, {
      tags: { endpoint: 'stats_get', cluster: target.cluster },
      timeout: '3s',
    });
    statsLatency.add(res.timings.duration);

    if (res.status === 200) {
      statsSLIRate.add(1);
      overallSLIRate.add(1);
    } else if (res.status === 429) {
      loadShedding429Counter.add(1);
    } else {
      statsSLIRate.add(0);
      overallSLIRate.add(0);
    }
  } else {
    const payload = JSON.stringify({ score_delta: 50, match_won: true });
    const res = http.post(`${target.url}/v1/stats/${playerId}`, payload, {
      headers: { 'Content-Type': 'application/json' },
      tags: { endpoint: 'stats_post', cluster: target.cluster },
      timeout: '3s',
    });
    statsLatency.add(res.timings.duration);

    if (res.status === 202) {
      statsSLIRate.add(1);
      overallSLIRate.add(1);
    } else if (res.status === 429) {
      loadShedding429Counter.add(1);
    } else {
      statsSLIRate.add(0);
      overallSLIRate.add(0);
    }
  }
}

function executeAuthRequest() {
  const target = selectClusterEndpoint();
  const playerNum = Math.floor(Math.random() * 500000);
  const playerId = `usr_${target.cluster}_${playerNum}`;

  // 70% Token Verification (in-memory ES256) vs 30% Full Login / Refresh
  if (Math.random() < 0.70) {
    const res = http.get(`${target.url}/v1/auth/verify`, {
      headers: { 'Authorization': 'Bearer mock.jwt.token' },
      tags: { endpoint: 'auth_verify', cluster: target.cluster },
      timeout: '2s',
    });
    authLatency.add(res.timings.duration);

    if (res.status === 200) {
      authSLIRate.add(1);
      overallSLIRate.add(1);
    } else if (res.status === 429) {
      loadShedding429Counter.add(1);
    } else {
      authSLIRate.add(0);
      overallSLIRate.add(0);
    }
  } else {
    const payload = JSON.stringify({ player_id: playerId, device_token: 'dev_mock_123' });
    const res = http.post(`${target.url}/v1/auth/login`, payload, {
      headers: { 'Content-Type': 'application/json' },
      tags: { endpoint: 'auth_login', cluster: target.cluster },
      timeout: '2s',
    });
    authLatency.add(res.timings.duration);

    if (res.status === 200) {
      authSLIRate.add(1);
      overallSLIRate.add(1);
    } else if (res.status === 429) {
      loadShedding429Counter.add(1);
    } else {
      authSLIRate.add(0);
      overallSLIRate.add(0);
    }
  }
}

function executePaymentsRequest() {
  const target = selectClusterEndpoint();
  const playerNum = Math.floor(Math.random() * 100000);
  const playerId = `usr_${target.cluster}_${playerNum}`;
  // 95% unique idempotent transactions, 5% intentional retries to verify SET NX
  const isRetry = Math.random() < 0.05;
  const idempotencyKey = isRetry
    ? `idem_retry_${playerId}`
    : `idem_${playerId}_${Date.now()}_${Math.floor(Math.random() * 10000)}`;

  const payload = JSON.stringify({
    player_id: playerId,
    item_id: 'gems_1000',
    amount: 9.99,
    currency: 'EUR',
  });

  const res = http.post(`${target.url}/v1/payments/checkout`, payload, {
    headers: {
      'Content-Type': 'application/json',
      'Idempotency-Key': idempotencyKey,
    },
    tags: { endpoint: 'payments_checkout', cluster: target.cluster },
    timeout: '4s',
  });

  paymentsLatency.add(res.timings.duration);

  if (res.status === 201) {
    paymentsSLIRate.add(1);
    overallSLIRate.add(1);
  } else if (res.status === 200) {
    // Idempotent duplicate handled successfully
    idempotentPaymentsCounter.add(1);
    paymentsSLIRate.add(1);
    overallSLIRate.add(1);
  } else if (res.status === 429) {
    loadShedding429Counter.add(1);
  } else {
    paymentsSLIRate.add(0);
    overallSLIRate.add(0);
  }
}

function executeWebRequest() {
  const res = http.get(`${WEB_BASE_URL}/`, {
    tags: { endpoint: 'web_ssr', cluster: 'web' },
    timeout: '2s',
  });
  webLatency.add(res.timings.duration);

  if (res.status === 200) {
    overallSLIRate.add(1);
  } else if (res.status === 429) {
    loadShedding429Counter.add(1);
  } else {
    overallSLIRate.add(0);
  }
}
