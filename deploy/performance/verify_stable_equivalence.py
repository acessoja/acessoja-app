"""Compare old and copy-on-write normalizers on identical isolated DB responses."""
import json
import os
import sys
from unittest.mock import patch

sys.path.insert(0, '/app')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'acessoja.settings')

import django  # noqa: E402
django.setup()

from django.db import connection  # noqa: E402
from django.test import Client  # noqa: E402
import locais.discovery_integrated as discovery  # noqa: E402
from locais.models import Local  # noqa: E402


def legacy_stable(value):
    if isinstance(value, dict):
        return {key: legacy_stable(item) for key, item in value.items() if key != 'evaluated_at'}
    if isinstance(value, (list, tuple)):
        return [legacy_stable(item) for item in value]
    return value


def without_cursor_tokens(payload):
    return {key: value for key, value in payload.items() if key not in {'next', 'previous'}}


def main():
    if connection.vendor != 'postgresql' or connection.settings_dict['NAME'] != 'acessoja_performance':
        raise SystemExit('Refusing to run outside the isolated PostgreSQL database')
    if Local.objects.count() != 10001:
        raise SystemExit('Dataset count changed; expected frozen 10001')
    client = Client(HTTP_HOST='127.0.0.1', HTTP_ACCEPT='application/json')
    with patch.object(discovery, 'stable', legacy_stable):
        old = client.get('/api/locais/descoberta/?categorias=restaurante').json()
    new = client.get('/api/locais/descoberta/?categorias=restaurante').json()
    old_ids = [row.get('canonical_id') for row in old['results']]
    new_ids = [row.get('canonical_id') for row in new['results']]
    result = {
        'dataset_count': Local.objects.count(),
        'same_version': old['version'] == new['version'],
        'same_count': old['count'] == new['count'],
        'same_ordered_ids': old_ids == new_ids,
        'same_response_except_cursor_tokens': (
            without_cursor_tokens(old) == without_cursor_tokens(new)
        ),
        'results_per_page': len(new['results']),
    }
    print(json.dumps(result, sort_keys=True))
    preserved = ('same_version', 'same_count', 'same_ordered_ids', 'same_response_except_cursor_tokens')
    if not all(result[key] for key in preserved):
        raise SystemExit('Normalizer changed the discovery response')


if __name__ == '__main__':
    main()
