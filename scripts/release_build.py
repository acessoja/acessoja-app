"""Pinned Flutter builds with public-only configuration and artifact provenance."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PUBLIC_KEYS = {"APP_ENV", "API_BASE_URL", "PUBLIC_PLACE_ORIGIN", "ROUTE_BASE_URL",
               "ROUTE_PROFILE", "STADIA_MAPS_ENABLED", "STADIA_API_KEY"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--flutter", required=True, help="Path to Flutter matching frontend/.fvmrc")
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--target", choices=["web", "apk"], required=True)
    args = parser.parse_args()
    config = json.loads(args.config.read_text(encoding="utf-8"))
    if set(config) - PUBLIC_KEYS or config.get("APP_ENV") not in {"local", "staging", "release"}:
        parser.error("Use only documented public configuration keys and an explicit environment.")
    from urllib.parse import urlsplit
    for key in ("API_BASE_URL", "PUBLIC_PLACE_ORIGIN", "ROUTE_BASE_URL"):
        if config["APP_ENV"] == "local" and not config.get(key):
            continue
        url = urlsplit(config.get(key, ""))
        schemes = {"http", "https"} if config["APP_ENV"] == "local" else {"https"}
        if (url.scheme not in schemes or not url.hostname or url.username or url.password
                or url.query or url.fragment or url.hostname.endswith(".example")):
            parser.error(f"Configure a public {key} without credentials; templates cannot be released.")
    flutter = str(Path(args.flutter).resolve())
    pinned = json.loads((ROOT / "frontend/.fvmrc").read_text())["flutter"]
    actual = json.loads(subprocess.check_output([flutter, "--version", "--machine"], text=True))
    if actual["frameworkVersion"] != pinned:
        parser.error(f"Flutter must be {pinned}; no automatic upgrade or fallback.")
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    diff = subprocess.check_output(["git", "status", "--porcelain", "--untracked-files=normal"],
                                   cwd=ROOT, text=True)
    if config["APP_ENV"] == "release" and diff.strip():
        parser.error("Release requires a clean reviewed commit; local/staging builds may be dirty.")
    version = re.search(r"^version:\s*(\S+)", (ROOT / "frontend/pubspec.yaml").read_text(), re.M)[1]
    name, number = version.split("+")
    frontend = ROOT / "frontend"
    subprocess.run([flutter, "pub", "get", "--enforce-lockfile"], cwd=frontend, check=True)
    defines = {**config, "APP_VERSION": version, "COMMIT_SHA": sha}
    command = [flutter, "build", args.target, "--release" if args.target == "web" else "--debug",
               f"--build-name={name}", f"--build-number={number}"]
    if args.target == "web":
        command.append("--no-web-resources-cdn")
    command += [f"--dart-define={key}={str(value).lower() if isinstance(value, bool) else value}"
                for key, value in defines.items()]
    build_env = dict(os.environ)
    public_host = urlsplit(config.get("PUBLIC_PLACE_ORIGIN", "")).hostname or "localhost"
    if args.target == "apk":
        build_env["ORG_GRADLE_PROJECT_publicPlaceHost"] = public_host
    subprocess.run(command, cwd=frontend, env=build_env, check=True)
    if args.target == "web":
        subprocess.run([sys.executable, str(ROOT / "scripts/prepare_offline_web.py")], cwd=ROOT, check=True)
    output = frontend / ("build/web" if args.target == "web" else "build/app/outputs/flutter-apk")
    files = sorted(p for p in output.rglob("*") if p.is_file() and p.name != "release-manifest.json")
    manifest = {"version": version, "commit": sha, "dirty": bool(diff.strip()),
                "environment": config["APP_ENV"], "target": args.target,
                "flutter": actual["frameworkVersion"], "flutter_revision": actual["frameworkRevision"],
                "apk_signing": "debug-test-only" if args.target == "apk" else None,
                "android_public_place_host": public_host if args.target == "apk" else None,
                "config_sha256": hashlib.sha256(args.config.read_bytes()).hexdigest(),
                "files": {str(p.relative_to(output)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}}
    (output / "release-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Build verified: {output}; version={version}; commit={sha}; dirty={bool(diff.strip())}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except subprocess.CalledProcessError as error:
        print(f"Build failed (exit {error.returncode}); no artifact completion confirmed.")
        raise SystemExit(error.returncode)
