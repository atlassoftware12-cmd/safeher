# SafeHer

An Android app for women's safety. One tap sends an SOS by SMS with a live-location link to trusted contacts, and the user can share her live location on a trip.

```
soscode/
├── backend/   FastAPI + PostgreSQL API, and the public live-tracking page
└── app/       Flutter Android app
```

## Stack: why each piece

| Choice | Why |
|---|---|
| Flutter (Dart) | One codebase with native-quality UI, and direct access to Android APIs (SMS, sensors, foreground services). |
| FastAPI | Typed request checking (Pydantic) and automatic OpenAPI docs at `/docs`, with very little code. |
| PostgreSQL | Relational data with foreign keys and constraints, so contacts, alerts and deliveries stay consistent. |
| SQLAlchemy 2 + Alembic | Typed models, plus versioned schema migrations instead of hand-run SQL. |
| JWT (access + rotating refresh) | Stateless API auth. The 30-min access token is renewed silently, so nobody is signed out mid-emergency. |
| REST | The app only needs simple resources (contacts, alerts); nothing calls for GraphQL or WebSockets. |
| Google Maps | The in-app map, and the map links in SMS that every phone can open. |
| Geolocator | GPS fixes, plus continuous tracking through an Android foreground service while the screen is off. |
| Firebase Cloud Messaging | Instant push to contacts who also have SafeHer. |
| **Device SMS** (Android `SmsManager`) | Reaches **every** contact with **no internet** and no paid SMS gateway. |

## Corrections to the original plan

1. **"SOS sends location by push/SMS"**: push only reaches people who have the app installed. SMS is the main channel. It is sent from the user's own SIM, so it works with no mobile data and costs nothing to run. Push is an extra channel for contacts who also use SafeHer. A server-side SMS gateway (Twilio, Sparrow SMS) would cost money and still fail when the user has no internet.
2. **A Google Maps link alone isn't "live"**: `maps.google.com/?q=lat,lng` is a single point in time. SOS creates a private tracking page (`/t/<256-bit token>`) that contacts can open in any browser. It updates every 10 s and stops showing her location as soon as she taps "I'm safe".
3. **One-tap needs a cancel window**: pocket taps and false shakes are common. The 5-second countdown with a large Cancel button is what makes one-tap SOS safe to ship.
4. **Location stops when the screen turns off**: tracking runs as an Android foreground service. If the app is killed, the active SOS resumes when it is opened again.
5. **No internet at the moment of SOS**: the SMS still goes out with the last GPS position. The app retries the server every 15 s, and once it connects, contacts get a second SMS with the live link.
6. **Phone numbers must be stored in one format** (E.164, `+9779812345678`), or the server can't tell that a contact is also a SafeHer user.
7. **Shake / power-button SOS with the app closed** runs in an Android foreground service (`GuardService.kt`): shake hard 5 times within 3 s, or press power 4 times within 3 s. Android requires its permanent "SafeHer is ready" notification, and the shake listener keeps the CPU awake, which costs battery (the power-button trigger doesn't). With the app closed, the 5 s countdown is a notification with Cancel / Send now, and the phone vibrates every second. Then the service texts every contact from the SIM, calls the chosen contact, and the app picks the SOS up to start live tracking.
8. **Permissions are asked at first launch** on one setup screen (location, location all the time, SMS, phone, notifications, battery, open over other apps), never during an emergency. SMS and calls then go out by themselves; without the permission the app falls back to opening the messaging app or dialer.
9. **Sideloaded APKs:** Android 13+ may block SMS / call permissions for apps installed from a file ("Restricted setting"). Fix: App info → ⋮ → Allow restricted settings, then allow again. The setup screen explains this when it happens.
10. **WhatsApp can't be sent automatically.** WhatsApp has no API that lets another app send messages silently, and driving its screen with an Accessibility service breaks when the phone is locked (the usual shake situation) and violates WhatsApp's terms. So SMS stays the automatic channel, and the SOS screen has **Also send on WhatsApp**: WhatsApp's own picker opens with the SOS message and live link filled in, to send to several people or a family group at once.

## Features

- **SOS**: tap, shake 5×, or press power 4× (the last two also with the app closed). 5 s countdown, then SMS from the SIM to every trusted contact with location and battery level, an automatic call to a chosen contact, and a live-tracking link.
- **Check-in timer**: "check in by 9:30". If she doesn't tap *I'm safe* in time, SOS goes out after a 30 s countdown, even with the app closed. *I'm safe* / *+15 min* are on the notification too.
- **Live location sharing** for a set time (a trip), without an SOS.
- **Fully automatic online, even with the app closed**: the background service has its own *SOS key* (created at sign-in, stored only on the phone, revoked at sign-out; it can only send an SOS and add location, audio and delivery results). So a shake / power / check-in SOS creates the live-tracking alert itself, and if the server answers within 8 s the first SMS already carries the live link (otherwise a second SMS follows when it connects). It keeps posting GPS while the app is closed.
- **Audio recording during SOS**: starts with every SOS (also with the app closed). The first clip is 10 s, then one-minute clips, up to ~15 minutes. Each finished clip is uploaded by the service, and **10 seconds in, every contact gets an SMS with a link to listen** (the tracking page plays the clips). The server deletes the clips when she taps *I'm safe*; her phone keeps them (*Profile → My recordings*: play, save to Downloads/SafeHer for the police, delete). Android silences other apps' microphones during a phone call, so clips are quiet while the automatic call is in progress. After a phone restart, closed-app recording needs SafeHer to be opened once (Android only lets a service use the microphone if the app was on screen when it started).
- **Police siren + "Help! Help!"**: a wailing police-style siren alternating with a loud spoken "Help! Help! Call the police!", at full alarm volume even on silent, with a flashing red/blue screen. From the home screen, the SOS screen, or the SOS notification; optionally automatic with every SOS.
- **Fake incoming call** with the phone's real ringtone, as an excuse to leave.
- **WhatsApp**: one tap to send the SOS message and live link.
- **Country and district with type-ahead**: sign-up and *Edit profile* suggest as you type: "m" lists Mahottari, Makwanpur, Manang, Morang…; "n" lists Nepal, Netherlands, New Zealand…. All 242 countries (from libphonenumber, the same list the server checks numbers against), searchable by name, code (NP) or dialling code (977). Nepal's 77 districts by province, also found by city or old name ("Biratnagar" → Morang, "Kavre" → Kavrepalanchok). Outside Nepal the district is a free-text state / province. The server checks the country and, in Nepal, the district.
- **Phone numbers for any country**: phone fields have a 🇳🇵 +977 code button with country search, so contacts abroad work; numbers are stored in international format.
- **Emergency numbers follow the country**: the police buttons call Nepal Police 100 in Nepal, 999 in the UK, 911 in the US and so on, and 112 (the GSM emergency number) where SafeHer has no specific number.
- **Helplines & nearby**: searchable helplines with one tap to call (Nepal: Police 100, Women helpline 1145, Ambulance 102, Fire 101, Child helpline 1098, Tourist police 1144, Traffic 103; India's set too), and map searches for the nearest police station, hospital and pharmacy.
- **Home district in the SOS when GPS fails**: if there is no location fix, the SMS says "I live in Morang district, Nepal" so contacts know where to start.
- **Blood requests (private)**: anyone can post "B+ blood needed, 2 units at Koshi Hospital" (blood group, units, hospital, district, urgency, optional *needed by* date for planned needs such as a monthly transfusion, and a note). Every user sees the request, **without the name or phone number** of who posted it; locations are rounded to about 1 km. A donor whose group is compatible taps *I can donate*; the requester sees only "A O+ donor" until she taps **Accept**, and only then do the two see each other's name and number. Notifications (with the app closed, no Firebase needed): donors whose group fits hear about requests within 30 km, urgent ones within 100 km, and **critical ones from anywhere**; requesters hear about new offers; donors hear when they are accepted. The phone checks every 3 minutes while the protection service runs, otherwise every 15 minutes (Android's minimum), and on opening the app. The distance is worked out on the phone, so a donor's location is never sent to the server. Max 3 open requests per person; requests close after 7 days or the day after *needed by*.
- **Fast start**: the app opens at once from its saved profile and refreshes in the background, and a Cloudflare timer pings the free Render server every 10 minutes so it never falls asleep (no more 30-60 s wait).
- Call police or any contact directly, alert history, safety tips.
- **Update banner**: the app reads `latest_version` from `config.json` on the download site; when it is newer than the installed build, the home screen shows *SafeHer x.y.z is ready → Update*, which opens the download page. Installing over the old APK keeps the account and contacts (same signing key). Bump `Config.appVersion` with `pubspec.yaml` (a test checks they match) and `latest_version` in `docs/config.json` after each release.
- **How-it-works video** on the download page (`docs/video/`), made from the real app screens.

## Run the backend

```bash
brew install postgresql@17 && brew services start postgresql@17
createdb safeher && createdb safeher_test
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
cp .env.example .env            # set JWT_SECRET and PUBLIC_BASE_URL
.venv/bin/alembic upgrade head
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
.venv/bin/python -m pytest      # integration tests against real Postgres
```

`PUBLIC_BASE_URL` goes into the SMS, so it must be an address your contacts' phones can open: your LAN IP for a demo, or a public HTTPS domain once deployed.

**Push (optional):** in Firebase console → Project settings → Service accounts → Generate key, save the JSON file, then set `FIREBASE_CREDENTIALS_FILE=/path/to/key.json`.

## Run the app

1. Install **Android Studio** (it installs the Android SDK), then run `flutter doctor`.
2. Optional map: add `MAPS_API_KEY=...` (Maps SDK for Android) to `app/android/local.properties`.
3. Optional push: add your Firebase Android app with package `com.safeher.safeher` and put `google-services.json` in `app/android/app/`.
4. Run it on a real phone (the emulator can't send SMS):
   ```bash
   cd app
   flutter run --dart-define=API_BASE_URL=http://<your-mac-LAN-ip>:8000
   flutter test
   ```

Without steps 2 and 3 the app still builds and runs: SOS uses SMS only and the map tab shows coordinates. It tells you which features are off.

## Deployed setup

| Piece | Where |
|---|---|
| Download website | GitHub Pages from `docs/`: https://atlassoftware12-cmd.github.io/safeher/ |
| APK files | GitHub Releases (`SafeHer-arm64.apk`, `SafeHer-arm32.apk`) |
| Backend + Postgres | Render free plan, via `render.yaml` |
| Server address for the app | `docs/config.json`, read by the app on launch |

**Deploy the backend once:** Render → New → Blueprint → choose this repo → Apply. If the URL Render gives is not `https://safeher-api-ut5l.onrender.com`, put the real one in `docs/config.json` and push. Installed apps pick it up on their next launch, without reinstalling.

Render free plan limits: the API sleeps after 15 min idle (the app wakes it at launch; the first request takes ~30–50 s), and the free Postgres database expires 30 days after creation unless you upgrade.

**Release a new APK:** bump `version:` in `app/pubspec.yaml`, then:
```bash
cd app && flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 \
  --dart-define=CONFIG_URL=https://atlassoftware12-cmd.github.io/safeher/config.json \
  --dart-define=API_BASE_URL=https://safeher-api-ut5l.onrender.com
gh release create vX.Y.Z SafeHer-arm64.apk SafeHer-arm32.apk   # after renaming the outputs
```
The signing key is at `~/.safeher-keys/` (not in git). **Back it up.** If it's lost, installed apps can never be updated, only uninstalled and reinstalled.

## API

| Method | Path | |
|---|---|---|
| POST | `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout` | JWT pair, refresh rotation with reuse detection |
| GET/PATCH | `/me` | profile |
| PUT/DELETE | `/me/device-token` | FCM installation ID of this phone |
| GET/POST/PUT/DELETE | `/contacts` | up to 5 trusted contacts |
| POST | `/alerts` | start SOS (`kind=sos`) or live share (`kind=share`, `duration_minutes`) |
| GET | `/alerts`, `/alerts/active`, `/alerts/{id}` | history, resume after restart |
| POST | `/alerts/{id}/locations` | batched GPS points (queued while offline) |
| POST | `/alerts/{id}/deliveries` | SMS/call results reported by the phone |
| POST | `/alerts/{id}/end` | "I'm safe" / stop sharing |
| GET | `/t/{token}`, `/t/{token}/data` | public tracking page for contacts |

## Known limits (say these in your viva)

- Release builds need an HTTPS backend; plain http is allowed only in debug builds.
- Google Play restricts `SEND_SMS` to default SMS apps. That's fine for an academic APK; a Play Store release would need Google's emergency-app exception.
- No login rate limiting yet. Put the API behind a reverse proxy with rate limits before going public.
