"""Firebase Cloud Messaging. Push only reaches contacts who also use SafeHer, so the
phone itself sends SMS to everyone; push is the extra, instant channel."""

import logging
import uuid
from functools import lru_cache

from sqlalchemy import delete, select

from app.config import get_settings
from app.db import SessionLocal
from app.models import Alert, AlertDelivery, DeviceToken, User

log = logging.getLogger(__name__)


@lru_cache
def _firebase_app():
    path = get_settings().firebase_credentials_file
    if not path:
        return None
    import firebase_admin
    from firebase_admin import credentials

    return firebase_admin.initialize_app(credentials.Certificate(path))


def push_enabled() -> bool:
    try:
        return _firebase_app() is not None
    except Exception:  # bad credentials file
        log.exception("Firebase init failed")
        return False


def _send(fids: list[str], title: str, body: str, data: dict[str, str]) -> list[tuple[str, str | None, bool]]:
    """Returns (fid, error or None, fid_is_dead) per Firebase Installation ID."""
    from firebase_admin import messaging

    msg = messaging.MulticastMessage(
        fids=fids,
        notification=messaging.Notification(title=title, body=body),
        data=data,
        android=messaging.AndroidConfig(
            priority="high",
            notification=messaging.AndroidNotification(channel_id="sos_alerts", sound="default"),
        ),
    )
    resp = messaging.send_each_for_multicast(msg, app=_firebase_app())
    return [
        (f, None if r.success else str(r.exception), isinstance(r.exception, messaging.UnregisteredError))
        for f, r in zip(fids, resp.responses)
    ]


def notify_contacts(alert_id: uuid.UUID) -> None:
    """Background task: push the alert to every trusted contact who has the app,
    and record the real outcome for alert history."""
    with SessionLocal() as db:
        alert = db.get(Alert, alert_id)
        if alert is None:
            return
        sender = alert.user
        first_name = sender.full_name.split()[0]
        share_url = f"{get_settings().public_base_url.rstrip('/')}/t/{alert.share_token}"
        if alert.kind == "sos":
            title, body = f"SOS from {first_name}", f"{first_name} needs help. Tap to see her live location."
        else:
            title, body = f"{first_name} is sharing her location", "Tap to follow her trip live."

        enabled = push_enabled()
        for contact in sender.contacts:
            contact_user = db.scalar(select(User).where(User.phone == contact.phone))
            if contact_user is None:
                continue  # not on SafeHer: SMS from the phone covers them
            tokens = list(db.scalars(select(DeviceToken.token).where(DeviceToken.user_id == contact_user.id)))
            status, detail = "sent", None
            if not enabled:
                status, detail = "skipped", "Push is not configured on the server"
            elif not tokens:
                status, detail = "skipped", "Contact has no signed-in device"
            else:
                try:
                    results = _send(
                        tokens, title, body,
                        {"type": alert.kind, "alert_id": str(alert.id), "share_url": share_url},
                    )
                except Exception as e:  # network / auth failure
                    log.exception("FCM send failed")
                    results = [(t, str(e), False) for t in tokens]
                errors = [err for _, err, _ in results if err]
                dead = [t for t, _, gone in results if gone]  # app uninstalled: forget it
                if dead:
                    db.execute(delete(DeviceToken).where(DeviceToken.token.in_(dead)))
                if len(errors) == len(results):
                    status, detail = "failed", errors[0][:300]
            db.add(AlertDelivery(
                alert_id=alert.id, contact_name=contact.name, contact_phone=contact.phone,
                channel="push", status=status, detail=detail,
            ))
        db.commit()
