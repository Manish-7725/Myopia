# This makes the Celery app available when Celery is installed, while keeping
# plain Django commands usable in environments that don't run workers.
try:
    from .config.celery import app as celery_app
except ModuleNotFoundError as exc:
    if exc.name != "celery":
        raise
    celery_app = None

__all__ = ("celery_app",)
