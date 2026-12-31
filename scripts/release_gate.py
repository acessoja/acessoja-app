"""Record real Quality Gate outcomes without publishing or changing shared databases."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--area", choices=["backend", "frontend", "deployment"], required=True)
    parser.add_argument("--flutter")
    parser.add_argument("--output", type=Path, default=ROOT / "reports/evo10")
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, APP_ENV="local", DEBUG="True", SECRET_KEY=secrets.token_urlsafe(64),
               DATABASE_URL="sqlite:///" + str(args.output / "validation.sqlite3"),
               DJANGO_SETTINGS_MODULE="acessoja.settings")
    py = sys.executable
    cwd = ROOT
    if args.area == "backend":
        commands = [
            ("pip-check", [py, "-m", "pip", "check"]),
            ("flake8", [py, "-m", "flake8", "."]),
            ("django-check", [py, "manage.py", "check"]),
            ("migration-drift", [py, "manage.py", "makemigrations", "--check", "--dry-run"]),
            ("openapi", [py, "manage.py", "spectacular", "--fail-on-warn", "--file",
                         str(args.output / "openapi.yaml")]),
            ("migrate", [py, "manage.py", "migrate", "--noinput"]),
            ("migration-check", [py, "manage.py", "migrate", "--check"]),
            ("pytest", [py, "-m", "pytest", "--cov=.", "--cov-report=term-missing", "--cov-fail-under=80",
                        "--junitxml=" + str(args.output / "backend.xml"), "-q"]),
        ]
    elif args.area == "deployment":
        # Configuration-only fixture: no claim of live PostgreSQL/Redis/SMTP health.
        env.update(APP_ENV="release", DEBUG="False", DJANGO_SETTINGS_MODULE="acessoja.settings_release",
                   APP_VERSION="1.0.0+1", COMMIT_SHA=subprocess.check_output(
                       ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
                   DATABASE_URL="postgresql://fixture:fixture@127.0.0.1:5432/fixture",
                   CACHE_URL="rediscache://127.0.0.1:6379/15", ALLOWED_HOSTS="release.example.test",
                   FRONTEND_PUBLIC_ORIGIN="https://release.example.test",
                   CORS_ALLOWED_ORIGINS="https://release.example.test",
                   CSRF_TRUSTED_ORIGINS="https://release.example.test",
                   EMAIL_HOST="smtp.example.test", EMAIL_USE_TLS="True", EMAIL_USE_SSL="False",
                   DEFAULT_FROM_EMAIL="no-reply@example.test", TRUSTED_PROXY_CIDRS="10.85.0.10/32",
                   DELETION_JOURNAL_DIR="/var/lib/acessoja/deletions", SECURE_LOG_DIR="/var/log/acessoja",
                   PRIVACY_CONTACT_EMAIL="privacy@example.test")
        commands = [("release-check-deploy", [py, "manage.py", "check", "--deploy"])]
    else:
        if not args.flutter:
            parser.error("--flutter is required")
        cwd = ROOT / "frontend"
        flutter = args.flutter
        commands = [
            ("flutter-pub", [flutter, "pub", "get", "--enforce-lockfile"]),
            ("flutter-analyze", [flutter, "analyze"]),
            ("flutter-test", [flutter, "test"]),
            ("flutter-chrome", [flutter, "test", "--platform", "chrome", "test/auth_web_csrf_test.dart"]),
            ("flutter-web", [py, str(ROOT / "scripts/release_build.py"), "--flutter", flutter,
                             "--config", str(cwd / "config/local.json"), "--target", "web"]),
            ("flutter-apk", [py, str(ROOT / "scripts/release_build.py"), "--flutter", flutter,
                             "--config", str(cwd / "config/local.android.json"), "--target", "apk"]),
        ]
    results = []
    for name, command in commands:
        print(f"Running {name}", flush=True)
        with (args.output / f"{name}.log").open("w", encoding="utf-8") as log:
            try:
                result = subprocess.run(command, cwd=cwd, env=env, stdout=log, stderr=subprocess.STDOUT)
                code = result.returncode
            except OSError as error:
                log.write(type(error).__name__ + ": executable unavailable")
                code = 127
        results.append({"name": name, "command": command, "exit_code": code,
                        "status": "PASSOU" if code == 0 else "FALHOU", "log": f"{name}.log"})
        report = {"utc": datetime.now(timezone.utc).isoformat(), "area": args.area,
                  "deployment_fixture_only": args.area == "deployment", "results": results}
        (args.output / f"{args.area}.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"{name}: {code}", flush=True)
    return int(any(row["exit_code"] for row in results))


if __name__ == "__main__":
    raise SystemExit(main())
