import uuid
from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, BackgroundTasks, HTTPException, Query, Request, status
from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session

from app.config import get_settings
from app.deps import DB, CurrentUser, SosUser
from app.models import Alert, AlertAudio, AlertDelivery, AlertLocation, User
from app.push import notify_contacts
from app.schemas import AlertCreate, AlertOut, DeliveryBatch, LocationBatch, LocationIn
from app.security import new_opaque_token

router = APIRouter(prefix="/alerts", tags=["alerts"])


def share_url(alert: Alert) -> str:
    return f"{get_settings().public_base_url.rstrip('/')}/t/{alert.share_token}"


def to_out(alert: Alert) -> AlertOut:
    fields = {k: getattr(alert, k) for k in AlertOut.model_fields if k not in ("share_url", "deliveries")}
    return AlertOut.model_validate({**fields, "share_url": share_url(alert), "deliveries": alert.deliveries}, from_attributes=True)


def expire_if_due(db: Session, alert: Alert) -> None:
    """Share sessions end on their own; SOS alerts only end when she says she's safe."""
    if alert.status == "active" and alert.expires_at and alert.expires_at <= datetime.now(UTC):
        alert.status, alert.ended_at = "ended", alert.expires_at
        db.commit()


def _add_points(db: Session, alert: Alert, points: list[LocationIn]) -> None:
    now = datetime.now(UTC)
    for p in sorted(points, key=lambda p: p.recorded_at or now):
        at = p.recorded_at or now
        db.add(AlertLocation(alert_id=alert.id, lat=p.lat, lng=p.lng, accuracy=p.accuracy, recorded_at=at))
        if alert.last_location_at is None or at >= alert.last_location_at:
            alert.last_lat, alert.last_lng, alert.last_accuracy, alert.last_location_at = p.lat, p.lng, p.accuracy, at


def _get_own(db: Session, user: User, alert_id: uuid.UUID) -> Alert:
    alert = db.get(Alert, alert_id)
    if alert is None or alert.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")
    expire_if_due(db, alert)
    return alert


@router.post("", response_model=AlertOut, status_code=status.HTTP_201_CREATED)
def create_alert(body: AlertCreate, user: SosUser, db: DB, background: BackgroundTasks):
    if user.via_sos_key and body.kind != "sos":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "The SOS key can only send an SOS")
    if body.kind == "sos" and body.trigger == "manual":
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "SOS trigger must be button or shake")
    if body.kind == "share" and body.trigger != "manual":
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Location sharing trigger must be manual")
    if not user.contacts:
        raise HTTPException(status.HTTP_409_CONFLICT, "Add at least one trusted contact first")

    # A repeated tap must not create a second alert or re-notify everyone.
    for existing in db.scalars(select(Alert).where(
        Alert.user_id == user.id, Alert.kind == body.kind, Alert.status == "active"
    )):
        expire_if_due(db, existing)
        if existing.status == "active":
            if body.location:
                _add_points(db, existing, [body.location])
                db.commit()
            return to_out(existing)

    alert = Alert(user_id=user.id, kind=body.kind, trigger=body.trigger, share_token=new_opaque_token())
    if body.kind == "share":
        minutes = body.duration_minutes or 60
        alert.expires_at = datetime.now(UTC) + timedelta(minutes=minutes)
    db.add(alert)
    db.flush()
    if body.location:
        _add_points(db, alert, [body.location])
    db.commit()
    db.refresh(alert)
    background.add_task(notify_contacts, alert.id)
    return to_out(alert)


@router.get("", response_model=list[AlertOut])
def history(
    user: CurrentUser, db: DB,
    limit: int = Query(30, ge=1, le=100),
    before: datetime | None = None,
):
    q = select(Alert).where(Alert.user_id == user.id)
    if before:
        q = q.where(Alert.started_at < before)
    alerts = list(db.scalars(q.order_by(Alert.started_at.desc()).limit(limit)))
    for a in alerts:
        expire_if_due(db, a)
    return [to_out(a) for a in alerts]


@router.get("/active", response_model=list[AlertOut])
def active(user: CurrentUser, db: DB):
    """Lets the app resume tracking after it was killed or the phone restarted."""
    alerts = list(db.scalars(select(Alert).where(Alert.user_id == user.id, Alert.status == "active")))
    for a in alerts:
        expire_if_due(db, a)
    return [to_out(a) for a in alerts if a.status == "active"]


@router.get("/{alert_id}", response_model=AlertOut)
def get_alert(alert_id: uuid.UUID, user: CurrentUser, db: DB):
    return to_out(_get_own(db, user, alert_id))


@router.post("/{alert_id}/locations", status_code=status.HTTP_204_NO_CONTENT)
def add_locations(alert_id: uuid.UUID, body: LocationBatch, user: SosUser, db: DB):
    alert = _get_own(db, user, alert_id)
    if alert.status != "active":
        raise HTTPException(status.HTTP_409_CONFLICT, "This alert has ended")
    _add_points(db, alert, body.points)
    db.commit()


@router.post("/{alert_id}/deliveries", status_code=status.HTTP_204_NO_CONTENT)
def report_deliveries(alert_id: uuid.UUID, body: DeliveryBatch, user: SosUser, db: DB):
    """SMS and calls happen on the phone; the app reports the real result here."""
    alert = _get_own(db, user, alert_id)
    for d in body.deliveries:
        db.add(AlertDelivery(alert_id=alert.id, **d.model_dump()))
    db.commit()


@router.post("/{alert_id}/end", response_model=AlertOut)
def end_alert(alert_id: uuid.UUID, user: CurrentUser, db: DB):
    alert = _get_own(db, user, alert_id)
    if alert.status == "active":
        alert.status, alert.ended_at = "ended", datetime.now(UTC)
        # She is safe: recordings of her surroundings are no longer shared or kept here
        # (the originals stay on her phone).
        db.execute(delete(AlertAudio).where(AlertAudio.alert_id == alert.id))
        db.commit()
    return to_out(alert)


AUDIO_TYPES = {"audio/mp4", "audio/m4a", "audio/aac", "audio/mpeg"}
MAX_CLIP_BYTES = 2 * 1024 * 1024  # ~1 min of AAC at 32 kbps is ~250 KB
MAX_CLIPS = 30


@router.put("/{alert_id}/audio/{seq}", status_code=status.HTTP_204_NO_CONTENT)
async def upload_audio(
    alert_id: uuid.UUID, seq: int, request: Request, user: SosUser, db: DB,
    recorded_at: datetime = Query(...), duration_ms: int | None = Query(None, ge=0, le=600_000),
):
    """One audio clip recorded during an SOS. PUT with the clip number, so a retry after a
    lost connection overwrites instead of duplicating."""
    if not 0 <= seq < 1000:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Bad clip number")
    ctype = request.headers.get("content-type", "").split(";")[0].strip().lower()
    if ctype not in AUDIO_TYPES:
        raise HTTPException(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "Send an m4a / aac audio clip")
    data = await request.body()
    if not data:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Empty clip")
    if len(data) > MAX_CLIP_BYTES:
        raise HTTPException(status.HTTP_413_CONTENT_TOO_LARGE, "Clip too large")
    alert = _get_own(db, user, alert_id)
    if alert.kind != "sos" or alert.status != "active":
        raise HTTPException(status.HTTP_409_CONFLICT, "Audio is only accepted during an active SOS")
    clip = db.scalar(select(AlertAudio).where(AlertAudio.alert_id == alert.id, AlertAudio.seq == seq))
    if clip is None:
        count = db.scalar(select(func.count()).select_from(AlertAudio).where(AlertAudio.alert_id == alert.id))
        if count >= MAX_CLIPS:
            raise HTTPException(status.HTTP_409_CONFLICT, "Audio limit for this alert reached")
        clip = AlertAudio(alert_id=alert.id, seq=seq)
        db.add(clip)
    clip.recorded_at, clip.duration_ms, clip.content_type, clip.data = recorded_at, duration_ms, ctype, data
    db.commit()
