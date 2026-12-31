"""Release must inherit strict deployment guarantees, not local behavior."""
import os
from unittest.mock import patch

import environ
import pytest
from django.core.exceptions import ImproperlyConfigured

from acessoja.security_settings import configure_security
from acessoja.test_secure_staging import configuration, stage_environment


def test_release_inherits_strict_policy(tmp_path):
    config = configuration(tmp_path)
    with patch.dict(os.environ, {**stage_environment(tmp_path), "APP_ENV": "release"}, clear=True):
        configure_security(config, environ.Env())
    assert config["APP_ENV"] == "release"
    assert config["SECURE_SSL_REDIRECT"] and config["SESSION_COOKIE_SECURE"]
    assert config["CSRF_COOKIE_SECURE"] and config["GEO_REQUIRE_SHARED_COORDINATION"]
    assert config["LOGGING"]["handlers"]["safe"]["delay"]


@pytest.mark.parametrize("setting,value", [
    ("DEBUG", True), ("SECRET_KEY", "weak"), ("ALLOWED_HOSTS", ["*"]),
])
def test_release_rejects_unsafe_base(tmp_path, setting, value):
    config = {**configuration(tmp_path), setting: value}
    with patch.dict(os.environ, {**stage_environment(tmp_path), "APP_ENV": "release"}, clear=True):
        with pytest.raises(ImproperlyConfigured):
            configure_security(config, environ.Env())
