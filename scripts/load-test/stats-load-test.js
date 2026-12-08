import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

// Custom Prometheus/OTel-aligned Metrics
const statsGetDuration = new Trend('stats_get_duration', true);
const statsPostDuration = new Trend('stats_post_duration', true);
const cacheHitRate = new Rate('valkey_cache_hit_rate');
const loadSheddingCounter = new Counter('load_shedding_429_total');
const sliSuccessRate = new Rate('stats_sli_success_rate');

// Test Configuration from environment variables
const API1_BASE_URL = __ENV.API1_BASE_URL || 'http://localhost:8080';
const API3_BASE_URL = __ENV.API3_BASE_URL || 'http://localhost:8081';

// Ratio between API #1 (21,527 RPS) and API #3 (15,353 RPS) => ~58.4% vs 41.6%
const API1_TRAFFIC_RATIO = 0.584;

export const options = {
  scenarios: {
    // 1. High-throughput constant-arrival-rate executor for 41.2k - 46.3k RPS
    stats_peak_simulation: {
      executor: 'ramping-arrival-rate',
      startRate: 1000,
      timeUnit: '1s',
      preAllocatedVUs: 2000,
      maxVUs: 15000,
      stages: [
        // Stage 1: Warm-up & connection pre-warming
        { target: 10000, duration: '2m' },
        // Stage 2: Normal daytime load
        { target: 20000, duration: '3m' },
        // Stage 3: Ramp up to Peak /stats load (38.5k - 41.2k RPS)
        { target: 41219, duration: '5m' },
        // Stage 4: Sustain Peak load (10 minutes steady state)
        { target: 41219, duration: '10m' },
        // Stage 5: Surge Envelope Stress (46,313 RPS Sizing Envelope Peak)
        { target: 46313, duration: '3m' },
        // Stage 6: Ramp down & observe autoscaling scale-in
        { target: 5000, duration: '3m' },
      ],
    },
  },
  thresholds: {
    // SLO Requirements from sizing-model (SLO 99.90% p99 < 150ms)
    'stats_get_duration': ['p(95)<50', 'p(99)<150'],
    'stats_post_duration': ['p(95)<25', 'p(99)<60'],
    'stats_sli_success_rate': ['rate>0.999'], // 99.90% SLI
    'http_req_failed': ['rate<0.001'],
  },
};

export default function () {
  // Deterministically select API target based on traffic decomposition
  const isApi1 = Math.random() < API1_TRAFFIC_RATIO;
  const baseUrl = isApi1 ? API1_BASE_URL : API3_BASE_URL;

  // Generate hot vs cold player ID distribution (Zipfian-like simulation)
  // 80% of traffic touches top 100k active players, 20% touches tail
  const isHotPlayer = Math.random() < 0.8;
  const playerNumber = isHotPlayer
    ? Math.floor(Math.random() * 100000)
    : Math.floor(Math.random() * 5000000);
  const playerId = `usr_${isApi1 ? 'p3' : 'am'}_${playerNumber}`;

  // 60% Read (GET) vs 40% Write (POST) per mobile gaming session profile
  const isRead = Math.random() < 0.60;

  if (isRead) {
    // GET /v1/stats/:playerId (Cache-Aside Valkey read)
    const res = http.get(`${baseUrl}/v1/stats/${playerId}`, {
      tags: { endpoint: 'stats_get', api: isApi1 ? 'api_1' : 'api_3' },
      timeout: '3s',
    });

    statsGetDuration.add(res.timings.duration);

    if (res.status === 200) {
      sliSuccessRate.add(1);
      const isHit = res.headers['X-Cache'] === 'HIT';
      cacheHitRate.add(isHit ? 1 : 0);
    } else if (res.status === 429) {
      loadSheddingCounter.add(1);
      // In load shedding, 429 is deliberate protection, but tracked separately
    } else {
      sliSuccessRate.add(0);
    }

    check(res, {
      'GET status is 200 or 429': (r) => r.status === 200 || r.status === 429,
    });
  } else {
    // POST /v1/stats/:playerId (Write-Behind Valkey + SQS enqueue)
    const payload = JSON.stringify({
      score_delta: Math.floor(Math.random() * 250) + 10,
      match_won: Math.random() > 0.5,
    });

    const res = http.post(`${baseUrl}/v1/stats/${playerId}`, payload, {
      headers: { 'Content-Type': 'application/json' },
      tags: { endpoint: 'stats_post', api: isApi1 ? 'api_1' : 'api_3' },
      timeout: '3s',
    });

    statsPostDuration.add(res.timings.duration);

    if (res.status === 202) {
      sliSuccessRate.add(1);
    } else if (res.status === 429) {
      loadSheddingCounter.add(1);
    } else {
      sliSuccessRate.add(0);
    }

    check(res, {
      'POST status is 202 Accepted or 429': (r) => r.status === 202 || r.status === 429,
    });
  }
}
