"""Performance-lab Gunicorn settings using the local Django logging handlers."""
import os

bind = "0.0.0.0:8000"
workers = 2
threads = 1
timeout = 90
accesslog = None
errorlog = "-"
capture_output = False
forwarded_allow_ips = ""
preload_app = False


def post_fork(server, worker):
    import django
    from django.conf import settings
    from logging.config import dictConfig

    os.environ.setdefault("DJANGO_SETTINGS_MODULE", "acessoja.settings")
    django.setup()
    logging_config = settings.LOGGING.copy()
    logging_config["loggers"] = {
        **logging_config["loggers"],
        "gunicorn.error": {
            "handlers": ["coordinate_safe_console"],
            "level": "INFO",
            "propagate": False,
        },
    }
    dictConfig(logging_config)
