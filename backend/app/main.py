from fastapi import FastAPI
from sqlalchemy import text

from app.db import engine
from app.push import push_enabled
from app.routers import alerts, auth, blood, contacts, tracking, users

app = FastAPI(title="SafeHer API", version="1.0.0")

app.include_router(auth.router)
app.include_router(users.router)
app.include_router(contacts.router)
app.include_router(alerts.router)
app.include_router(tracking.router)
app.include_router(blood.router)


@app.get("/health", tags=["health"])
def health():
    with engine.connect() as conn:
        conn.execute(text("select 1"))
    return {"status": "ok", "push_enabled": push_enabled()}
