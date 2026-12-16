import os

os.environ["DATABASE_URL"] = os.environ.get("TEST_DATABASE_URL", "postgresql+psycopg://localhost/safeher_test")
os.environ["JWT_SECRET"] = "test-secret-" + "x" * 40
os.environ["PUBLIC_BASE_URL"] = "https://safeher.test"
os.environ["FIREBASE_CREDENTIALS_FILE"] = ""

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app.db import Base, engine  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture(scope="session", autouse=True)
def schema():
    Base.metadata.drop_all(engine)
    Base.metadata.create_all(engine)
    yield
    Base.metadata.drop_all(engine)


@pytest.fixture(autouse=True)
def clean():
    yield
    with engine.begin() as c:
        c.execute(text("TRUNCATE " + ", ".join(t.name for t in Base.metadata.sorted_tables) + " CASCADE"))


@pytest.fixture
def client():
    return TestClient(app)


def register(client, phone="9841000001", name="Sita Sharma", password="correct-horse"):
    r = client.post("/auth/register", json={"full_name": name, "phone": phone, "password": password})
    assert r.status_code == 201, r.text
    return r.json()


def auth(tokens):
    return {"Authorization": f"Bearer {tokens['access_token']}"}
