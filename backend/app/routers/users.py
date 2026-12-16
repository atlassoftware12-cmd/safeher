from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Header, HTTPException, status
from sqlalchemy import delete, select
from sqlalchemy.exc import IntegrityError

from app.deps import DB, CurrentUser
from app.models import DeviceToken, SosKey
from app.security import new_opaque_token, sha256
from app.places import check_district
from app.schemas import DeviceTokenIn, UserOut, UserUpdate

router = APIRouter(prefix="/me", tags=["me"])


@router.get("", response_model=UserOut)
def me(user: CurrentUser):
    return user


@router.patch("", response_model=UserOut)
def update_me(body: UserUpdate, user: CurrentUser, db: DB):
    if body.full_name is not None:
        user.full_name = body.full_name
    if "email" in body.model_fields_set:
        user.email = body.email.lower() if body.email else None
    if "blood_group" in body.model_fields_set:
        user.blood_group = body.blood_group
    if body.blood_donor is not None:
        user.blood_donor = body.blood_donor
    if body.country is not None or "district" in body.model_fields_set:
        country = body.country or user.country
        if "district" in body.model_fields_set:
            district = body.district
        else:
            district = user.district if country == user.country else None  # moved: old district no longer applies
        try:
            user.district = check_district(country, district)
        except ValueError as e:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, str(e))
        user.country = country
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "That email is already in use")
    return user


@router.put("/device-token", status_code=status.HTTP_204_NO_CONTENT)
def register_device(body: DeviceTokenIn, user: CurrentUser, db: DB):
    """Called after login and whenever FCM rotates the token. A token belongs to one
    phone, so if someone else signs in on that phone it moves to them."""
    row = db.scalar(select(DeviceToken).where(DeviceToken.token == body.token))
    if row is None:
        db.add(DeviceToken(user_id=user.id, token=body.token))
    else:
        row.user_id = user.id
    db.commit()


@router.delete("/device-token", status_code=status.HTTP_204_NO_CONTENT)
def unregister_device(body: DeviceTokenIn, user: CurrentUser, db: DB):
    db.execute(delete(DeviceToken).where(DeviceToken.token == body.token, DeviceToken.user_id == user.id))
    db.commit()


@router.post("/sos-key", status_code=status.HTTP_201_CREATED)
def create_sos_key(user: CurrentUser, db: DB):
    """A key for this phone's background service, so an SOS sent with the app closed can
    still create the live-tracking alert and upload audio. Shown once; stored hashed."""
    key = new_opaque_token()
    db.add(SosKey(user_id=user.id, key_hash=sha256(key)))
    db.commit()
    return {"key": key}


@router.delete("/sos-key", status_code=status.HTTP_204_NO_CONTENT)
def revoke_sos_key(db: DB, x_sos_key: Annotated[str, Header()]):
    """Sign-out on the phone: holding the key is enough to revoke it."""
    row = db.scalar(select(SosKey).where(SosKey.key_hash == sha256(x_sos_key)))
    if row and row.revoked_at is None:
        row.revoked_at = datetime.now(UTC)
        db.commit()
