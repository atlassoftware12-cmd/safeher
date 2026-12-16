import uuid

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.config import get_settings
from app.deps import DB, CurrentUser
from app.models import TrustedContact, User
from app.schemas import ContactIn, ContactOut

router = APIRouter(prefix="/contacts", tags=["contacts"])


def _out(db, contacts: list[TrustedContact]) -> list[ContactOut]:
    phones = {c.phone for c in contacts}
    users = set(db.scalars(select(User.phone).where(User.phone.in_(phones)))) if phones else set()
    return [ContactOut.model_validate(c).model_copy(update={"is_safeher_user": c.phone in users}) for c in contacts]


def _get_own(db, user: User, contact_id: uuid.UUID) -> TrustedContact:
    c = db.get(TrustedContact, contact_id)
    if c is None or c.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Contact not found")
    return c


def _check_not_self(user: User, phone: str):
    if phone == user.phone:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "You can't add your own number")


@router.get("", response_model=list[ContactOut])
def list_contacts(user: CurrentUser, db: DB):
    return _out(db, user.contacts)


@router.post("", response_model=ContactOut, status_code=status.HTTP_201_CREATED)
def add_contact(body: ContactIn, user: CurrentUser, db: DB):
    limit = get_settings().max_contacts
    if len(user.contacts) >= limit:
        raise HTTPException(status.HTTP_409_CONFLICT, f"You can have up to {limit} trusted contacts")
    _check_not_self(user, body.phone)
    c = TrustedContact(user_id=user.id, name=body.name, phone=body.phone, relation=body.relation or None)
    db.add(c)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "This number is already a trusted contact")
    return _out(db, [c])[0]


@router.put("/{contact_id}", response_model=ContactOut)
def update_contact(contact_id: uuid.UUID, body: ContactIn, user: CurrentUser, db: DB):
    c = _get_own(db, user, contact_id)
    _check_not_self(user, body.phone)
    c.name, c.phone, c.relation = body.name, body.phone, body.relation or None
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "This number is already a trusted contact")
    return _out(db, [c])[0]


@router.delete("/{contact_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_contact(contact_id: uuid.UUID, user: CurrentUser, db: DB):
    db.delete(_get_own(db, user, contact_id))
    db.commit()
