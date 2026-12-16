import phonenumbers

# Nepal's 77 districts (kept in step with app/lib/data/places.dart).
NEPAL_DISTRICTS = frozenset("""
Bhojpur Dhankuta Ilam Jhapa Khotang Morang Okhaldhunga Panchthar Sankhuwasabha Solukhumbu
Sunsari Taplejung Terhathum Udayapur Bara Dhanusha Mahottari Parsa Rautahat Saptari Sarlahi
Siraha Bhaktapur Chitwan Dhading Dolakha Kathmandu Kavrepalanchok Lalitpur Makwanpur Nuwakot
Ramechhap Rasuwa Sindhuli Sindhupalchok Baglung Gorkha Kaski Lamjung Manang Mustang Myagdi
Nawalpur Parbat Syangja Tanahun Arghakhanchi Banke Bardiya Dang Gulmi Kapilvastu Palpa Parasi
Pyuthan Rolpa Rupandehi Dailekh Dolpa Humla Jajarkot Jumla Kalikot Mugu Salyan Surkhet
Achham Baitadi Bajhang Bajura Dadeldhura Darchula Doti Kailali Kanchanpur
""".split()) | {"Rukum East", "Rukum West"}

assert len(NEPAL_DISTRICTS) == 77


def normalize_country(raw: str) -> str:
    code = raw.strip().upper()
    if code not in phonenumbers.SUPPORTED_REGIONS:
        raise ValueError("Unknown country")
    return code


def check_district(country: str, district: str | None) -> str | None:
    """District is optional. In Nepal it must be one of the 77; elsewhere it is free
    text (state, province or region)."""
    if district is None:
        return None
    d = " ".join(district.split())
    if not d:
        return None
    if country == "NP":
        for name in NEPAL_DISTRICTS:
            if name.lower() == d.lower():
                return name
        raise ValueError("Choose one of Nepal's 77 districts")
    return d[:60]
