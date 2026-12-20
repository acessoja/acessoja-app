"""Read-only HTTP probe for the isolated performance API."""
import hashlib
import json
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

BASE = "http://127.0.0.1:18081"
CASES = {
    "public_map_index": "/api/locais/indice-mapa/",
    "integrated_discovery": "/api/locais/descoberta/?categorias=restaurante",
}


def fetch(path, etag=None):
    headers = {"Accept": "application/json"}
    if etag:
        headers["If-None-Match"] = etag
    started = time.perf_counter()
    try:
        response = urlopen(Request(BASE + path, headers=headers), timeout=30)
    except HTTPError as error:
        response = error
    header_ms = (time.perf_counter() - started) * 1000
    body = response.read()
    total_ms = (time.perf_counter() - started) * 1000
    payload = json.loads(body) if body else None
    result = {
        "status": response.status,
        "header_ms": round(header_ms, 2),
        "total_ms": round(total_ms, 2),
        "transfer_bytes": len(body),
        "content_encoding": response.headers.get("Content-Encoding", "identity"),
        "etag": response.headers.get("ETag"),
        "body_sha256": hashlib.sha256(body).hexdigest() if body else None,
    }
    if isinstance(payload, dict):
        rows = payload.get("results")
        if isinstance(rows, list):
            result["results_len"] = len(rows)
            result["declared_count"] = payload.get("count")
            ids = [row.get("canonical_id") for row in rows if isinstance(row, dict)]
            result["canonical_ids_unique"] = len(ids) == len(set(ids)) and None not in ids
        result["schema_version"] = payload.get("schema_version")
        result["catalog_version"] = payload.get("catalog_version")
        result["complete"] = payload.get("complete")
        result["coverage"] = payload.get("coverage")
    return result


def main():
    for name, path in CASES.items():
        first = fetch(path)
        second = fetch(path)
        print(json.dumps({"endpoint": name, "first": first, "second": second}, sort_keys=True))
        if name == "public_map_index" and first["etag"]:
            conditional = fetch(path, first["etag"])
            print(json.dumps({"endpoint": name, "conditional": conditional}, sort_keys=True))


if __name__ == "__main__":
    main()
