import os
from functools import lru_cache


from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://localhost/safeher"
    jwt_secret: str
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 30
    refresh_token_days: int = 60

    # Base URL that contacts' phones can open (goes into SMS tracking links).
    # Render sets RENDER_EXTERNAL_URL (https://<service>.onrender.com) automatically.
    public_base_url: str = os.environ.get("RENDER_EXTERNAL_URL", "http://localhost:8000")
    default_phone_region: str = "NP"
    firebase_credentials_file: str | None = None

    max_contacts: int = 5
    share_max_minutes: int = 240

    @field_validator("database_url")
    @classmethod
    def _psycopg_driver(cls, v: str) -> str:
        # Hosts hand out postgres:// or postgresql:// URLs; SQLAlchemy needs the driver named.
        for prefix in ("postgres://", "postgresql://"):
            if v.startswith(prefix):
                return "postgresql+psycopg://" + v[len(prefix):]
        return v


@lru_cache
def get_settings() -> Settings:
    return Settings()
