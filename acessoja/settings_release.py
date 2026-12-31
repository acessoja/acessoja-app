"""Release uses the existing fail-closed staging security policy, without local .env."""
import os
from django.core.exceptions import ImproperlyConfigured

os.environ.setdefault("APP_ENV", "release")
os.umask(0o077)
from .settings import *  # noqa: F401,F403,E402

if APP_ENV != "release":  # noqa: F405
    raise ImproperlyConfigured("APP_ENV must be release for settings_release.")

import re  # noqa: E402

if not re.fullmatch(r"[0-9a-f]{40}", COMMIT_SHA):  # noqa: F405
    raise ImproperlyConfigured("Release requires a full COMMIT_SHA.")
if not re.fullmatch(r"\d+\.\d+\.\d+\+\d+", APP_VERSION):  # noqa: F405
    raise ImproperlyConfigured("Release requires APP_VERSION in x.y.z+build format.")
