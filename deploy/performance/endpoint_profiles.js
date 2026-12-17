import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Trend } from 'k6/metrics';

const endpoints = {
  paged: '/api/locais/?paginated=true&page=1&page_size=50&ordering=name',
  discovery: '/api/locais/descoberta/?categorias=restaurante',
  filtered_empty: '/api/locais/?paginated=true&page=1&page_size=50&categorias=restaurante&recursos=banheiro_acessivel',
};
const endpoint = __ENV.ENDPOINT || 'paged';
const datasetCount = Number(__ENV.DATASET_COUNT || 10000);
if (!endpoints[endpoint]) throw new Error(`Unknown endpoint: ${endpoint}`);
const url = (__ENV.BASE_URL || 'http://app:8000') + endpoints[endpoint];

export const options = {
  vus: Number(__ENV.VUS || 1),
  duration: __ENV.DURATION || '15s',
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'],
};

const bodyBytes = new Counter('profile_body_bytes');
const responses = new Counter('profile_responses');
const failures = new Counter('profile_failures');
const waiting = new Trend('profile_waiting_ms');
const receiving = new Trend('profile_receiving_ms');

export default function () {
  const response = http.get(url, { headers: { Accept: 'application/json' }, timeout: '30s' });
  responses.add(1);
  bodyBytes.add(Number(response.headers['Content-Length'] || 0));
  waiting.add(response.timings.waiting);
  receiving.add(response.timings.receiving);
  let valid = response.status === 200;
  if (valid) {
    const body = response.json();
    const rows = body?.results;
    if (!Array.isArray(rows)) valid = false;
    else if (endpoint === 'paged') {
      const ids = rows.map((row) => row.id_local);
      valid = body.count === datasetCount && rows.length === 50 && new Set(ids).size === 50;
    } else if (endpoint === 'discovery') {
      const ids = rows.map((row) => row.canonical_id);
      valid = body.count === 910 && rows.length === 20 &&
        new Set(ids).size === 20 && typeof body.next === 'string';
    } else {
      valid = body.count === 0 && rows.length === 0;
    }
  }
  check(response, { 'contract preserved': () => valid });
  if (!valid) failures.add(1);
  sleep(1);
}
