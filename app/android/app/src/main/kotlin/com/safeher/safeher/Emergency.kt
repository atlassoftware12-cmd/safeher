package com.safeher.safeher

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.AudioAttributes
import android.os.BatteryManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.telecom.TelecomManager

/** Calls, location and siren: what an SOS needs, usable with or without the app screen. */
object Emergency {

    fun canCall(ctx: Context) =
        ctx.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED

    /**
     * Starts the call directly (no dialer, no tap needed). Telecom shows its own call
     * screen, so this also works from the background service. Returns false if the
     * permission is missing or the phone can't place calls.
     */
    @SuppressLint("MissingPermission")
    fun placeCall(ctx: Context, phone: String): Boolean {
        if (!canCall(ctx)) return false
        return try {
            val tm = ctx.getSystemService(TelecomManager::class.java) ?: return false
            tm.placeCall(Uri.fromParts("tel", phone, null), Bundle())
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun hasLocation(ctx: Context) =
        ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /**
     * A fresh fix within [timeoutMs], else the newest last-known one (or null). With the app
     * closed this needs "Allow all the time" location, or the guard service's location type.
     */
    @SuppressLint("MissingPermission")
    fun locate(ctx: Context, timeoutMs: Long = 8_000, done: (Location?) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        if (!hasLocation(ctx)) {
            main.post { done(null) }
            return
        }
        val lm = ctx.getSystemService(LocationManager::class.java)
        val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
            .filter { runCatching { lm.isProviderEnabled(it) }.getOrDefault(false) }
        var finished = false
        val cancels = mutableListOf<() -> Unit>()

        fun lastKnown(): Location? = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER)
            .mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }
            .maxByOrNull { it.time }

        fun finish(loc: Location?) {
            if (finished) return
            finished = true
            cancels.forEach { runCatching { it() } }
            done(loc ?: lastKnown())
        }

        if (providers.isEmpty()) {
            main.post { finish(null) }
            return
        }
        var pending = providers.size
        var networkFix: Location? = null
        for (p in providers) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val signal = CancellationSignal()
                    cancels += { signal.cancel() }
                    lm.getCurrentLocation(p, signal, ctx.mainExecutor) { loc ->
                        // GPS is more precise: use it as soon as it answers; network only
                        // when GPS has nothing (indoors).
                        if (loc != null && p == LocationManager.GPS_PROVIDER) return@getCurrentLocation finish(loc)
                        if (loc != null) networkFix = loc
                        pending -= 1
                        if (pending == 0) finish(networkFix)
                    }
                    // Network usually answers in ~1 s; give GPS a little longer before settling for it.
                    main.postDelayed({ if (networkFix != null) finish(networkFix) }, timeoutMs / 2)
                } else {
                    val listener = object : LocationListener {
                        override fun onLocationChanged(loc: Location) = finish(loc)
                        @Deprecated("Deprecated in Java")
                        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                        override fun onProviderEnabled(provider: String) {}
                        override fun onProviderDisabled(provider: String) {}
                    }
                    cancels += { lm.removeUpdates(listener) }
                    lm.requestLocationUpdates(p, 0L, 0f, listener, Looper.getMainLooper())
                }
            } catch (_: Exception) {
                pending -= 1
            }
        }
        main.postDelayed({ finish(null) }, timeoutMs)
    }

    /** Battery percentage, or null if the phone doesn't say. Contacts use it to judge urgency. */
    fun battery(ctx: Context): Int? =
        ctx.getSystemService(BatteryManager::class.java)
            ?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)?.takeIf { it in 0..100 }

    fun mapsLink(lat: Double, lng: Double) =
        "https://maps.google.com/?q=${"%.6f".format(java.util.Locale.US, lat)},${"%.6f".format(java.util.Locale.US, lng)}"

    // --- fake incoming call ring --------------------------------------------------------

    private var ring: Ringtone? = null

    /** The phone's real ringtone and vibration, for the fake-call screen. */
    fun fakeRing(ctx: Context, on: Boolean) {
        val vib: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            ctx.getSystemService(VibratorManager::class.java)?.defaultVibrator
        else @Suppress("DEPRECATION") ctx.getSystemService(Vibrator::class.java)
        ring?.stop()
        ring = null
        vib?.cancel()
        if (!on) return
        val uri = RingtoneManager.getActualDefaultRingtoneUri(ctx, RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        ring = RingtoneManager.getRingtone(ctx.applicationContext, uri)?.apply {
            audioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) isLooping = true
            play()
        }
        val pattern = longArrayOf(0, 1000, 1000)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) vib?.vibrate(VibrationEffect.createWaveform(pattern, 0))
        else @Suppress("DEPRECATION") vib?.vibrate(pattern, 0)
    }

    // --- siren -----------------------------------------------------------------------

    private var ringtone: Ringtone? = null
    private var savedVolume: Int? = null

    val sirenOn get() = ringtone?.isPlaying == true

    /** Loud alarm sound on the alarm stream, so it plays even when the phone is on silent. */
    fun startSiren(ctx: Context) {
        if (sirenOn) return
        val uri = RingtoneManager.getActualDefaultRingtoneUri(ctx, RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        val r = RingtoneManager.getRingtone(ctx.applicationContext, uri) ?: return
        r.audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) r.isLooping = true
        val am = ctx.getSystemService(AudioManager::class.java)
        runCatching {
            savedVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
            am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        }
        r.play()
        ringtone = r
    }

    fun stopSiren(ctx: Context) {
        ringtone?.stop()
        ringtone = null
        val v = savedVolume ?: return
        savedVolume = null
        runCatching { ctx.getSystemService(AudioManager::class.java).setStreamVolume(AudioManager.STREAM_ALARM, v, 0) }
    }
}
