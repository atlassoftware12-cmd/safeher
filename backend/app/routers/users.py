from fastapi import APIRouter, HTTPException, status
from sqlalchemy import delete, select
from sqlalchemy.exc import IntegrityError

from app.deps import DB, CurrentUser
from app.models import DeviceToken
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
