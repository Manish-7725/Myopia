FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

# Needed by OpenCV (headless) on Debian slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

# Install Python dependencies first for better layer caching
COPY requirements.txt .
RUN pip install --upgrade pip && pip install -r requirements.txt

# Copy project code (includes frontend/ and ONNX models; excludes secrets via .dockerignore)
COPY . .

# Collect static files without baking real secrets or opening audit.log
RUN DEBUG=False SECRET_KEY=build-only DB_NAME=build-only \
    python manage.py collectstatic --noinput

# Run as a non-root user; keep code/models/staticfiles root-owned (read-only) and only media writable
RUN adduser --disabled-password --gecos "" appuser \
    && mkdir -p /app/backend/media/exports/ml_ready \
    && chown -R appuser:appuser /app/backend/media
USER appuser

EXPOSE 8080

# Cloud Run / Docker Compose entrypoint: optional RUN_MIGRATIONS_ON_STARTUP=true runs
# schema migrations and idempotent superuser bootstrap (when configured) before gunicorn takes PID 1.
CMD if [ "${RUN_MIGRATIONS_ON_STARTUP:-false}" = "true" ]; then \
        python manage.py migrate --noinput && \
        python manage.py ensure_superuser --if-configured; \
    fi \
    && exec gunicorn backend.config.wsgi:application \
        --bind 0.0.0.0:${PORT:-8080} \
        --workers 1 \
        --threads 4 \
        --timeout 120
