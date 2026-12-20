import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Trend } from 'k6/metrics';

const profile = __ENV.PROFILE || 'first_use';
if (!['first_use', 'continued'].includes(profile)) {
  throw new Error(`Unknown profile: ${profile}`);
}
const vus = Number(__ENV.VUS || 1);
const iterations = Number(__ENV.ITERATIONS || (profile === 'first_use' ? 1 : 5));
const url = (__ENV.BASE_URL || 'http://app:8000') + '/api/locais/indice-mapa/';

export const options = {
  scenarios: {
    client: { executor: 'per-vu-iterations', vus, iterations, maxDuration: '2m' },
  },
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'],
};

const duration = new Trend('profile_duration_ms');
const waiting = new Trend('profile_waiting_ms');
const receiving = new Trend('profile_receiving_ms');
const bodyBytes = new Counter('profile_body_bytes');
const responses = new Counter('profile_responses');
const status200 = new Counter('profile_200');
const status304 = new Counter('profile_304');
const failures = new Counter('profile_failures');

export function setup() {
  if (profile !== 'continued') return {};
  const response = http.get(url, { headers: { Accept: 'application/json' }, tags: { phase: 'bootstrap' }, timeout: '30s' });
  const etag = response.headers.ETag || response.headers.Etag;
  if (response.status !== 200 || !etag || response.json('count') !== 5000) {
    throw new Error('Cannot bootstrap a valid cached map index');
  }
  return { etag };
}

export default function (data) {
  const headers = { Accept: 'application/json' };
  if (profile === 'continued') headers['If-None-Match'] = data.etag;
  const response = http.get(url, { headers, tags: { phase: profile }, timeout: '30s' });
  responses.add(1);
  duration.add(response.timings.duration);
  waiting.add(response.timings.waiting);
  receiving.add(response.timings.receiving);
  bodyBytes.add(Number(response.headers['Content-Length'] || 0));
  if (response.status === 200) status200.add(1);
  if (response.status === 304) status304.add(1);
  let valid = false;
  if (profile === 'first_use' && response.status === 200) {
    const body = response.json();
    const ids = body.results?.map((row) => row.canonical_id) || [];
    valid = body.schema_version === 1 && body.count === 5000 &&
      ids.length === body.count && new Set(ids).size === ids.length &&
      body.complete === false && !!(response.headers.ETag || response.headers.Etag);
  } else if (profile === 'continued') {
    valid = response.status === 304 && !response.body &&
      (response.headers.ETag || response.headers.Etag) === data.etag;
  }
  check(response, { 'client contract preserved': () => valid });
  if (!valid) failures.add(1);
  sleep(2);
}
