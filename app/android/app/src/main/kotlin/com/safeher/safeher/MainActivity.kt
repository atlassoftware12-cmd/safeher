package com.safeher.safeher

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicInteger

class MainActivity : FlutterActivity() {
    private val requestIds = AtomicInteger(1)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannel()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeher/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "canSendSms" -> result.success(
                    packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY_MESSAGING)
                )
                "sendSms" -> {
                    val phone = call.argument<String>("phone")
                    val message = call.argument<String>("message")
                    if (phone == null || message == null) result.error("args", "phone and message required", null)
                    else sendSms(phone, message, result)
                }
                "mapsConfigured" -> result.success(mapsKeyConfigured())
                else -> result.notImplemented()
            }
        }
    }

    /** Sends from the user's SIM and reports the radio's real result ("sent" or an error). */
    private fun sendSms(phone: String, message: String, result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.SEND_SMS) != PackageManager.PERMISSION_GRANTED) {
            result.error("permission", "SMS permission not granted", null)
            return
        }
        val sms: SmsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            getSystemService(SmsManager::class.java) else @Suppress("DEPRECATION") SmsManager.getDefault()
        val parts = sms.divideMessage(message)
        val action = "$packageName.SMS_SENT_${requestIds.getAndIncrement()}"
        var remaining = parts.size
        var error: String? = null
        var done = false
        val handler = Handler(Looper.getMainLooper())

        lateinit var receiver: BroadcastReceiver
        fun finish(err: String?) {
            if (done) return
            done = true
            try { unregisterReceiver(receiver) } catch (_: IllegalArgumentException) {}
            if (err == null) result.success("sent") else result.error("send_failed", err, null)
        }
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (resultCode != Activity.RESULT_OK && error == null) error = describe(resultCode)
                remaining -= 1
                if (remaining <= 0) finish(error)
            }
        }
        val filter = IntentFilter(action)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        val sentIntents = ArrayList<PendingIntent>()
        for (i in parts.indices) {
            val intent = Intent(action).setPackage(packageName)
            sentIntents.add(PendingIntent.getBroadcast(this, requestIds.getAndIncrement(), intent, PendingIntent.FLAG_IMMUTABLE))
        }
        try {
            sms.sendMultipartTextMessage(phone, null, parts, sentIntents, null)
        } catch (e: Exception) {
            finish(e.message ?: "Could not send SMS")
            return
        }
        // No radio answer (e.g. airplane mode on some phones): don't leave the app waiting.
        handler.postDelayed({ finish("No response from the network") }, 30_000)
    }

    private fun describe(code: Int): String = when (code) {
        SmsManager.RESULT_ERROR_NO_SERVICE -> "No mobile network"
        SmsManager.RESULT_ERROR_RADIO_OFF -> "Phone radio is off (airplane mode?)"
        SmsManager.RESULT_ERROR_NULL_PDU -> "Message could not be encoded"
        SmsManager.RESULT_ERROR_GENERIC_FAILURE -> "Network rejected the SMS (check balance)"
        else -> "SMS failed (code $code)"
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
