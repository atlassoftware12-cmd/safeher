"""Blood requests and donor offers.

Privacy: every signed-in user can see open requests, but only blood group, units,
hospital, district, urgency, dates, a note and a location rounded to ~1 km. The
requester's name and phone go to a donor only after she accepts that donor's offer,
and the donor's name and phone go to her at the same moment.
"""
import uuid
from datetime import UTC, datetime, time, timedelta

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import func, select
from sqlalchemy.orm import Session, selectinload

from app.deps import DB, CurrentUser, SosUser
from app.models import BloodOffer, BloodRequest, User
from app.schemas import (
    BloodCloseIn,
    BloodInbox,
    BloodOfferOut,
    BloodRequestIn,
    BloodRequestOut,
    MyBloodRequestOut,
)

router = APIRouter(prefix="/blood", tags=["blood"])

MAX_OPEN = 3
DEFAULT_DAYS = 7
MAX_DAYS_AHEAD = 60  # "the doctor says she needs blood this month"

# Who can give red cells to whom: recipient -> compatible donors.
DONORS_FOR = {
    "O-": {"O-"},
    "O+": {"O+", "O-"},
    "A-": {"A-", "O-"},
    "A+": {"A+", "A-", "O+", "O-"},
    "B-": {"B-", "O-"},
    "B+": {"B+", "B-", "O+", "O-"},
    "AB-": {"AB-", "A-", "B-", "O-"},
    "AB+": {"AB+", "AB-", "A+", "A-", "B+", "B-", "O+", "O-"},
}
RECIPIENTS_OF = {d: {r for r, ds in DONORS_FOR.items() if d in ds} for d in DONORS_FOR}

_URGENCY_ORDER = {"critical": 0, "urgent": 1, "normal": 2}


def _first_name(u: User) -> str:
    return u.full_name.split()[0] if u.full_name.strip() else "SafeHer user"


def _rounded(x: float | None) -> float | None:
    return None if x is None else round(x, 2)


def _out(r: BloodRequest, me: User) -> BloodRequestOut:
    mine = r.user_id == me.id
    offer = next((o for o in r.offers if o.donor_id == me.id), None)
    accepted = offer is not None and offer.status == "accepted"
    return BloodRequestOut(
        id=r.id, blood_group=r.blood_group, units=r.units, hospital=r.hospital, district=r.district,
        lat=_rounded(r.lat), lng=_rounded(r.lng), urgency=r.urgency, needed_by=r.needed_by, note=r.note,
        status=r.status, created_at=r.created_at, expires_at=r.expires_at,
        offers=sum(1 for o in r.offers if o.status in ("pending", "accepted")),
        mine=mine,
        can_donate=not mine and me.blood_group is not None and me.blood_group in DONORS_FOR[r.blood_group],
        my_offer=offer.status if offer else None,
        contact_name=_first_name(r.user) if accepted else None,
        contact_phone=r.contact_phone if accepted else None,
    )


def _offer_out(o: BloodOffer) -> BloodOfferOut:
    accepted = o.status == "accepted"
    return BloodOfferOut(
        id=o.id, request_id=o.request_id, request_group=o.request.blood_group,
        donor_group=o.donor_group, status=o.status, created_at=o.created_at,
        donor_name=o.donor.full_name if accepted else None,
        donor_phone=o.donor.phone if accepted else None,
    )


def _mine_out(r: BloodRequest, me: User) -> MyBloodRequestOut:
    return MyBloodRequestOut(
        **_out(r, me).model_dump(),
        offer_list=[_offer_out(o) for o in r.offers if o.status != "withdrawn"],
    )


def _open_filter(now: datetime):
    return (BloodRequest.status == "open", BloodRequest.expires_at > now)


def _get(db: Session, request_id: uuid.UUID) -> BloodRequest:
    r = db.get(BloodRequest, request_id)
    if r is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Request not found")
    return r


def _sorted(rows: list[BloodRequest]) -> list[BloodRequest]:
    return sorted(rows, key=lambda r: (_URGENCY_ORDER[r.urgency], -r.created_at.timestamp()))


@router.post("/requests", response_model=MyBloodRequestOut, status_code=status.HTTP_201_CREATED)
def create_request(body: BloodRequestIn, user: CurrentUser, db: DB):
    now = datetime.now(UTC)
    open_count = db.scalar(
        select(func.count()).select_from(BloodRequest).where(BloodRequest.user_id == user.id, *_open_filter(now))
    )
    if open_count >= MAX_OPEN:
        raise HTTPException(status.HTTP_409_CONFLICT, f"You can have {MAX_OPEN} open requests. Close one first.")
    if body.needed_by is not None:
        if body.needed_by < now.date():
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "The date has already passed")
        if body.needed_by > now.date() + timedelta(days=MAX_DAYS_AHEAD):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, f"Choose a date within {MAX_DAYS_AHEAD} days")
        expires = datetime.combine(body.needed_by + timedelta(days=1), time(), tzinfo=UTC)
    else:
        expires = now + timedelta(days=DEFAULT_DAYS)
    if (body.lat is None) != (body.lng is None):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Give both lat and lng")
    r = BloodRequest(
        user_id=user.id, blood_group=body.blood_group, units=body.units, hospital=body.hospital,
        district=body.district or None, lat=body.lat, lng=body.lng, urgency=body.urgency,
        needed_by=body.needed_by, note=body.note or None,
        contact_phone=body.contact_phone or user.phone, expires_at=expires,
    )
    db.add(r)
    db.commit()
    db.refresh(r)
    return _mine_out(r, user)


@router.get("/requests", response_model=list[BloodRequestOut])
def list_requests(user: CurrentUser, db: DB, group: str | None = Query(None, max_length=3)):
    """All open requests (hers included), most urgent first. `group` narrows to one blood group."""
    now = datetime.now(UTC)
    q = (select(BloodRequest).where(*_open_filter(now))
         .options(selectinload(BloodRequest.offers), selectinload(BloodRequest.user)).limit(300))
    if group:
        q = q.where(BloodRequest.blood_group == group.strip().upper().replace(" ", "+"))
    return [_out(r, user) for r in _sorted(list(db.scalars(q)))]


@router.get("/requests/mine", response_model=list[MyBloodRequestOut])
def my_requests(user: CurrentUser, db: DB):
    q = (select(BloodRequest).where(BloodRequest.user_id == user.id)
         .options(selectinload(BloodRequest.offers).selectinload(BloodOffer.donor), selectinload(BloodRequest.user))
         .order_by(BloodRequest.created_at.desc()).limit(30))
    return [_mine_out(r, user) for r in db.scalars(q)]


@router.get("/offers/mine", response_model=list[BloodRequestOut])
def my_offers(user: CurrentUser, db: DB):
    """Requests she offered to donate for, with the contact once accepted."""
    q = (select(BloodRequest).join(BloodOffer).where(BloodOffer.donor_id == user.id)
         .options(selectinload(BloodRequest.offers), selectinload(BloodRequest.user))
         .order_by(BloodOffer.created_at.desc()).limit(30))
    return [_out(r, user) for r in db.scalars(q)]


@router.post("/requests/{request_id}/close", response_model=MyBloodRequestOut)
def close_request(request_id: uuid.UUID, body: BloodCloseIn, user: CurrentUser, db: DB):
    r = _get(db, request_id)
    if r.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Request not found")
    if r.status == "open":
        r.status, r.closed_at = body.status, datetime.now(UTC)
        db.commit()
    return _mine_out(r, user)


@router.post("/requests/{request_id}/offer", response_model=BloodRequestOut)
def offer(request_id: uuid.UUID, user: CurrentUser, db: DB):
    r = _get(db, request_id)
    if r.user_id == user.id:
        raise HTTPException(status.HTTP_409_CONFLICT, "This is your own request")
    if r.status != "open" or r.expires_at <= datetime.now(UTC):
        raise HTTPException(status.HTTP_409_CONFLICT, "This request is closed")
    if user.blood_group is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "Set your blood group in your profile first")
    if user.blood_group not in DONORS_FOR[r.blood_group]:
        raise HTTPException(status.HTTP_409_CONFLICT,
                            f"{user.blood_group} blood can't be given to a {r.blood_group} patient")
    o = next((o for o in r.offers if o.donor_id == user.id), None)
    if o is None:
        db.add(BloodOffer(request_id=r.id, donor_id=user.id, donor_group=user.blood_group))
    elif o.status == "withdrawn":
        o.status, o.decided_at, o.created_at = "pending", None, datetime.now(UTC)
    db.commit()
    db.refresh(r)
    return _out(r, user)


@router.delete("/requests/{request_id}/offer", response_model=BloodRequestOut)
def withdraw(request_id: uuid.UUID, user: CurrentUser, db: DB):
    r = _get(db, request_id)
    o = next((o for o in r.offers if o.donor_id == user.id), None)
    if o is not None and o.status in ("pending", "accepted"):
        o.status, o.decided_at = "withdrawn", datetime.now(UTC)
        db.commit()
    return _out(r, user)


def _decide(offer_id: uuid.UUID, user: User, db: Session, new: str) -> MyBloodRequestOut:
    o = db.get(BloodOffer, offer_id)
    if o is None or o.request.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Offer not found")
    if o.status == new:
        return _mine_out(o.request, user)
    if o.status == "withdrawn":
        raise HTTPException(status.HTTP_409_CONFLICT, "The donor withdrew this offer")
    o.status, o.decided_at = new, datetime.now(UTC)
    db.commit()
    return _mine_out(o.request, user)


@router.post("/offers/{offer_id}/accept", response_model=MyBloodRequestOut)
def accept(offer_id: uuid.UUID, user: CurrentUser, db: DB):
    """Shares her contact with this donor, and the donor's with her."""
    return _decide(offer_id, user, db, "accepted")


@router.post("/offers/{offer_id}/decline", response_model=MyBloodRequestOut)
def decline(offer_id: uuid.UUID, user: CurrentUser, db: DB):
    return _decide(offer_id, user, db, "declined")


@router.get("/inbox", response_model=BloodInbox)
def inbox(user: SosUser, db: DB, since: datetime = Query(...)):
    """What happened since `since`, for notifications. The phone's background check
    calls this with its SOS key, so alerts arrive with the app closed. The phone
    decides by distance which new requests to show (its location stays on the phone)."""
    now = datetime.now(UTC)
    if since.tzinfo is None:
        since = since.replace(tzinfo=UTC)
    since = max(since, now - timedelta(days=2))

    new_requests: list[BloodRequest] = []
    if user.blood_donor and user.blood_group:
        new_requests = list(db.scalars(
            select(BloodRequest)
            .where(*_open_filter(now), BloodRequest.created_at > since, BloodRequest.user_id != user.id,
                   BloodRequest.blood_group.in_(RECIPIENTS_OF[user.blood_group]))
            .options(selectinload(BloodRequest.offers), selectinload(BloodRequest.user))
        ))
    offers = list(db.scalars(
        select(BloodOffer).join(BloodRequest)
        .where(BloodRequest.user_id == user.id, BloodOffer.status == "pending", BloodOffer.created_at > since)
        .options(selectinload(BloodOffer.donor))
    ))
    accepted = list(db.scalars(
        select(BloodRequest).join(BloodOffer)
        .where(BloodOffer.donor_id == user.id, BloodOffer.status == "accepted", BloodOffer.decided_at > since)
        .options(selectinload(BloodRequest.offers), selectinload(BloodRequest.user))
    ))
    return BloodInbox(
        server_time=now,
        requests=[_out(r, user) for r in _sorted(new_requests)],
        offers=[_offer_out(o) for o in offers],
        accepted=[_out(r, user) for r in accepted],
    )
