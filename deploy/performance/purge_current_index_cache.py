"""Delete only the current public-index key in the isolated lab Redis database."""
import os
import sys
from urllib.error import HTTPError
from urllib.request import Request, urlopen

sys.path.insert(0, '/app')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'acessoja.settings')

import django  # noqa: E402
django.setup()

from django.core.cache import cache  # noqa: E402
from django.db import connection  # noqa: E402
from locais.models import Local  # noqa: E402


def main():
    if connection.vendor != 'postgresql' or connection.settings_dict['NAME'] != 'acessoja_performance':
        raise SystemExit('Refusing to run outside the isolated PostgreSQL database')
    if cache._cache.get_client().connection_pool.connection_kwargs.get('db') != 1:
        raise SystemExit('Refusing to purge outside Redis DB 1')
    if Local.objects.count() != 10001:
        raise SystemExit('Dataset count changed; expected frozen 10001')
    request = Request('http://127.0.0.1:8000/api/locais/indice-mapa/',
                      headers={'Accept': 'application/json', 'If-None-Match': '*'})
    try:
        response = urlopen(request, timeout=30)
    except HTTPError as error:
        response = error
    etag = response.headers.get('ETag')
    if response.status != 304 or not etag:
        raise SystemExit('Failed to retrieve current version with conditional request')
    key = 'public-map-index-v1:' + etag.strip('"')
    existed = cache.get(key) is not None
    deleted = cache.delete(key)
    print(f'database=acessoja_performance dataset=10001 redis_db=1 key_existed={existed} key_deleted={deleted}')


if __name__ == '__main__':
    main()
