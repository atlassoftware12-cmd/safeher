from datetime import UTC, datetime, timedelta

from sqlalchemy import update

from app import push
from app.db import SessionLocal
from app.models import Alert
from tests.conftest import auth, register


# --- auth -------------------------------------------------------------------
def test_register_login_and_phone_normalised(client):
    register(client, phone="984-100-0001")
    r = client.post("/auth/login", json={"phone": "+977 9841000001", "password": "correct-horse"})
    assert r.status_code == 200
    me = client.get("/me", headers=auth(r.json())).json()
    assert me["phone"] == "+9779841000001"


def test_country_and_district(client):
    me = auth(register(client))
    u = client.get("/me", headers=me).json()
    assert u["country"] == "NP" and u["district"] is None

    r = client.patch("/me", headers=me, json={"district": "morang"})
    assert r.status_code == 200 and r.json()["district"] == "Morang"  # canonical spelling
    assert client.patch("/me", headers=me, json={"district": "Atlantis"}).status_code == 422
    assert client.patch("/me", headers=me, json={"country": "XX"}).status_code == 422

    # moving country drops a Nepal district; elsewhere district is free text
    r = client.patch("/me", headers=me, json={"country": "nl"}).json()
    assert r["country"] == "NL" and r["district"] is None
    r = client.patch("/me", headers=me, json={"district": "North Holland"}).json()
    assert r["district"] == "North Holland"

    r = client.post("/auth/register", json={"full_name": "Asha", "phone": "+31612345678", "password": "whatever123",
                                            "country": "NL", "district": "Utrecht"})
    assert r.status_code == 201
    u = client.get("/me", headers=auth(r.json())).json()
    assert (u["country"], u["district"], u["phone"]) == ("NL", "Utrecht", "+31612345678")
    assert client.post("/auth/register", json={"full_name": "B", "phone": "9841000009", "password": "whatever123",
                                               "district": "Nowhere"}).status_code == 422


def test_duplicate_and_bad_credentials(client):
    register(client)
    assert client.post("/auth/register", json={
        "full_name": "X", "phone": "9841000001", "password": "whatever123"}).status_code == 409
    assert client.post("/auth/login", json={"phone": "9841000001", "password": "nope-nope"}).status_code == 401
    assert client.post("/auth/login", json={"phone": "9841999999", "password": "nope-nope"}).status_code == 401
    assert client.post("/auth/register", json={
        "full_name": "X", "phone": "12", "password": "whatever123"}).status_code == 422
    assert client.get("/me").status_code == 401
    assert client.get("/me", headers={"Authorization": "Bearer junk"}).status_code == 401


def test_refresh_rotation_and_reuse_detection(client):
    t = register(client)
    r1 = client.post("/auth/refresh", json={"refresh_token": t["refresh_token"]})
    assert r1.status_code == 200
    new = r1.json()
    # reusing the rotated token is treated as theft: every session is revoked
    assert client.post("/auth/refresh", json={"refresh_token": t["refresh_token"]}).status_code == 401
    assert client.post("/auth/refresh", json={"refresh_token": new["refresh_token"]}).status_code == 401


def test_logout_revokes(client):
    t = register(client)
    assert client.post("/auth/logout", json={"refresh_token": t["refresh_token"]}).status_code == 204
    assert client.post("/auth/refresh", json={"refresh_token": t["refresh_token"]}).status_code == 401


# --- contacts ---------------------------------------------------------------
def test_contacts_crud_limits_and_isolation(client):
    me = auth(register(client))
    other = auth(register(client, phone="9841000002", name="Gita"))

    r = client.post("/contacts", headers=me, json={"name": "Mum", "phone": "9841000002", "relation": "Mother"})
    assert r.status_code == 201
    c = r.json()
    assert c["phone"] == "+9779841000002" and c["is_safeher_user"] is True

    assert client.post("/contacts", headers=me, json={"name": "Dup", "phone": "+9779841000002"}).status_code == 409
    assert client.post("/contacts", headers=me, json={"name": "Me", "phone": "9841000001"}).status_code == 422
    for i in range(4):
        assert client.post("/contacts", headers=me, json={"name": f"C{i}", "phone": f"98510000{10+i}"}).status_code == 201
    assert client.post("/contacts", headers=me, json={"name": "Sixth", "phone": "9851000099"}).status_code == 409

    # another user can't see or touch my contact
    assert client.get("/contacts", headers=other).json() == []
    assert client.delete(f"/contacts/{c['id']}", headers=other).status_code == 404

    r = client.put(f"/contacts/{c['id']}", headers=me, json={"name": "Mom", "phone": "9841000002"})
    assert r.json()["name"] == "Mom" and r.json()["relation"] is None
    assert client.delete(f"/contacts/{c['id']}", headers=me).status_code == 204
    assert len(client.get("/contacts", headers=me).json()) == 4


# --- alerts -----------------------------------------------------------------
def _setup_sos(client):
    me = auth(register(client))
    client.post("/contacts", headers=me, json={"name": "Gita", "phone": "9841000002"})
    client.post("/contacts", headers=me, json={"name": "Ram", "phone": "9851000010"})
    return me


def test_sos_requires_contact(client):
    me = auth(register(client))
    assert client.post("/alerts", headers=me, json={"kind": "sos"}).status_code == 409


def test_sos_lifecycle_and_public_tracking(client):
    me = _setup_sos(client)
    r = client.post("/alerts", headers=me, json={"kind": "sos", "trigger": "button",
                                                 "location": {"lat": 27.7172, "lng": 85.3240, "accuracy": 12}})
    assert r.status_code == 201
    a = r.json()
    assert a["status"] == "active" and a["last_lat"] == 27.7172
    assert a["share_url"].startswith("https://safeher.test/t/")
    token = a["share_url"].rsplit("/", 1)[1]

    # double tap returns the same alert
    again = client.post("/alerts", headers=me, json={"kind": "sos"}).json()
    assert again["id"] == a["id"]

    now = datetime.now(UTC)
    pts = [{"lat": 27.718, "lng": 85.325, "accuracy": 8, "recorded_at": (now + timedelta(seconds=10)).isoformat()},
           {"lat": 27.719, "lng": 85.326, "accuracy": 5, "recorded_at": (now + timedelta(seconds=20)).isoformat()}]
    assert client.post(f"/alerts/{a['id']}/locations", headers=me, json={"points": pts}).status_code == 204

    assert client.post(f"/alerts/{a['id']}/deliveries", headers=me, json={"deliveries": [
        {"contact_name": "Ram", "contact_phone": "9851000010", "channel": "sms", "status": "sent"}]}).status_code == 204

    page = client.get(f"/t/{token}")
    assert page.status_code == 200 and "SafeHer" in page.text
    d = client.get(f"/t/{token}/data").json()
    assert d["status"] == "active" and d["location"]["lat"] == 27.719 and len(d["path"]) == 3
    assert client.get("/t/not-a-real-token").status_code == 404

    assert [x["id"] for x in client.get("/alerts/active", headers=me).json()] == [a["id"]]

    ended = client.post(f"/alerts/{a['id']}/end", headers=me).json()
    assert ended["status"] == "ended" and ended["ended_at"]
    d = client.get(f"/t/{token}/data").json()
    assert d["status"] == "ended" and d["location"] is None and d["path"] == []
    assert client.post(f"/alerts/{a['id']}/locations", headers=me, json={"points": pts}).status_code == 409

    hist = client.get("/alerts", headers=me).json()
    assert len(hist) == 1
    chans = {(x["channel"], x["contact_name"], x["status"]) for x in hist[0]["deliveries"]}
    assert ("sms", "Ram", "sent") in chans
    # Gita is not a SafeHer user, Ram isn't either -> no push rows; push disabled anyway
    assert all(x["channel"] == "sms" for x in hist[0]["deliveries"])


def test_power_button_and_shake_triggers(client):
    me = _setup_sos(client)
    a = client.post("/alerts", headers=me, json={"kind": "sos", "trigger": "power"})
    assert a.status_code == 201 and a.json()["trigger"] == "power"
    assert client.post("/alerts", headers=me, json={"kind": "sos", "trigger": "volume"}).status_code == 422
    client.post(f"/alerts/{a.json()['id']}/end", headers=me)
    t = client.post("/alerts", headers=me, json={"kind": "sos", "trigger": "timer"})
    assert t.status_code == 201 and t.json()["trigger"] == "timer"


def test_alert_isolation(client):
    me = _setup_sos(client)
    other = auth(register(client, phone="9841000003", name="Hari"))
    a = client.post("/alerts", headers=me, json={"kind": "sos"}).json()
    assert client.get(f"/alerts/{a['id']}", headers=other).status_code == 404
    assert client.post(f"/alerts/{a['id']}/end", headers=other).status_code == 404


def test_share_expires(client):
    me = _setup_sos(client)
    a = client.post("/alerts", headers=me, json={"kind": "share", "trigger": "manual", "duration_minutes": 30}).json()
    assert a["expires_at"]
    assert client.post("/alerts", headers=me, json={"kind": "share", "trigger": "button"}).status_code == 422
    with SessionLocal() as db:
        db.execute(update(Alert).values(expires_at=datetime.now(UTC) - timedelta(minutes=1)))
        db.commit()
    assert client.get(f"/alerts/{a['id']}", headers=me).json()["status"] == "ended"
    assert client.get("/alerts/active", headers=me).json() == []


def test_push_to_contacts_who_use_the_app(client, monkeypatch):
    sent = []
    monkeypatch.setattr(push, "push_enabled", lambda: True)
    monkeypatch.setattr(push, "_send", lambda tokens, title, body, data: sent.append((tokens, title, data)) or
                        [(t, None, False) for t in tokens])

    gita = auth(register(client, phone="9841000002", name="Gita Rai"))
    assert client.put("/me/device-token", headers=gita, json={"token": "fcm-token-of-gita-phone"}).status_code == 204
    me = _setup_sos(client)  # Sita adds Gita (app user) and Ram (not)

    a = client.post("/alerts", headers=me, json={"kind": "sos"}).json()
    assert len(sent) == 1
    tokens, title, data = sent[0]
    assert tokens == ["fcm-token-of-gita-phone"] and title == "SOS from Sita"
    assert data["share_url"] == a["share_url"]
    deliveries = client.get(f"/alerts/{a['id']}", headers=me).json()["deliveries"]
    assert [(d["channel"], d["contact_name"], d["status"]) for d in deliveries] == [("push", "Gita", "sent")]


def test_sos_audio_shared_while_active_and_deleted_on_end(client):
    me = _setup_sos(client)
    a = client.post("/alerts", headers=me, json={"kind": "sos"}).json()
    token = a["share_url"].rsplit("/", 1)[1]
    clip = b"\x00\x00\x00\x18ftypM4A fake audio bytes"
    at = "2026-12-16T10:00:00Z"
    put = lambda seq, body=clip, ctype="audio/mp4", h=me: client.put(
        f"/alerts/{a['id']}/audio/{seq}", params={"recorded_at": at, "duration_ms": 60000},
        content=body, headers={**h, "Content-Type": ctype})

    assert put(0).status_code == 204
    assert put(0).status_code == 204, "a retry overwrites, no duplicate"
    assert put(1).status_code == 204
    assert put(2, ctype="text/plain").status_code == 415
    assert put(2, body=b"").status_code == 422
    assert put(2, body=b"x" * (2 * 1024 * 1024 + 1)).status_code == 413

    # someone else can't add audio to her alert
    other = auth(register(client, phone="+9779800000099"))
    assert put(2, h=other).status_code == 404

    data = client.get(f"/t/{token}/data").json()
    assert [c["seq"] for c in data["audio"]] == [1, 0]
    r = client.get(data["audio"][1]["url"])
    assert r.status_code == 200 and r.content == clip and r.headers["content-type"] == "audio/mp4"

    client.post(f"/alerts/{a['id']}/end", headers=me)
    assert client.get(f"/t/{token}/data").json()["audio"] == []
    assert client.get(f"/t/{token}/audio/0").status_code == 404
    assert put(3).status_code == 409, "no audio after she is safe"
    with SessionLocal() as db:
        from app.models import AlertAudio
        assert db.query(AlertAudio).count() == 0, "clips are deleted from the server on end"


def test_sos_key_for_background_service(client):
    me = _setup_sos(client)
    key = client.post("/me/sos-key", headers=me).json()["key"]
    svc = {"X-SOS-Key": key}

    # can send an SOS and add location, deliveries and audio to it...
    a = client.post("/alerts", headers=svc, json={"kind": "sos", "trigger": "shake",
                                                  "location": {"lat": 27.7, "lng": 85.3}})
    assert a.status_code == 201
    aid = a.json()["id"]
    assert client.post(f"/alerts/{aid}/locations", headers=svc,
                       json={"points": [{"lat": 27.71, "lng": 85.31}]}).status_code == 204
    assert client.post(f"/alerts/{aid}/deliveries", headers=svc, json={"deliveries": [
        {"contact_name": "Gita", "contact_phone": "+9779841000002", "channel": "sms", "status": "sent"}]}).status_code == 204
    assert client.put(f"/alerts/{aid}/audio/0", params={"recorded_at": "2026-12-16T10:00:00Z"},
                      content=b"abc", headers={**svc, "Content-Type": "audio/mp4"}).status_code == 204
    # ...and the app sees the same alert
    assert client.get("/alerts/active", headers=me).json()[0]["id"] == aid

    # but nothing else
    assert client.post("/alerts", headers=svc, json={"kind": "share", "trigger": "manual",
                                                     "duration_minutes": 30}).status_code == 403
    assert client.get("/alerts", headers=svc).status_code == 401
    assert client.get("/me", headers=svc).status_code == 401
    assert client.post(f"/alerts/{aid}/end", headers=svc).status_code == 401

    # a wrong key, and a revoked key, are refused
    assert client.post("/alerts", headers={"X-SOS-Key": "nope"}, json={"kind": "sos"}).status_code == 401
    assert client.delete("/me/sos-key", headers=svc).status_code == 204
    assert client.post(f"/alerts/{aid}/locations", headers=svc,
                       json={"points": [{"lat": 1, "lng": 1}]}).status_code == 401
