package com.safeher.safeher

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.sqrt

/**
 * Keeps SOS triggers working while SafeHer is closed or the screen is off:
 * - shake the phone hard 5 times, or
 * - press the power button 4 times quickly, or
 * - a check-in timer runs out without her tapping "I'm safe" (30 s countdown).
 *
 * If the app is on screen, the trigger is handed to it (its own countdown screen runs).
 * Otherwise the service runs a 5 s countdown in a notification (Cancel / Send now), then
 * texts every trusted contact from the SIM with the location, and calls the chosen
 * contact. The app later turns this into a live-tracking alert on the server.
 *
 * Android requires the permanent notification for a service like this, and the shake
 * listener keeps the CPU awake, which costs battery; the settings screen says so.
 */
class GuardService : Service(), SensorEventListener {

    companion object {
        const val SHAKE_COUNT = 5
        const val SHAKE_WINDOW_MS = 3000L
        const val ACTION_SYNC = "com.safeher.safeher.GUARD_SYNC"
        const val ACTION_CANCEL = "com.safeher.safeher.GUARD_CANCEL"
        const val ACTION_SEND_NOW = "com.safeher.safeher.GUARD_SEND_NOW"
        const val ACTION_CHECKIN_SAFE = "com.safeher.safeher.CHECKIN_SAFE"
        const val ACTION_CHECKIN_EXTEND = "com.safeher.safeher.CHECKIN_EXTEND"
        const val ACTION_RECORD_START = "com.safeher.safeher.RECORD_START"
        const val ACTION_SIREN = "com.safeher.safeher.SIREN"
        const val EXTRA_FROM_UI = "from_ui"
        private const val GUARD_ID = 41
        private const val SOS_ID = 42
        private const val COUNTDOWN_S = 5
        /** Longer for a missed check-in: she may simply have forgotten. */
        private const val CHECKIN_COUNTDOWN_S = 30

        @Volatile var running = false
            private set

        /** Starts or stops the service to match the saved settings. */
        fun sync(ctx: Context, fromUi: Boolean) {
            val store = GuardStore(ctx)
            val i = Intent(ctx, GuardService::class.java).setAction(ACTION_SYNC).putExtra(EXTRA_FROM_UI, fromUi)
            if (store.wanted || store.pending != null || store.uplinkAlertId != null) {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i) else ctx.startService(i)
                } catch (_: Exception) {
                    // Android refused a background start; it is retried when the app next opens.
                }
            } else if (running) {
                ctx.stopService(Intent(ctx, GuardService::class.java))
            }
        }

        /** Starts audio recording inside the service, so it continues with the app closed. */
        fun startRecording(ctx: Context) {
            val i = Intent(ctx, GuardService::class.java).setAction(ACTION_RECORD_START).putExtra(EXTRA_FROM_UI, true)
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i) else ctx.startService(i)
            }
        }

        fun clearSosNotification(ctx: Context) =
            ctx.getSystemService(NotificationManager::class.java).cancel(SOS_ID)
    }

    private lateinit var store: GuardStore
    private lateinit var uplink: SosUplink
    private val main = Handler(Looper.getMainLooper())
    private var sensors: SensorManager? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var screenReceiver: BroadcastReceiver? = null

    // shake: SHAKE_COUNT hard jolts within SHAKE_WINDOW_MS. Five (not three) so walking,
    // running or a bag being dropped doesn't start a countdown; 3 s leaves time for five.
    private val peaks = ArrayDeque<Long>()
    private var cooldownUntil = 0L
    private val gravity = FloatArray(3)
    private var useLinear = true

    // power button: 4 screen on/off changes within 3 s
    private val presses = ArrayDeque<Long>()

    private var countdownLeft = 0
    private var countdownTotal = COUNTDOWN_S
    // Separate from [main]: cancelling a countdown must not cancel the check-in timer.
    private val checkInHandler = Handler(Looper.getMainLooper())
    private var checkInLock: PowerManager.WakeLock? = null
    private var countdownKind = ""
    private var sending = false
    /** Android lets this service use the microphone (it was started from the app screen). */
    private var micAllowed = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        store = GuardStore(this)
        uplink = SosUplink(this, store)
        AudioRecorder.onClipFinished = { uplink.kick() }
        createChannels()
        running = true
        main.postDelayed(bloodTick, 20_000)
    }

    // While the service runs anyway, check blood requests every 3 minutes (WorkManager
    // alone can only do every 15), so a critical request reaches donors quickly.
    private val bloodIo = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val bloodTick = object : Runnable {
        override fun run() {
            val app = applicationContext
            bloodIo.execute { BloodAlerts.check(app) }
            main.postDelayed(this, 180_000)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Must be called within seconds of startForegroundService, whatever happens next.
        goForeground(intent?.getBooleanExtra(EXTRA_FROM_UI, false) ?: false)
        when (intent?.action) {
            ACTION_CANCEL -> cancelCountdown()
            ACTION_SEND_NOW -> if (countdownLeft > 0) fire(countdownKind)
            ACTION_RECORD_START -> if (micAllowed) {
                AudioRecorder.start(this)
                AudioRecorder.sessionId?.let { if (store.uplinkAlertId != null) store.uplinkSession = it }
            }
            ACTION_SIREN -> if (Siren.on) Siren.stop(this) else Siren.start(this)
            ACTION_CHECKIN_SAFE -> {
                store.checkInDeadline = null
                if (countdownKind == "timer") cancelCountdown()
                MainActivity.dispatchCheckInChanged()
            }
            ACTION_CHECKIN_EXTEND -> {
                val base = maxOf(store.checkInDeadline ?: 0L, System.currentTimeMillis())
                store.checkInDeadline = base + 15 * 60_000L
                if (countdownKind == "timer") cancelCountdown()
                MainActivity.dispatchCheckInChanged()
            }
        }
        applySettings()
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        stopShake()
        stopPower()
        stopCheckIn()
        uplink.stop()
        AudioRecorder.onClipFinished = null
        AudioRecorder.stop()
        main.removeCallbacksAndMessages(null)
        bloodIo.shutdown()
        super.onDestroy()
    }

    // --- foreground notification ---------------------------------------------------

    private fun goForeground(fromUi: Boolean) {
        val n = guardNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // With the location type, the SOS can read GPS even while the app is closed.
            // Android only allows it when started from the app or with "all the time" access.
            val withLocation = granted(Manifest.permission.ACCESS_FINE_LOCATION) &&
                (fromUi || granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
            // The microphone type can only be added while the app is on screen (Android
            // rule); once added it stays until the service stops, so a closed-app SOS can
            // record too. After a reboot it is missing until SafeHer is opened once.
            val withMic = AudioRecorder.hasPermission(this) && (fromUi || micAllowed)
            val special = ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            var type = special
            if (withLocation) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            if (withMic) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            micAllowed = try {
                startForeground(GUARD_ID, n, type)
                withMic
            } catch (_: Exception) {
                try {
                    startForeground(GUARD_ID, n, if (withMic) special or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else special)
                    withMic
                } catch (_: Exception) {
                    startForeground(GUARD_ID, n, special)
                    false
                }
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val withMic = AudioRecorder.hasPermission(this) && (fromUi || micAllowed)
            var type = 0
            if (granted(Manifest.permission.ACCESS_FINE_LOCATION)) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            if (withMic) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            micAllowed = withMic
            if (type == 0) startForeground(GUARD_ID, n) else startForeground(GUARD_ID, n, type)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
            micAllowed = AudioRecorder.hasPermission(this) // no background mic limits before Android 11
            startForeground(GUARD_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            micAllowed = AudioRecorder.hasPermission(this)
            startForeground(GUARD_ID, n)
        }
    }

    private fun guardNotification(): Notification {
        val ways = listOfNotNull(
            if (store.shake) "shake $SHAKE_COUNT times" else null,
            if (store.power) "press power 4 times" else null,
        ).joinToString(" or ")
        val due = store.checkInDeadline
        val b = builder("guard")
            .setSmallIcon(R.drawable.ic_stat_safeher)
            .setOngoing(true)
            .setContentIntent(openApp())
        if (AudioRecorder.running) {
            b.setContentTitle("SOS active · recording sound")
                .setContentText("Clips are shared with your contacts. Tap to open SafeHer.")
        } else if (due != null) {
            val at = java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT).format(java.util.Date(due))
            b.setContentTitle("Check-in due at $at")
                .setContentText("If you don't tap I'm safe by then, SOS goes to your contacts.")
                .addAction(Notification.Action.Builder(null, "I'm safe", serviceIntent(ACTION_CHECKIN_SAFE)).build())
                .addAction(Notification.Action.Builder(null, "+15 min", serviceIntent(ACTION_CHECKIN_EXTEND)).build())
        } else {
            b.setContentTitle("SafeHer is ready")
                .setContentText(if (ways.isEmpty()) "Protection is on" else "In danger: $ways")
        }
        return b.build()
    }

    private fun applySettings() {
        if (store.uplinkAlertId != null) uplink.start() else uplink.stop()
        if (!store.wanted && store.pending == null && countdownLeft == 0 && !sending && !AudioRecorder.running &&
            store.uplinkAlertId == null && !Siren.on) {
            stopSelf()
            return
        }
        if (store.shake && store.signedIn) startShake() else stopShake()
        if (store.power && store.signedIn) startPower() else stopPower()
        if (store.checkInDeadline != null && store.signedIn) startCheckIn() else stopCheckIn()
        if (countdownLeft == 0 && !sending) {
            getSystemService(NotificationManager::class.java).notify(GUARD_ID, guardNotification())
        }
    }

    // --- shake -------------------------------------------------------------------------

    @SuppressLint("WakelockTimeout")
    private fun startShake() {
        if (sensors != null) return
        val sm = getSystemService(SensorManager::class.java) ?: return
        val linear = sm.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        val sensor = linear ?: sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
        useLinear = linear != null
        sm.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
        sensors = sm
        // Without this, sensor events stop a few seconds after the screen turns off.
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SafeHer:shake")
            .apply { setReferenceCounted(false); acquire() }
    }

    private fun stopShake() {
        sensors?.unregisterListener(this)
        sensors = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    override fun onSensorChanged(e: SensorEvent) {
        val (x, y, z) = if (useLinear) Triple(e.values[0], e.values[1], e.values[2]) else {
            for (i in 0..2) gravity[i] = 0.8f * gravity[i] + 0.2f * e.values[i]
            Triple(e.values[0] - gravity[0], e.values[1] - gravity[1], e.values[2] - gravity[2])
        }
        val g = sqrt(x * x + y * y + z * z)
        val now = SystemClock.elapsedRealtime()
        if (g < 22f || now < cooldownUntil) return
        if (peaks.isNotEmpty() && now - peaks.last() < 250) return // same jolt
        peaks.addLast(now)
        while (peaks.isNotEmpty() && now - peaks.first() > SHAKE_WINDOW_MS) peaks.removeFirst()
        if (peaks.size >= SHAKE_COUNT) {
            peaks.clear()
            cooldownUntil = now + 10_000
            trigger("shake")
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    // --- power button --------------------------------------------------------------------

    private fun startPower() {
        if (screenReceiver != null) return
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                val now = SystemClock.elapsedRealtime()
                presses.addLast(now)
                while (presses.isNotEmpty() && now - presses.first() > 3000) presses.removeFirst()
                if (presses.size >= 4 && now >= cooldownUntil) {
                    presses.clear()
                    cooldownUntil = now + 10_000
                    trigger("power")
                }
            }
        }
        val f = IntentFilter().apply { addAction(Intent.ACTION_SCREEN_ON); addAction(Intent.ACTION_SCREEN_OFF) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) registerReceiver(r, f, Context.RECEIVER_NOT_EXPORTED)
        else @Suppress("UnspecifiedRegisterReceiverFlag") registerReceiver(r, f)
        screenReceiver = r
    }

    private fun stopPower() {
        screenReceiver?.let { runCatching { unregisterReceiver(it) } }
        screenReceiver = null
        presses.clear()
    }

    // --- check-in timer -----------------------------------------------------------------

    private val checkInTick = object : Runnable {
        override fun run() {
            val due = store.checkInDeadline ?: return stopCheckIn()
            val left = due - System.currentTimeMillis()
            if (left <= 0) {
                store.checkInDeadline = null
                stopCheckIn()
                MainActivity.dispatchCheckInChanged()
                trigger("timer")
                applySettings()
                return
            }
            checkInHandler.postDelayed(this, minOf(left, 30_000L))
        }
    }

    @SuppressLint("WakelockTimeout")
    private fun startCheckIn() {
        // Handler delays stop while the CPU sleeps; the wake lock keeps the timer honest.
        if (checkInLock == null) {
            checkInLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SafeHer:checkin")
                .apply { setReferenceCounted(false); acquire() }
        }
        checkInHandler.removeCallbacks(checkInTick)
        checkInHandler.post(checkInTick)
    }

    private fun stopCheckIn() {
        checkInHandler.removeCallbacks(checkInTick)
        checkInLock?.let { if (it.isHeld) it.release() }
        checkInLock = null
    }

    // --- trigger -> countdown -> SOS --------------------------------------------------------

    private fun trigger(kind: String) {
        if (store.appSosActive || store.pending != null || countdownLeft > 0 || sending) return
        // App on screen: it shows its own countdown. A missed check-in always uses the
        // longer notification countdown here.
        if (kind != "timer" && MainActivity.dispatchTrigger(kind)) return
        if (store.contacts.isEmpty()) {
            showSos("SafeHer: no trusted contacts", "Add a contact in SafeHer so SOS has someone to alert.", false)
            return
        }
        countdownKind = kind
        countdownTotal = if (kind == "timer") CHECKIN_COUNTDOWN_S else COUNTDOWN_S
        countdownLeft = countdownTotal
        tick()
    }

    private fun tick() {
        if (countdownLeft <= 0) return
        vibrate(400)
        val n = store.contacts.size
        val title = "Sending SOS in $countdownLeft s"
        val why = when (countdownKind) {
            "power" -> "Power button pressed"
            "timer" -> "Check-in time is up"
            else -> "Shake detected"
        }
        val nb = builder("sos_countdown")
            .setSmallIcon(R.drawable.ic_stat_safeher)
            .setContentTitle(title)
            .setContentText("$why. $n contact${if (n == 1) "" else "s"} will get your location. Tap Cancel if you're safe.")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(countdownLeft < countdownTotal)
            .addAction(Notification.Action.Builder(null, "Cancel", serviceIntent(ACTION_CANCEL)).build())
            .addAction(Notification.Action.Builder(null, "Send now", serviceIntent(ACTION_SEND_NOW)).build())
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) @Suppress("DEPRECATION") nb.setPriority(Notification.PRIORITY_MAX)
        getSystemService(NotificationManager::class.java).notify(SOS_ID, nb.build())
        main.postDelayed({
            if (countdownLeft <= 0) return@postDelayed
            countdownLeft -= 1
            if (countdownLeft == 0) fire(countdownKind) else tick()
        }, 1000)
    }

    private fun cancelCountdown() {
        if (countdownLeft == 0) return
        countdownLeft = 0
        main.removeCallbacksAndMessages(null)
        clearSosNotification(this)
        applySettings()
    }

    // One SOS at a time: what has happened so far.
    private var record: JSONObject? = null
    private var smsDone = false
    private var smsStarted = false
    private var createTries = 0

    private fun fire(kind: String) {
        countdownLeft = 0
        main.removeCallbacksAndMessages(null)
        if (sending) return
        sending = true
        smsDone = false
        smsStarted = false
        createTries = 0
        val contacts = store.contacts
        val rec = JSONObject().put("startedAt", System.currentTimeMillis()).put("trigger", kind)
            .put("online", store.online)
            .put("deliveries", JSONArray(contacts.map { JSONObject().put("name", it.name).put("phone", it.phone).put("status", "sending") }))
        record = rec
        store.pending = rec
        showSos("Sending SOS…", "Getting your location and texting your contacts.", false)
        vibrate(1000)
        if (store.recordAudio && micAllowed && AudioRecorder.start(this)) {
            rec.put("recording", true)
            getSystemService(NotificationManager::class.java).notify(GUARD_ID, guardNotification())
        }
        if (store.autoSiren) Siren.start(this)

        Emergency.locate(this, 8_000) { loc ->
            if (loc != null) rec.put("lat", loc.latitude).put("lng", loc.longitude)
                .put("accuracy", loc.accuracy.toDouble()).put("fixTime", loc.time)
            store.pending = rec
            uplink.seed(loc)
            if (store.online) {
                createAlert(kind, loc)
                // A sleeping server can take ~50 s to answer: SMS goes out after 8 s at most,
                // and the live link follows in a second SMS when the server is reached.
                main.postDelayed({ sendSos(loc) }, 8_000)
            } else {
                sendSos(loc)
            }
        }
    }

    /** Creates the live-tracking alert with this phone's SOS key; retries while offline. */
    private fun createAlert(kind: String, loc: Location?) {
        val body = JSONObject().put("kind", "sos").put("trigger", kind)
        if (loc != null) body.put("location", SosUplink.point(loc))
        createTries += 1
        ServerClient.async(store, "POST", "/alerts", body) { r ->
            val rec = record ?: return@async
            val json = r.json
            if (r.ok && json != null) {
                val id = json.getString("id")
                val url = json.getString("share_url")
                rec.put("alertId", id).put("shareUrl", url)
                store.pending = rec
                uplink.attach(id, url, AudioRecorder.sessionId, track = true)
                if (!smsStarted) sendSos(loc) // within 8 s: the first SMS carries the link
                else textLiveLink(url)
                if (smsDone) reportDeliveries()
                MainActivity.dispatchNativeSos()
            } else if (r.status == 0 || r.status >= 500) {
                // Offline or server waking up: keep trying for ~15 minutes.
                if (createTries < 60) main.postDelayed({ createAlert(kind, loc) }, 15_000)
                else { rec.put("online", false); store.pending = rec }
            } else {
                // 401 (key revoked) / 409 etc.: the app will create it when opened.
                rec.put("online", false)
                store.pending = rec
            }
        }
    }

    private fun sendSos(loc: Location?) {
        if (smsStarted) return
        smsStarted = true
        val rec = record ?: return
        val contacts = store.contacts
        val message = sosMessage(loc, rec.optString("shareUrl").ifEmpty { null })
        val results = arrayOfNulls<JSONObject>(contacts.size)
        var left = contacts.size
        if (left == 0) return afterSms(rec, emptyList())
        contacts.forEachIndexed { i, c ->
            SmsSender.send(this, c.phone, message) { err ->
                results[i] = JSONObject().put("name", c.name).put("phone", c.phone)
                    .put("status", if (err == null) "sent" else "failed").apply { if (err != null) put("detail", err) }
                left -= 1
                if (left == 0) afterSms(rec, results.filterNotNull())
            }
        }
    }

    private fun textLiveLink(url: String) {
        val msg = "SafeHer: live location for ${store.userName}'s SOS: $url"
        store.contacts.forEach { c -> SmsSender.send(this, c.phone, msg) { } }
    }

    /** SMS and call results go into the alert's history on the server. */
    private fun reportDeliveries() {
        val rec = record ?: return
        val id = rec.optString("alertId").ifEmpty { null } ?: return
        if (rec.optBoolean("reported")) return
        val list = JSONArray()
        val ds = rec.getJSONArray("deliveries")
        for (i in 0 until ds.length()) {
            val d = ds.getJSONObject(i)
            if (d.getString("status") == "sending") continue
            list.put(JSONObject().put("contact_name", d.getString("name")).put("contact_phone", d.getString("phone"))
                .put("channel", "sms").put("status", d.getString("status"))
                .apply { d.optString("detail").ifEmpty { null }?.let { put("detail", it.take(300)) } })
        }
        rec.optString("called").ifEmpty { null }?.let { phone ->
            val name = store.contacts.firstOrNull { it.phone == phone }?.name ?: "Trusted contact"
            list.put(JSONObject().put("contact_name", name).put("contact_phone", phone).put("channel", "call")
                .put("status", "sent").put("detail", "Called automatically"))
        }
        rec.put("reported", true)
        store.pending = rec
        ServerClient.async(store, "POST", "/alerts/$id/deliveries", JSONObject().put("deliveries", list)) { r ->
            if (!r.ok) { rec.put("reported", false); store.pending = rec }
        }
    }

    private fun afterSms(rec: JSONObject, results: List<JSONObject>) {
        rec.put("deliveries", JSONArray(results))
        val sent = results.count { it.getString("status") == "sent" }

        // Open the app (if Android lets it) so the SOS screen is ready when she looks.
        val opened = Settings.canDrawOverlays(this) && runCatching {
            startActivity(Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(MainActivity.EXTRA_NATIVE_SOS, true))
        }.isSuccess

        val phone = store.callPhone
        var called: String? = null
        if (store.autoCall && phone != null) {
            if (Emergency.placeCall(this, phone)) called = phone
        }
        if (called != null) rec.put("called", called)
        store.pending = rec
        smsDone = true
        sending = false
        reportDeliveries()

        val online = rec.has("alertId")
        val text = buildString {
            append(if (sent == results.size) "Texted all $sent contacts" else "Texted $sent of ${results.size} contacts")
            if (called != null) append(" · calling")
            append(
                when {
                    online -> ". Live location and sound are being shared."
                    store.online -> ". Live link follows when the internet connects."
                    opened -> ". Live tracking is starting."
                    else -> ". Tap to start live tracking."
                }
            )
        }
        showSos("SOS sent", text, true)
        MainActivity.dispatchNativeSos()
        applySettings()
    }

    private fun sosMessage(loc: Location?, link: String?): String {
        val b = StringBuilder("SOS from ${store.userName} (SafeHer). ")
        b.append(if (countdownKind == "timer") "I did not check in safely as planned. Please contact me now."
                 else "I need help, please contact me now.")
        if (link != null) b.append("\nLive location: ").append(link)
        if (loc != null) b.append("\nLast seen: ").append(Emergency.mapsLink(loc.latitude, loc.longitude))
        else if (link == null) b.append("\nMy location is not available yet. Please call me.")
        if (loc == null) store.homeArea?.let { b.append("\nI live in ").append(it).append('.') }
        Emergency.battery(this)?.let { b.append("\nPhone battery: $it%") }
        return b.toString()
    }

    // --- helpers -----------------------------------------------------------------------------

    private fun showSos(title: String, text: String, done: Boolean) {
        val n = builder("sos_countdown")
            .setSmallIcon(R.drawable.ic_stat_safeher)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(!done)
            .setContentIntent(openApp(native = true))
            .addAction(Notification.Action.Builder(null, "Siren on / off", serviceIntent(ACTION_SIREN)).build())
            .build()
        getSystemService(NotificationManager::class.java).notify(SOS_ID, n)
    }

    private fun builder(channel: String) =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, channel)
        else @Suppress("DEPRECATION") Notification.Builder(this)

    private fun openApp(native: Boolean = false): PendingIntent {
        val i = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(MainActivity.EXTRA_NATIVE_SOS, native)
        return PendingIntent.getActivity(this, if (native) 2 else 1, i,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun serviceIntent(action: String): PendingIntent {
        val i = Intent(this, GuardService::class.java).setAction(action)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            PendingIntent.getForegroundService(this, action.hashCode(), i, PendingIntent.FLAG_IMMUTABLE)
        else PendingIntent.getService(this, action.hashCode(), i, PendingIntent.FLAG_IMMUTABLE)
    }

    private fun vibrate(ms: Long) {
        val v: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        else @Suppress("DEPRECATION") getSystemService(Vibrator::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) v?.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
        else @Suppress("DEPRECATION") v?.vibrate(ms)
    }

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("guard", "SafeHer protection", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shown while shake / power-button SOS is on"
            setShowBadge(false)
        })
        nm.createNotificationChannel(NotificationChannel("sos_countdown", "Your SOS", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Countdown and status of an SOS you sent"
            enableVibration(false) // the service vibrates itself, once per second
            setSound(null, null)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
    }
}
