"""Compare two discovery responses by JSON path without printing place values."""
import collections
import hashlib
import json
from urllib.parse import urlsplit, parse_qs
from urllib.request import Request, urlopen

URL = 'http://127.0.0.1:18081/api/locais/descoberta/?categorias=restaurante'


def fetch():
    with urlopen(Request(URL, headers={'Accept': 'application/json'}), timeout=30) as response:
        body = response.read()
        return json.loads(body), hashlib.sha256(body).hexdigest(), len(body)


def compare(left, right, path, changes):
    if type(left) is not type(right):
        changes[path or '$'] += 1
    elif isinstance(left, dict):
        for key in sorted(left.keys() | right.keys()):
            child = f'{path}.{key}' if path else key
            if key not in left or key not in right:
                changes[child] += 1
            else:
                compare(left[key], right[key], child, changes)
    elif isinstance(left, list):
        if len(left) != len(right):
            changes[path + '.length'] += 1
        for index, (a, b) in enumerate(zip(left, right)):
            compare(a, b, f'{path}[{index}]', changes)
    elif left != right:
        changes[path or '$'] += 1


def main():
    first, first_hash, first_bytes = fetch()
    second, second_hash, second_bytes = fetch()
    differences = collections.Counter()
    compare(first, second, '', differences)

    def cursor_parts(page):
        next_url = page.get('next') or ''
        token = parse_qs(urlsplit(next_url).query).get('cursor', [''])[0]
        return token.split(':')
    first_cursor, second_cursor = cursor_parts(first), cursor_parts(second)
    print(json.dumps({
        'first_sha256': first_hash,
        'second_sha256': second_hash,
        'bytes': [first_bytes, second_bytes],
        'count': [first.get('count'), second.get('count')],
        'result_ids_equal': [row.get('canonical_id') for row in first.get('results', [])] ==
                            [row.get('canonical_id') for row in second.get('results', [])],
        'changed_paths': dict(differences),
        'cursor_claims_same': bool(first_cursor and second_cursor and first_cursor[0] == second_cursor[0]),
        'cursor_timestamp_same': bool(
            len(first_cursor) > 1 and len(second_cursor) > 1 and first_cursor[1] == second_cursor[1]
        ),
        'cursor_signature_same': bool(
            len(first_cursor) > 2 and len(second_cursor) > 2 and first_cursor[2] == second_cursor[2]
        ),
    }, sort_keys=True))


if __name__ == '__main__':
    main()
