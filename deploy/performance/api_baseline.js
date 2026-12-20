import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE = __ENV.BASE_URL || 'http://app:8000';
const VUS = Number(__ENV.VUS || 1);
const DURATION = __ENV.DURATION || '30s';

export const options = {
  vus: VUS,
  duration: DURATION,
  discardResponseBodies: false,
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'],
};

const allRequests = [
  ['paged_places', '/api/locais/?paginated=true&page=1&page_size=50&ordering=name'],
  ['public_map_index', '/api/locais/indice-mapa/'],
  ['integrated_discovery', '/api/locais/descoberta/?categorias=restaurante'],
  ['combined_accessibility_filter', '/api/locais/?paginated=true&page=1&page_size=50&categorias=restaurante&recursos=banheiro_acessivel'],
];

const requests = __ENV.ONLY_ENDPOINT
  ? allRequests.filter(([name]) => name === __ENV.ONLY_ENDPOINT)
  : allRequests;

if (requests.length === 0) {
  throw new Error(`Unknown endpoint selector: ${__ENV.ONLY_ENDPOINT}`);
}

export default function () {
  for (const [name, path] of requests) {
    const response = http.get(`${BASE}${path}`, {
      headers: { Accept: 'application/json' },
      tags: { endpoint: name },
      timeout: '10s',
    });
    check(response, {
      [`${name} status 200`]: (r) => r.status === 200,
      [`${name} JSON payload`]: (r) => r.headers['Content-Type']?.includes('application/json') && !!r.json(),
    });
  }
  sleep(1);
}
