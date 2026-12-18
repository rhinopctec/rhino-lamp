"""Rhino LAMP sample API. Served at /api/ through Apache; docs at /api/docs.

Replace this with your own application. It shows how to reach every service in the stack.
"""
import time
from contextlib import asynccontextmanager

import redis
from fastapi import FastAPI
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy import create_engine, text


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")
    app_env: str = "production"
    mysql_url: str = ""
    postgres_url: str = ""
    redis_url: str = ""


settings = Settings()
engines = {}


@asynccontextmanager
async def lifespan(app: FastAPI):
    if settings.mysql_url:
        engines["mysql"] = create_engine(settings.mysql_url, pool_pre_ping=True, pool_recycle=1800)
    if settings.postgres_url:
        engines["postgres"] = create_engine(settings.postgres_url, pool_pre_ping=True)
    yield
    for e in engines.values():
        e.dispose()


# Interactive docs only outside production (set APP_ENV=development in .env)
_docs = settings.app_env != "production"
app = FastAPI(title="Rhino LAMP API", version="1.0.0", lifespan=lifespan,
              docs_url="/docs" if _docs else None, redoc_url=None, openapi_url="/openapi.json" if _docs else None)


def _timed(fn):
    start = time.perf_counter()
    try:
        detail = fn()
        return {"ok": True, "ms": round((time.perf_counter() - start) * 1000, 1), "detail": detail}
    except Exception as exc:  # report, don't crash the status page
        return {"ok": False, "error": type(exc).__name__, "detail": str(exc)[:200]}


@app.get("/health")
def health():
    """Liveness check used by the container healthcheck."""
    return {"status": "ok"}


@app.get("/status")
def status():
    """Connectivity check for every backing service."""
    out = {}
    for name, eng in engines.items():
        def q(eng=eng):
            with eng.connect() as c:
                return c.execute(text("SELECT version()")).scalar()
        out[name] = _timed(q)
    if settings.redis_url:
        out["redis"] = _timed(lambda: redis.Redis.from_url(settings.redis_url, socket_timeout=3).info("server")["redis_version"])
    return {"service": "rhino-lamp-api", "env": settings.app_env, "checks": out}
