"""Read-only functional HTTP smoke with synthetic session login; no provider requests or content writes."""
import argparse
from datetime import datetime, timezone
import ipaddress
import json
import os
from pathlib import Path
from urllib.parse import urlsplit

import requests


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-url", required=True)
    parser.add_argument("--local-id", type=int, required=True, help="Existing synthetic fixture place")
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--allow-local-http", action="store_true")
    args = parser.parse_args()
    base = args.base_url.rstrip("/")
    url = urlsplit(base)
    try:
        loopback = url.hostname == "localhost" or ipaddress.ip_address(url.hostname).is_loopback
    except ValueError:
        loopback = False
    if (url.username or url.password or url.path or url.query or url.fragment or not url.hostname
            or not (url.scheme == "https" or (args.allow_local_http and loopback and url.scheme == "http"))):
        parser.error("Use an HTTPS origin, or explicitly allowed loopback HTTP; never URL credentials.")
    username, password = os.environ.get("SMOKE_USERNAME"), os.environ.get("SMOKE_PASSWORD")
    if not username or not password or args.local_id <= 0:
        parser.error("Set synthetic SMOKE_USERNAME/SMOKE_PASSWORD privately and a valid fixture ID.")
    results = []
    with requests.Session() as session:
        session.headers["Origin"] = base

        def request(name, path, method="GET", expected=200, **kwargs):
            try:
                response = session.request(method, base + path, timeout=(3, 15), allow_redirects=False, **kwargs)
                passed = response.status_code == expected
                # Never persist bodies, cookies, request headers, credentials or exception text.
                results.append({"flow": name, "status": response.status_code,
                                "result": "PASSOU" if passed else "FALHOU"})
                if not passed:
                    raise ValueError("Unexpected HTTP status")
                return response
            except requests.RequestException:
                results.append({"flow": name, "status": 0, "result": "FALHOU"})
                raise ValueError("HTTP request failed") from None

        try:
            for name, path in [("live", "/health/live/"), ("ready", "/health/ready/")]:
                response = request(name, path)
                if response.json() != {"status": "ok"}:
                    results[-1]["result"] = "FALHOU"
                    raise ValueError("Unhealthy response")
            csrf = request("csrf_bootstrap", "/auth/session/login/").json()["csrfToken"]
            login = request("authentication", "/auth/session/login/", "POST",
                            json={"nome": username, "password": password}, headers={"X-CSRFToken": csrf})
            csrf = login.json()["csrfToken"]
            request("session_persistence", "/auth/session/me/")
            for name, path in [
                ("map_index", "/api/locais/indice-mapa/"),
                ("search", "/api/locais/?search=evo10"),
                ("filter_catalog", "/api/locais/categorias/"),
                ("details", f"/api/locais/{args.local_id}/"),
                ("favorites", "/api/favoritos/"),
                ("reviews", f"/api/avaliacoes/modal-avaliacoes/recursos/?local_id={args.local_id}"),
                ("route_history", "/api/route-history/"),
            ]:
                response = request(name, path)
                if not isinstance(response.json(), (dict, list)):
                    results[-1]["result"] = "FALHOU"
                    raise ValueError("Invalid API response")
            request("logout", "/auth/session/logout/", "POST", expected=204, headers={"X-CSRFToken": csrf})
        except (ValueError, KeyError, TypeError):
            if not results or results[-1]["result"] != "FALHOU":
                results.append({"flow": "response_contract", "status": 0, "result": "FALHOU"})
    report = {"utc": datetime.now(timezone.utc).isoformat(),
              "scope": "HTTP API smoke; no UI, OSRM calculation, content writes or volume restore", "results": results}
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return int(any(row["result"] != "PASSOU" for row in results))


if __name__ == "__main__":
    raise SystemExit(main())
