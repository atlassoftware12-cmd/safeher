from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.config import get_settings
from app.deps import DB
from app.models import RefreshToken, User
from app.schemas import LoginIn, RefreshIn, RegisterIn, TokenPair
from app.security import (
    create_access_token,
    hash_password,
    new_opaque_token,
    sha256,
    verify_password,
)

router = APIRouter(prefix="/auth", tags=["auth"])

# Verifying against a real hash when the phone is unknown keeps login timing the
# same, so the endpoint doesn't reveal which numbers are registered.
_DUMMY_HASH = hash_password("timing-equaliser")


def _issue_tokens(db: Session, user: User) -> TokenPair:
    refresh = new_opaque_token()
    db.add(RefreshToken(
        user_id=user.id,
        token_hash=sha256(refresh),
        expires_at=datetime.now(UTC) + timedelta(days=get_settings().refresh_token_days),
    ))
    db.commit()
    return TokenPair(access_token=create_access_token(user.id), refresh_token=refresh)


@router.post("/register", response_model=TokenPair, status_code=status.HTTP_201_CREATED)
def register(body: RegisterIn, db: DB):
    user = User(
        full_name=body.full_name,
        phone=body.phone,
        email=body.email.lower() if body.email else None,
        country=body.country,
        district=body.district,
        password_hash=hash_password(body.password),
    )
    db.add(user)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "An account with this phone or email already exists")
    return _issue_tokens(db, user)


@router.post("/login", response_model=TokenPair)
def login(body: LoginIn, db: DB):
    user = db.scalar(select(User).where(User.phone == body.phone))
    ok = verify_password(body.password, user.password_hash if user else _DUMMY_HASH)
    if not user or not ok:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Phone number or password is incorrect")
    return _issue_tokens(db, user)


@router.post("/refresh", response_model=TokenPair)
def refresh(body: RefreshIn, db: DB):
    """Rotates the refresh token. Reusing an already-rotated token signs out every
    device of that user, since it means the token was stolen."""
    row = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == sha256(body.refresh_token)))
    now = datetime.now(UTC)
    if row is None or row.expires_at <= now:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Session expired, please sign in again")
    if row.revoked_at is not None:
        db.execute(
            update(RefreshToken)
            .where(RefreshToken.user_id == row.user_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        db.commit()
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Session expired, please sign in again")
    row.revoked_at = now
    user = db.get(User, row.user_id)
    return _issue_tokens(db, user)


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(body: RefreshIn, db: DB):
    row = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == sha256(body.refresh_token)))
    if row and row.revoked_at is None:
        row.revoked_at = datetime.now(UTC)
        db.commit()
