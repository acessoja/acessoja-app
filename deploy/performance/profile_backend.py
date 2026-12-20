"""CPU attribution only; cProfile timings are not benchmark latencies."""
import cProfile
import json
import os
import pstats
import sys
import time
import uuid
from unittest.mock import patch

sys.path.insert(0, '/app')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'acessoja.settings')

import django  # noqa: E402
django.setup()

from django.db import connection  # noqa: E402
from django.test import Client  # noqa: E402
from locais.discovery_integrated import PublicMapIndexAPIView  # noqa: E402


def profile_case(name, path, cold_index=False):
    client = Client(HTTP_HOST='127.0.0.1', HTTP_ACCEPT='application/json')
    profiler = cProfile.Profile()
    prefix = 'card127-cprofile-' + uuid.uuid4().hex
    cache_prefix = prefix if cold_index else PublicMapIndexAPIView.cache_prefix
    with patch.object(PublicMapIndexAPIView, 'cache_prefix', cache_prefix):
        start = time.perf_counter()
        profiler.enable()
        response = client.get(path)
        body_len = len(response.content)
        profiler.disable()
        total_ms = (time.perf_counter() - start) * 1000
    stats = pstats.Stats(profiler)
    ranked = sorted(stats.stats.items(), key=lambda item: item[1][3], reverse=True)
    functions = [
        {'module': key[0].replace('/app/', ''), 'line': key[1], 'function': key[2],
         'calls': values[1], 'cumulative_ms': round(values[3] * 1000, 1),
         'self_ms': round(values[2] * 1000, 1)}
        for key, values in ranked[:35]
    ]
    print(json.dumps({'case': name, 'status': response.status_code, 'body_bytes': body_len,
                      'profiled_total_ms': round(total_ms, 1), 'functions': functions}))


if __name__ == '__main__':
    if connection.vendor != 'postgresql' or connection.settings_dict['NAME'] != 'acessoja_performance':
        raise SystemExit('Refusing to run outside the isolated PostgreSQL database')
    profile_case('discovery', '/api/locais/descoberta/?categorias=restaurante')
    profile_case('index_cold', '/api/locais/indice-mapa/', cold_index=True)
