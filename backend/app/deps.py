from typing import Annotated

from fastapi import Depends, Header, HTTPException, status
from sqlalchemy import select
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import SosKey, User
from app.security import decode_access_token, sha256

_bearer = HTTPBearer(auto_error=False)

DB = Annotated[Session, Depends(get_db)]


def get_current_user(
    db: DB, creds: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)]
) -> User:
    unauthorized = HTTPException(
        status.HTTP_401_UNAUTHORIZED, "Not signed in", headers={"WWW-Authenticate": "Bearer"}
    )
    if creds is None:
        raise unauthorized
    user_id = decode_access_token(creds.credentials)
    user = db.get(User, user_id) if user_id else None
    if user is None:
        raise unauthorized
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


def get_sos_user(
    db: DB,
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
    x_sos_key: Annotated[str | None, Header()] = None,
) -> User:
    """The signed-in app, or the phone's background service with its SOS key. Only for
    the SOS endpoints; `user.via_sos_key` says which, so the caller can narrow it."""
    if x_sos_key:
        row = db.scalar(select(SosKey).where(SosKey.key_hash == sha256(x_sos_key), SosKey.revoked_at.is_(None)))
        if row is None:
            raise HTTPException(status.HTTP_401_UNAUTHORIZED, "SOS key is not valid")
        user = db.get(User, row.user_id)
        user.via_sos_key = True
        return user
    user = get_current_user(db, creds)
    user.via_sos_key = False
    return user


SosUser = Annotated[User, Depends(get_sos_user)]
