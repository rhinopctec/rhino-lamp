# syntax=docker/dockerfile:1
# Python 3.14 + FastAPI service for Rhino LAMP. Build context is the repo root.
FROM python:3.14-slim-trixie

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /srv
COPY bin/python/requirements.txt /srv/requirements.txt
RUN pip install -r /srv/requirements.txt \
 && useradd --system --uid 1000 --home /srv app

COPY --chown=app:app app /srv/app
USER 1000:1000
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=4).status == 200 else 1)"

# APP_RELOAD=1 enables auto-reload for development (single worker)
CMD ["sh", "-c", "if [ -n \"$APP_RELOAD\" ]; then set -- --reload; else set -- --workers \"${APP_WORKERS:-2}\"; fi; exec uvicorn app.main:app --host 0.0.0.0 --port 8000 --proxy-headers --forwarded-allow-ips='*' --root-path \"${APP_ROOT_PATH:-/api}\" \"$@\""]
