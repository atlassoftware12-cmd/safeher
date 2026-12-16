import phonenumbers

from app.config import get_settings


def normalize_phone(raw: str) -> str:
    """Return the number in E.164 (+9779812345678) or raise ValueError.

    One canonical format is what lets the server recognise that a trusted contact
    is also a SafeHer user, so they can get a push notification.
    """
    try:
        num = phonenumbers.parse(raw, get_settings().default_phone_region)
    except phonenumbers.NumberParseException as e:
        raise ValueError("Enter a valid phone number") from e
    if not phonenumbers.is_valid_number(num):
        raise ValueError("Enter a valid phone number")
    return phonenumbers.format_number(num, phonenumbers.PhoneNumberFormat.E164)
