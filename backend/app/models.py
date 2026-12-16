import uuid
from datetime import date, datetime

from sqlalchemy import (
    BigInteger,
    Boolean,
    Date,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    LargeBinary,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base


def _ts(nullable: bool = False):
    if nullable:
        return mapped_column(DateTime(timezone=True), nullable=True)
    return mapped_column(DateTime(timezone=True), server_default=func.now(), nullable=False)


class User(Base):
    __tablename__ = "users"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    full_name: Mapped[str] = mapped_column(String(100))
    phone: Mapped[str] = mapped_column(String(20), unique=True)  # E.164
    email: Mapped[str | None] = mapped_column(String(254), unique=True)
    country: Mapped[str] = mapped_column(String(2), default="NP", server_default="NP")  # ISO 3166
    district: Mapped[str | None] = mapped_column(String(60))
    blood_group: Mapped[str | None] = mapped_column(String(3))  # A+ … O-
    blood_donor: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    password_hash: Mapped[str] = mapped_column(String(255))
    created_at: Mapped[datetime] = _ts()

    contacts: Mapped[list["TrustedContact"]] = relationship(
        back_populates="user", cascade="all, delete-orphan", order_by="TrustedContact.created_at"
    )


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)  # sha256 hex
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = _ts(nullable=True)
    created_at: Mapped[datetime] = _ts()


class DeviceToken(Base):
    """Firebase Installation ID (FID) of a phone where the user is signed in."""

    __tablename__ = "device_tokens"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token: Mapped[str] = mapped_column(String(512), unique=True)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )


class TrustedContact(Base):
    __tablename__ = "trusted_contacts"
    __table_args__ = (UniqueConstraint("user_id", "phone", name="uq_contact_user_phone"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    name: Mapped[str] = mapped_column(String(100))
    phone: Mapped[str] = mapped_column(String(20))  # E.164
    relation: Mapped[str | None] = mapped_column(String(40))  # e.g. "Mother"
    created_at: Mapped[datetime] = _ts()

    user: Mapped[User] = relationship(back_populates="contacts")


class Alert(Base):
    """An SOS alert or a live-location share session. Both expose a public tracking link."""

    __tablename__ = "alerts"
    __table_args__ = (
        CheckConstraint("kind in ('sos','share')", name="ck_alert_kind"),
        CheckConstraint("status in ('active','ended')", name="ck_alert_status"),
        CheckConstraint("trigger in ('button','shake','power','timer','manual')", name="ck_alert_trigger"),
        Index("ix_alerts_user_started", "user_id", "started_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    kind: Mapped[str] = mapped_column(String(8))
    trigger: Mapped[str] = mapped_column(String(8))
    status: Mapped[str] = mapped_column(String(8), default="active")
    share_token: Mapped[str] = mapped_column(String(64), unique=True)
    started_at: Mapped[datetime] = _ts()
    expires_at: Mapped[datetime | None] = _ts(nullable=True)
    ended_at: Mapped[datetime | None] = _ts(nullable=True)

    last_lat: Mapped[float | None] = mapped_column(Float)
    last_lng: Mapped[float | None] = mapped_column(Float)
    last_accuracy: Mapped[float | None] = mapped_column(Float)
    last_location_at: Mapped[datetime | None] = _ts(nullable=True)

    user: Mapped[User] = relationship()
    deliveries: Mapped[list["AlertDelivery"]] = relationship(
        cascade="all, delete-orphan", order_by="AlertDelivery.created_at"
    )


class AlertLocation(Base):
    __tablename__ = "alert_locations"
    __table_args__ = (Index("ix_alert_locations_alert_time", "alert_id", "recorded_at"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    alert_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("alerts.id", ondelete="CASCADE"))
    lat: Mapped[float] = mapped_column(Float)
    lng: Mapped[float] = mapped_column(Float)
    accuracy: Mapped[float | None] = mapped_column(Float)
    recorded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class AlertDelivery(Base):
    """What actually happened when notifying a contact. Name/phone are snapshots, so
    history stays correct after a contact is edited or deleted."""

    __tablename__ = "alert_deliveries"
    __table_args__ = (
        CheckConstraint("channel in ('sms','push','call')", name="ck_delivery_channel"),
        CheckConstraint("status in ('sent','failed','skipped')", name="ck_delivery_status"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    alert_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("alerts.id", ondelete="CASCADE"), index=True)
    contact_name: Mapped[str] = mapped_column(String(100))
    contact_phone: Mapped[str] = mapped_column(String(20))
    channel: Mapped[str] = mapped_column(String(8))
    status: Mapped[str] = mapped_column(String(8))
    detail: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = _ts()


class AlertAudio(Base):
    """One clip (about a minute) of audio recorded on her phone during an SOS. Contacts can
    play it on the tracking page while the SOS is active; it is deleted when she ends it."""

    __tablename__ = "alert_audio"
    __table_args__ = (UniqueConstraint("alert_id", "seq", name="uq_alert_audio_seq"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    alert_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("alerts.id", ondelete="CASCADE"), index=True)
    seq: Mapped[int] = mapped_column(Integer)
    recorded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    duration_ms: Mapped[int | None] = mapped_column(Integer)
    content_type: Mapped[str] = mapped_column(String(32))
    data: Mapped[bytes] = mapped_column(LargeBinary)
    created_at: Mapped[datetime] = _ts()


class SosKey(Base):
    """A key the phone's background service uses to send an SOS while the app is closed
    (it can't use the app's short-lived sign-in). It can only create an SOS and add
    location, audio and delivery results to it. Stored hashed; revoked on sign-out."""

    __tablename__ = "sos_keys"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    key_hash: Mapped[str] = mapped_column(String(64), unique=True)
    created_at: Mapped[datetime] = _ts()
    revoked_at: Mapped[datetime | None] = _ts(nullable=True)


BLOOD_GROUPS = ("A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-")
_bg_check = "in ('A+','A-','B+','B-','AB+','AB-','O+','O-')"


class BloodRequest(Base):
    """Someone needs blood. Seen by every signed-in user, but never with the
    requester's name or phone: those go only to a donor she accepts."""

    __tablename__ = "blood_requests"
    __table_args__ = (
        CheckConstraint(f"blood_group {_bg_check}", name="ck_blood_request_group"),
        CheckConstraint("urgency in ('normal','urgent','critical')", name="ck_blood_request_urgency"),
        CheckConstraint("status in ('open','fulfilled','cancelled')", name="ck_blood_request_status"),
        CheckConstraint("units between 1 and 10", name="ck_blood_request_units"),
        Index("ix_blood_requests_open", "status", "expires_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    blood_group: Mapped[str] = mapped_column(String(3))
    units: Mapped[int] = mapped_column(Integer, default=1)
    hospital: Mapped[str] = mapped_column(String(120))
    district: Mapped[str | None] = mapped_column(String(60))
    lat: Mapped[float | None] = mapped_column(Float)
    lng: Mapped[float | None] = mapped_column(Float)
    urgency: Mapped[str] = mapped_column(String(8), default="normal")
    needed_by: Mapped[date | None] = mapped_column(Date)
    note: Mapped[str | None] = mapped_column(String(300))
    contact_phone: Mapped[str] = mapped_column(String(20))  # E.164, shown to accepted donors only
    status: Mapped[str] = mapped_column(String(10), default="open")
    created_at: Mapped[datetime] = _ts()
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    closed_at: Mapped[datetime | None] = _ts(nullable=True)

    user: Mapped[User] = relationship()
    offers: Mapped[list["BloodOffer"]] = relationship(
        back_populates="request", cascade="all, delete-orphan", order_by="BloodOffer.created_at"
    )


class BloodOffer(Base):
    """A donor says "I can give". Both sides stay anonymous until the requester accepts."""

    __tablename__ = "blood_offers"
    __table_args__ = (
        CheckConstraint("status in ('pending','accepted','declined','withdrawn')", name="ck_blood_offer_status"),
        UniqueConstraint("request_id", "donor_id", name="uq_blood_offer"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    request_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("blood_requests.id", ondelete="CASCADE"), index=True)
    donor_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    donor_group: Mapped[str] = mapped_column(String(3))
    status: Mapped[str] = mapped_column(String(10), default="pending")
    created_at: Mapped[datetime] = _ts()
    decided_at: Mapped[datetime | None] = _ts(nullable=True)

    request: Mapped[BloodRequest] = relationship(back_populates="offers")
    donor: Mapped[User] = relationship()
