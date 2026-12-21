import uuid
from datetime import date, datetime
from typing import Annotated, Literal

from pydantic import AfterValidator, BaseModel, ConfigDict, EmailStr, Field, StringConstraints, model_validator

from app.phone import normalize_phone
from app.places import check_district, normalize_country

Phone = Annotated[str, AfterValidator(normalize_phone)]
CountryCode = Annotated[str, AfterValidator(normalize_country)]
DistrictText = Annotated[str, StringConstraints(strip_whitespace=True, max_length=60)]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]
Lat = Annotated[float, Field(ge=-90, le=90)]
Lng = Annotated[float, Field(ge=-180, le=180)]


class ORM(BaseModel):
    model_config = ConfigDict(from_attributes=True)


# --- auth -------------------------------------------------------------------
class RegisterIn(BaseModel):
    full_name: Name
    phone: Phone
    email: EmailStr | None = None
    password: Annotated[str, Field(min_length=8, max_length=128)]
    country: CountryCode = "NP"
    district: DistrictText | None = None

    @model_validator(mode="after")
    def _district(self):
        self.district = check_district(self.country, self.district)
        return self


class LoginIn(BaseModel):
    phone: Phone
    password: str


class RefreshIn(BaseModel):
    refresh_token: str


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"


class UserOut(ORM):
    id: uuid.UUID
    full_name: str
    phone: str
    email: str | None
    country: str
    district: str | None
    created_at: datetime


class UserUpdate(BaseModel):
    full_name: Name | None = None
    email: EmailStr | None = None
    country: CountryCode | None = None
    district: DistrictText | None = None


class DeviceTokenIn(BaseModel):
    token: Annotated[str, Field(min_length=10, max_length=512)]


# --- contacts ---------------------------------------------------------------
class ContactIn(BaseModel):
    name: Name
    phone: Phone
    relation: Annotated[str, StringConstraints(strip_whitespace=True, max_length=40)] | None = None


class ContactOut(ORM):
    id: uuid.UUID
    name: str
    phone: str
    relation: str | None
    created_at: datetime
    is_safeher_user: bool = False  # can receive push notifications


# --- alerts -----------------------------------------------------------------
class LocationIn(BaseModel):
    lat: Lat
    lng: Lng
    accuracy: Annotated[float, Field(ge=0)] | None = None
    recorded_at: datetime | None = None


class AlertCreate(BaseModel):
    kind: Literal["sos", "share"] = "sos"
    trigger: Literal["button", "shake", "power", "timer", "manual"] = "button"
    location: LocationIn | None = None
    # Only for kind == "share": how long the link stays live.
    duration_minutes: Annotated[int, Field(ge=5, le=240)] | None = None


class LocationBatch(BaseModel):
    points: Annotated[list[LocationIn], Field(min_length=1, max_length=100)]


class DeliveryIn(BaseModel):
    contact_name: Name
    contact_phone: Phone
    channel: Literal["sms", "call"]
    status: Literal["sent", "failed", "skipped"]
    detail: Annotated[str, Field(max_length=300)] | None = None


class DeliveryBatch(BaseModel):
    deliveries: Annotated[list[DeliveryIn], Field(min_length=1, max_length=20)]


class DeliveryOut(ORM):
    contact_name: str
    contact_phone: str
    channel: str
    status: str
    detail: str | None
    created_at: datetime


class AlertOut(ORM):
    id: uuid.UUID
    kind: str
    trigger: str
    status: str
    started_at: datetime
    expires_at: datetime | None
    ended_at: datetime | None
    last_lat: float | None
    last_lng: float | None
    last_accuracy: float | None
    last_location_at: datetime | None
    share_url: str
    deliveries: list[DeliveryOut] = []
