"""One non-destructive synthetic version change in the isolated performance DB."""
import hashlib
import json
import os
import sys
from urllib.error import HTTPError
from urllib.request import Request, urlopen

sys.path.insert(0, '/app')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'acessoja.settings')

import django  # noqa: E402
django.setup()

from django.db import connection  # noqa: E402
from locais.models import Local  # noqa: E402

BASE = 'http://127.0.0.1:8000'
MARKER = 'acessoja-performance-update-001'


def fetch(path, etag=None):
    headers = {'Accept': 'application/json'}
    if etag:
        headers['If-None-Match'] = etag
    try:
        response = urlopen(Request(BASE + path, headers=headers), timeout=30)
    except HTTPError as error:
        response = error
    body = response.read()
    return (
        response.status, response.headers.get('ETag'), json.loads(body) if body else None,
        hashlib.sha256(body).hexdigest(),
    )


def main():
    if connection.vendor != 'postgresql' or connection.settings_dict['NAME'] != 'acessoja_performance':
        raise SystemExit('Refusing to run outside the isolated PostgreSQL database')
    if Local.objects.filter(osm_id=MARKER).exists():
        raise SystemExit('Synthetic update already exists; refusing to repeat')
    before_count = Local.objects.count()
    if before_count != 10000:
        raise SystemExit(f'Unexpected baseline count {before_count}; refusing to change dataset')
    status, old_etag, old, old_hash = fetch('/api/locais/indice-mapa/')
    if status != 200 or old['count'] != 5000 or not old_etag:
        raise SystemExit('Expected initial map index not available')
    old_ids = [row['canonical_id'] for row in old['results']]
    place = Local.objects.create(
        nome='Performance Fixture Update 00001',
        endereco='Rua Sintetica de Atualizacao, Lote 00001',
        distancia=0.0, latitude=-16.3301, longitude=-48.9511,
        categoria='parque', subcategoria='parque', osm_id=MARKER,
    )
    status, new_etag, new, new_hash = fetch('/api/locais/indice-mapa/', old_etag)
    new_ids = [row['canonical_id'] for row in new['results']] if new else []
    bbox = '-16.33015,-48.95115,-16.33005,-48.95105'
    discovery_status, _, discovery, _ = fetch('/api/locais/descoberta/?bbox=' + bbox + '&projection=map')
    detail_status, _, _, _ = fetch(f'/api/locais/{place.pk}/')
    result = {
        'database_count_before': before_count,
        'database_count_after': Local.objects.count(),
        'old_index_status': 200,
        'new_index_status_with_old_etag': status,
        'etag_changed': new_etag != old_etag,
        'body_hash_changed': new_hash != old_hash,
        'old_index_count': len(old_ids),
        'new_index_count': len(new_ids),
        'existing_index_ids_preserved': old_ids == new_ids,
        'new_place_in_index': f'acessoja:{place.pk}' in new_ids,
        'new_place_discoverable': (
            discovery_status == 200
            and f'acessoja:{place.pk}' in [row['canonical_id'] for row in discovery['results']]
        ),
        'new_place_detail_status': detail_status,
    }
    print(json.dumps(result, sort_keys=True))
    if not all(result[key] for key in (
        'etag_changed', 'existing_index_ids_preserved', 'new_place_discoverable'
    )) or status != 200:
        raise SystemExit('Version-change scenario did not preserve the expected contract')


if __name__ == '__main__':
    main()
