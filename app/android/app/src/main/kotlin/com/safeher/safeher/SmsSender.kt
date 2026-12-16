package com.safeher.safeher

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import java.util.concurrent.atomic.AtomicInteger

/**
 * Sends SMS from the phone's own SIM, silently (no messaging app opens), and reports the
 * radio's real result. Used by the app screen and by [GuardService] when the app is closed.
 */
object SmsSender {
    private val ids = AtomicInteger(1)

    fun hasPermission(ctx: Context) =
        ctx.checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

    fun canSend(ctx: Context) = ctx.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY_MESSAGING)

    /** [done] gets null on success, otherwise why it failed. Always called once, on the main thread. */
    fun send(context: Context, phone: String, message: String, done: (String?) -> Unit) {
        val ctx = context.applicationContext
        val main = Handler(Looper.getMainLooper())
        if (!hasPermission(ctx)) {
            main.post { done("SMS permission not granted") }
            return
        }
        val sms = try { manager(ctx) } catch (e: Exception) {
            main.post { done(e.message ?: "SMS not available") }
            return
        }
        val parts = sms.divideMessage(message)
        val action = "${ctx.packageName}.SMS_SENT_${ids.getAndIncrement()}"
        var remaining = parts.size
        var error: String? = null
        var finished = false

        lateinit var receiver: BroadcastReceiver
        fun finish(err: String?) {
            if (finished) return
            finished = true
            try { ctx.unregisterReceiver(receiver) } catch (_: IllegalArgumentException) {}
            done(err)
        }
        receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) {
                if (resultCode != Activity.RESULT_OK && error == null) error = describe(resultCode)
                remaining -= 1
                if (remaining <= 0) finish(error)
            }
        }
        val filter = IntentFilter(action)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ctx.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag") ctx.registerReceiver(receiver, filter)
        }
        val sent = ArrayList<PendingIntent>()
        for (i in parts.indices) {
            val intent = Intent(action).setPackage(ctx.packageName)
            sent.add(PendingIntent.getBroadcast(ctx, ids.getAndIncrement(), intent, PendingIntent.FLAG_IMMUTABLE))
        }
        try {
            sms.sendMultipartTextMessage(phone, null, parts, sent, null)
        } catch (e: Exception) {
            main.post { finish(e.message ?: "Could not send SMS") }
            return
        }
        // No radio answer (e.g. airplane mode on some phones): don't wait forever.
        main.postDelayed({ finish("No response from the network") }, 30_000)
    }

    /**
     * On dual-SIM phones set to "ask every time", the default SmsManager has no SIM and
     * fails silently; pick the first active SIM instead.
     */
    private fun manager(ctx: Context): SmsManager {
        var sub = SubscriptionManager.getDefaultSmsSubscriptionId()
        if (sub == SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
            sub = try {
                ctx.getSystemService(SubscriptionManager::class.java)
                    ?.activeSubscriptionInfoList?.firstOrNull()?.subscriptionId
                    ?: SubscriptionManager.INVALID_SUBSCRIPTION_ID
            } catch (_: SecurityException) {
                SubscriptionManager.INVALID_SUBSCRIPTION_ID
            }
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val base = ctx.getSystemService(SmsManager::class.java)
            if (sub != SubscriptionManager.INVALID_SUBSCRIPTION_ID) base.createForSubscriptionId(sub) else base
        } else {
            @Suppress("DEPRECATION")
            if (sub != SubscriptionManager.INVALID_SUBSCRIPTION_ID) SmsManager.getSmsManagerForSubscriptionId(sub)
            else SmsManager.getDefault()
        }
    }

    private fun describe(code: Int): String = when (code) {
        SmsManager.RESULT_ERROR_NO_SERVICE -> "No mobile network"
        SmsManager.RESULT_ERROR_RADIO_OFF -> "Phone radio is off (airplane mode?)"
        SmsManager.RESULT_ERROR_NULL_PDU -> "Message could not be encoded"
        SmsManager.RESULT_ERROR_GENERIC_FAILURE -> "Network rejected the SMS (check balance)"
        else -> "SMS failed (code $code)"
    }
}
