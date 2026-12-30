"""Deployment guards must fail before invoking a build or distributing configuration."""
import json
import sys

import pytest

from scripts import release_build


def arguments(monkeypatch, tmp_path, config):
    path = tmp_path / "public.json"
    path.write_text(json.dumps(config))
    argv = ["release_build", "--flutter", "unused-flutter", "--config", str(path), "--target", "web"]
    monkeypatch.setattr(sys, "argv", argv)


def public_config():
    return {"APP_ENV": "release", "API_BASE_URL": "https://pilot.example.org",
            "PUBLIC_PLACE_ORIGIN": "https://pilot.example.org", "ROUTE_BASE_URL": "https://routing.example.org"}


@pytest.mark.parametrize("replacement", [
    {"SECRET_KEY": "synthetic-not-a-real-secret"},
    {"API_BASE_URL": "http://pilot.example.org"},
    {"API_BASE_URL": "https://pilot.example"},
    {"API_BASE_URL": "https://user:password@pilot.example.org"},
])
def test_bad_release_configuration_cannot_invoke_flutter(monkeypatch, tmp_path, replacement):
    arguments(monkeypatch, tmp_path, {**public_config(), **replacement})

    def forbidden(*args, **kwargs):
        pytest.fail("Flutter must not run for unsafe configuration")

    monkeypatch.setattr(release_build.subprocess, "check_output", forbidden)
    with pytest.raises(SystemExit) as error:
        release_build.main()
    assert error.value.code == 2


def test_wrong_flutter_cannot_build(monkeypatch, tmp_path):
    arguments(monkeypatch, tmp_path, public_config())
    monkeypatch.setattr(release_build.subprocess, "check_output", lambda *a, **k: '{"frameworkVersion":"0.0.0"}')
    with pytest.raises(SystemExit) as error:
        release_build.main()
    assert error.value.code == 2


def test_dirty_tree_cannot_be_released(monkeypatch, tmp_path):
    arguments(monkeypatch, tmp_path, public_config())
    pinned = json.loads((release_build.ROOT / "frontend/.fvmrc").read_text())["flutter"]
    responses = iter([json.dumps({"frameworkVersion": pinned}), "a" * 40, " M frontend/lib/config.dart"])
    monkeypatch.setattr(release_build.subprocess, "check_output", lambda *a, **k: next(responses))
    monkeypatch.setattr(release_build.subprocess, "run", lambda *a, **k: pytest.fail("Dirty release cannot build"))
    with pytest.raises(SystemExit) as error:
        release_build.main()
    assert error.value.code == 2


def test_offline_shell_identity_does_not_depend_on_release_manifest(monkeypatch, tmp_path):
    from scripts import prepare_offline_web
    monkeypatch.setattr(prepare_offline_web, "ROOT", tmp_path)
    (tmp_path / "main.dart.js").write_text("synthetic static app")
    (tmp_path / "index.html").write_text("synthetic shell")
    manifest = tmp_path / "release-manifest.json"
    manifest.write_text('{"version":"old"}')
    prepare_offline_web.prepare()
    first = (tmp_path / "offline_shell.js").read_text()
    manifest.write_text('{"version":"new"}')
    prepare_offline_web.prepare()
    assert (tmp_path / "offline_shell.js").read_text() == first
    assert "release-manifest.json" not in first
