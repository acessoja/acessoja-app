"""In-process timing probe; run only inside the isolated performance app container."""
import json
import os
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]) if str(__file__).startswith('/app/') else '/app')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'acessoja.settings')

import django  # noqa: E402
django.setup()

from django.core.cache import caches  # noqa: E402
from django.db import connection  # noqa: E402
from django.test import Client  # noqa: E402
from django.test.utils import CaptureQueriesContext  # noqa: E402
from locais.discovery_integrated import PublicMapIndexAPIView  # noqa: E402
from rest_framework.renderers import JSONRenderer  # noqa: E402

cache = caches['default']
cache_get, cache_set = cache.get, cache.set
json_render = JSONRenderer.render
client = Client(HTTP_HOST='127.0.0.1', HTTP_ACCEPT='application/json')
metrics = {}


def timed_get(*args, **kwargs):
    start = time.perf_counter()
    value = cache_get(*args, **kwargs)
    metrics['redis_get_ms'] += (time.perf_counter() - start) * 1000
    metrics['redis_hit' if value is not None else 'redis_miss'] += 1
    return value


def timed_set(*args, **kwargs):
    start = time.perf_counter()
    value = cache_set(*args, **kwargs)
    metrics['redis_set_ms'] += (time.perf_counter() - start) * 1000
    metrics['redis_sets'] += 1
    return value


def timed_render(self, data, *args, **kwargs):
    start = time.perf_counter()
    value = json_render(self, data, *args, **kwargs)
    metrics['json_render_ms'] += (time.perf_counter() - start) * 1000
    return value


def measure(name, path, etag=None):
    global metrics
    metrics = {
        key: 0 for key in (
            'redis_get_ms', 'redis_set_ms', 'redis_hit', 'redis_miss', 'redis_sets', 'json_render_ms'
        )
    }
    headers = {'HTTP_IF_NONE_MATCH': etag} if etag else {}
    start = time.perf_counter()
    with CaptureQueriesContext(connection) as queries:
        response = client.get(path, **headers)
        body = response.content
    total_ms = (time.perf_counter() - start) * 1000
    result = {
        'case': name, 'status': response.status_code, 'total_ms': round(total_ms, 2),
        'sql_count': len(queries),
        'sql_ms': round(sum(float(query['time']) for query in queries) * 1000, 2),
        'json_render_ms': round(metrics['json_render_ms'], 2),
        'body_bytes': len(body), 'etag': response.get('ETag'),
        'redis_get_ms': round(metrics['redis_get_ms'], 2),
        'redis_set_ms': round(metrics['redis_set_ms'], 2),
        'redis_hit': metrics['redis_hit'], 'redis_miss': metrics['redis_miss'],
        'redis_sets': metrics['redis_sets'],
    }
    if body and response.status_code == 200:
        payload = json.loads(body)
        if isinstance(payload, dict):
            result['count'] = payload.get('count')
            result['results_len'] = (
                len(payload['results']) if isinstance(payload.get('results'), list) else None
            )
    print(json.dumps(result, sort_keys=True), flush=True)
    return result


def main():
    if connection.vendor != 'postgresql' or connection.settings_dict['NAME'] != 'acessoja_performance':
        raise SystemExit('Refusing to run outside the isolated PostgreSQL database')
    from unittest.mock import patch
    prefix = 'card127-measure-' + uuid.uuid4().hex
    with patch.object(cache, 'get', side_effect=timed_get), \
         patch.object(cache, 'set', side_effect=timed_set), \
         patch.object(JSONRenderer, 'render', timed_render), \
         patch.object(PublicMapIndexAPIView, 'cache_prefix', prefix):
        cold = measure('index_cold', '/api/locais/indice-mapa/')
        warm = measure('index_warm', '/api/locais/indice-mapa/')
        measure('index_304', '/api/locais/indice-mapa/', warm['etag'])
        if cold['status'] != 200 or warm['status'] != 200:
            raise SystemExit('Index probe failed')
        measure('discovery', '/api/locais/descoberta/?categorias=restaurante')
        measure('paged', '/api/locais/?paginated=true&page=1&page_size=50&ordering=name')
        measure(
            'filtered',
            '/api/locais/?paginated=true&page=1&page_size=50&categorias=restaurante&recursos=banheiro_acessivel',
        )


if __name__ == '__main__':
    main()
