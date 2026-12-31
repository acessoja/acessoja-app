"""Reusable deterministic regression smoke; not evidence of a published deployment."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
FLUTTER_CASES = {
    "authentication": ["auth_session_test.dart", "login_screen_test.dart"],
    "map_search_filters_details": ["map_cards_04_06_test.dart", "discovery_cards28_33_test.dart",
                                   "evo17_filters_test.dart", "catalog_card34_test.dart"],
    "favorites": ["favorites_integration_test.dart"],
    "reviews": ["evaluation_modal_test.dart", "evidence_cards_38_41_test.dart"],
    "routes_recovery": ["route_cards_07_08_test.dart", "map_recovery_test.dart"],
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--flutter", required=True)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    args.report = args.report.resolve()
    args.report.parent.mkdir(parents=True, exist_ok=True)
    results = []
    backend = [sys.executable, "-m", "pytest", "-q",
               "acessoja/test_secure_staging.py", "acessoja/test_release_configuration.py",
               "usuarios/test_integrated_auth.py", "locais/test_route_history.py"]
    commands = [("api_persistence_health_security", backend, ROOT)]
    commands += [(name, [args.flutter, "test", *[f"test/{p}" for p in cases]], ROOT / "frontend")
                 for name, cases in FLUTTER_CASES.items()]
    for name, command, cwd in commands:
        log = args.report.parent / f"smoke-{name}.log"
        with log.open("w", encoding="utf-8") as output:
            result = subprocess.run(command, cwd=cwd, stdout=output, stderr=subprocess.STDOUT)
        results.append({"flow": name, "command": command, "exit_code": result.returncode,
                        "status": "PASSOU" if result.returncode == 0 else "FALHOU", "log": log.name})
    report = {"utc": datetime.now(timezone.utc).isoformat(),
              "scope": "local mocked/unit/widget regression, not live end-to-end", "results": results}
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return int(any(item["exit_code"] for item in results))


if __name__ == "__main__":
    raise SystemExit(main())
