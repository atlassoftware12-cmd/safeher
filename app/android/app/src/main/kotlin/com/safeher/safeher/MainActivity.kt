package com.safeher.safeher

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        const val EXTRA_NATIVE_SOS = "native_sos"
        private var channel: MethodChannel? = null
        /** A notification asked to open a tab ("blood"); the app takes it when ready. */
        @Volatile private var pendingTab: String? = null
        @Volatile private var onScreen = false

        /** Hands a shake / power trigger to the app if it is on screen. Returns false if it isn't. */
        fun dispatchTrigger(kind: String): Boolean {
            val ch = channel ?: return false
            if (!onScreen) return false
            Handler(Looper.getMainLooper()).post { ch.invokeMethod("onTrigger", kind) }
            return true
        }

        /** The check-in timer was stopped, extended or ran out from the notification. */
        fun dispatchCheckInChanged() {
            val ch = channel ?: return
            Handler(Looper.getMainLooper()).post { ch.invokeMethod("onCheckInChanged", null) }
        }

        /** Tells a running app that the service sent an SOS, so it can start live tracking. */
        fun dispatchNativeSos() {
            val ch = channel ?: return
            Handler(Looper.getMainLooper()).post { ch.invokeMethod("onNativeSos", null) }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannel()
        showOverLockIfSos(intent)
        pendingTab = intent?.getStringExtra(BloodAlerts.EXTRA_OPEN)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        showOverLockIfSos(intent)
        if (intent.getBooleanExtra(EXTRA_NATIVE_SOS, false)) dispatchNativeSos()
        intent.getStringExtra(BloodAlerts.EXTRA_OPEN)?.let { tab ->
            pendingTab = null
            channel?.invokeMethod("onOpenTab", tab) ?: run { pendingTab = tab }
        }
    }

    override fun onResume() {
        super.onResume()
        onScreen = true
    }

    override fun onPause() {
        onScreen = false
        super.onPause()
    }

    override fun onDestroy() {
        if (isFinishing) channel = null
        super.onDestroy()
    }

    /** Opened by an SOS: show over the lock screen so she doesn't have to unlock first. */
    private fun showOverLockIfSos(i: Intent?) {
        if (i?.getBooleanExtra(EXTRA_NATIVE_SOS, false) != true) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeher/native")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "canSendSms" -> result.success(SmsSender.canSend(this))
                "sendSms" -> {
                    val phone = call.argument<String>("phone")
                    val message = call.argument<String>("message")
                    if (phone == null || message == null) result.error("args", "phone and message required", null)
                    else SmsSender.send(this, phone, message) { err ->
                        if (err == null) result.success("sent") else result.error("send_failed", err, null)
                    }
                }
                "placeCall" -> result.success(Emergency.placeCall(this, call.argument<String>("phone") ?: ""))
                "mapsConfigured" -> result.success(mapsKeyConfigured())
                "syncGuard" -> {
                    @Suppress("UNCHECKED_CAST")
                    GuardStore(this).save(call.arguments as Map<String, Any?>)
                    GuardService.sync(this, fromUi = true)
                    BloodAlerts.schedule(this, true)
                    result.success(null)
                }
                "bloodCheckNow" -> {
                    val app = applicationContext
                    Thread { BloodAlerts.check(app) }.start()
                    result.success(null)
                }
                "takeOpenTab" -> {
                    result.success(pendingTab)
                    pendingTab = null
                }
                "setAppSosActive" -> {
                    GuardStore(this).setAppSosActive(call.arguments as Boolean)
                    result.success(null)
                }
                "takeNativeSos" -> result.success(GuardStore(this).pending?.toString())
                "clearNativeSos" -> {
                    GuardStore(this).pending = null
                    GuardService.clearSosNotification(this)
                    GuardService.sync(this, fromUi = true)
                    result.success(null)
                }
                "signOut" -> {
                    BloodAlerts.schedule(this, false)
                    GuardStore(this).clear()
                    GuardService.clearSosNotification(this)
                    GuardService.sync(this, fromUi = true)
                    result.success(null)
                }
                "guardRunning" -> result.success(GuardService.running)
                "siren" -> {
                    if (call.arguments as Boolean) Siren.start(this) else Siren.stop(this)
                    result.success(Siren.on)
                }
                "sirenOn" -> result.success(Siren.on)
                "hasSosKey" -> result.success(GuardStore(this).sosKey != null)
                "sosKey" -> result.success(GuardStore(this).sosKey)
                "setSosKey" -> {
                    GuardStore(this).sosKey = call.arguments as String?
                    result.success(null)
                }
                "attachAlert" -> {
                    // An SOS created in the app: the service sends its audio from now on.
                    val store = GuardStore(this)
                    val id = call.argument<String>("id")!!
                    if (store.uplinkAlertId != id) {
                        store.uplinkUploaded = emptySet()
                        store.uplinkAudioSmsSent = false
                    }
                    store.uplinkAlertId = id
                    store.uplinkShareUrl = call.argument<String>("shareUrl")
                    AudioRecorder.sessionId?.let { store.uplinkSession = it }
                    GuardService.sync(this, fromUi = true)
                    result.success(null)
                }
                "endUplink" -> {
                    AudioRecorder.stop()
                    Siren.stop(this)
                    GuardStore(this).clearUplink()
                    GuardService.sync(this, fromUi = true)
                    result.success(null)
                }
                "battery" -> result.success(Emergency.battery(this))
                "startRecording" -> {
                    if (!AudioRecorder.hasPermission(this)) result.success(false)
                    else { GuardService.startRecording(this); result.success(true) }
                }
                "stopRecording" -> {
                    AudioRecorder.stop()
                    GuardService.sync(this, fromUi = true)
                    result.success(null)
                }
                "recordingRunning" -> result.success(AudioRecorder.running)
                "latestRecording" -> result.success(AudioRecorder.latestClips(this)?.toString())
                "recordings" -> result.success(AudioRecorder.sessions(this).toString())
                "deleteRecording" -> result.success(AudioRecorder.deleteSession(this, call.arguments as String))
                "saveRecording" -> result.success(AudioRecorder.saveToDownloads(this, call.arguments as String))
                "playClip" -> {
                    val ok = AudioRecorder.play(call.arguments as String) {
                        channel?.invokeMethod("onPlaybackDone", null)
                    }
                    result.success(ok)
                }
                "stopClip" -> { AudioRecorder.stopPlayback(); result.success(null) }
                "shareWhatsApp" -> {
                    // WhatsApp's own chat picker with the message filled in: pick several
                    // people or a family group, then tap send. (WhatsApp has no silent-send API.)
                    val text = call.arguments as String
                    val sent = listOf("com.whatsapp", "com.whatsapp.w4b").any { pkg ->
                        runCatching {
                            startActivity(Intent(Intent.ACTION_SEND).setType("text/plain")
                                .putExtra(Intent.EXTRA_TEXT, text).setPackage(pkg))
                        }.isSuccess
                    }
                    result.success(sent)
                }
                "startCheckIn" -> {
                    val minutes = (call.arguments as Number).toLong()
                    GuardStore(this).checkInDeadline = System.currentTimeMillis() + minutes * 60_000L
                    GuardService.sync(this, fromUi = true)
                    result.success(GuardStore(this).checkInDeadline)
                }
                "stopCheckIn" -> {
                    GuardStore(this).checkInDeadline = null
                    GuardService.sync(this, fromUi = true)
                    result.success(null)
                }
                "checkInDeadline" -> result.success(GuardStore(this).checkInDeadline)
                "fakeRing" -> {
                    Emergency.fakeRing(this, call.arguments as Boolean)
                    result.success(null)
                }
                "showOverLock" -> {
                    // Fake call: show over the lock screen, wake the screen, and come to the front.
                    val on = call.arguments as Boolean
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                        setShowWhenLocked(on)
                        setTurnScreenOn(on)
                    }
                    if (on && !onScreen && android.provider.Settings.canDrawOverlays(this)) {
                        runCatching {
                            startActivity(Intent(this, MainActivity::class.java)
                                .addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_NEW_TASK))
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun mapsKeyConfigured(): Boolean {
        val info = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        return !info.metaData?.getString("com.google.android.geo.API_KEY").isNullOrBlank()
    }

    /** High-importance channel so an incoming SOS push sounds and shows as a heads-up. */
    private fun createAlertChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel("sos_alerts", "SOS alerts", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Alerts from people who added you as a trusted contact"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            )
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
