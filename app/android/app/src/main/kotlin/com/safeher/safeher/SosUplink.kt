package com.safeher.safeher

import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Keeps an active SOS up to date on the server from the background service, so it works
 * with SafeHer closed: posts new GPS fixes, uploads each finished audio clip, and after
 * the first clip (10 s) texts every contact a link where they can hear it.
 * Used for SOS started in the app too (the app hands over the alert id).
 */
class SosUplink(private val ctx: Context, private val store: GuardStore) {
    private val handler = Handler(Looper.getMainLooper())
    private var busy = false
    private var lastFix: Location? = null
    private var postedFixAt = 0L
    private var listener: LocationListener? = null
    private var running = false

    val active get() = store.uplinkAlertId != null

    fun attach(alertId: String, shareUrl: String, session: String?, track: Boolean) {
        if (store.uplinkAlertId != alertId) {
            store.uplinkUploaded = emptySet()
            store.uplinkAudioSmsSent = false
        }
        store.uplinkAlertId = alertId
        store.uplinkShareUrl = shareUrl
        if (session != null) store.uplinkSession = session
        store.uplinkTracking = track
        running = false
        start()
    }

    fun start() {
        if (!active) return stop()
        if (store.uplinkTracking) startTracking()
        if (running) return
        running = true
        handler.removeCallbacks(tick)
        handler.post(tick)
    }

    /** A clip just finished: send it now rather than on the next tick. */
    fun kick() {
        if (!running) return
        handler.removeCallbacks(tick)
        handler.post(tick)
    }

    fun stop() {
        running = false
        handler.removeCallbacks(tick)
        stopTracking()
    }

    private val tick = object : Runnable {
        override fun run() {
            pump()
            if (running) handler.postDelayed(this, 15_000)
        }
    }

    private fun pump() {
        val id = store.uplinkAlertId ?: return stop()
        if (busy) return
        busy = true
        postLocation(id) { ok -> if (ok) uploadClips(id) { busy = false } else busy = false }
    }

    private fun gone(r: ServerClient.Result) = r.status == 401 || r.status == 404 || r.status == 409

    /** The alert was ended (in the app) or the key revoked: stop sending. */
    private fun finish() {
        stop()
        store.clearUplink()
    }

    private fun postLocation(id: String, next: (Boolean) -> Unit) {
        val fix = lastFix
        if (fix == null || fix.time <= postedFixAt) return next(true)
        val body = JSONObject().put("points", JSONArray().put(point(fix)))
        ServerClient.async(store, "POST", "/alerts/$id/locations", body) { r ->
            if (r.ok) postedFixAt = fix.time
            if (gone(r)) { finish(); next(false) } else next(true)
        }
    }

    private fun uploadClips(id: String, done: () -> Unit) {
        val session = store.uplinkSession
        val dir = session?.let { File(File(ctx.filesDir, "recordings"), it) }
        val uploaded = store.uplinkUploaded
        val clip = dir?.listFiles { f -> f.name.endsWith(".m4a") && f.length() > 0 && !AudioRecorder.isCurrent(f) && f.name !in uploaded }
            ?.minByOrNull { it.name }
            ?: return done()
        val seq = clip.name.removePrefix("clip-").removeSuffix(".m4a").toIntOrNull() ?: return done()
        val dur = AudioRecorder.durationMs(clip)
        val at = iso(clip.lastModified() - dur)
        ServerClient.async(store, "PUT", "/alerts/$id/audio/$seq?recorded_at=$at&duration_ms=$dur",
            file = clip, contentType = "audio/mp4") { r ->
            when {
                r.ok -> {
                    store.uplinkUploaded = uploaded + clip.name
                    if (!store.uplinkAudioSmsSent) textAudioLink()
                    uploadClips(id, done) // next one, if any
                }
                gone(r) -> { finish(); done() }
                else -> done() // offline: try again on the next tick
            }
        }
    }

    /** Once per SOS, right after the first (10 s) clip is on the server. */
    private fun textAudioLink() {
        val url = store.uplinkShareUrl ?: return
        store.uplinkAudioSmsSent = true
        val msg = "SafeHer: listen to the sound recorded around ${store.userName} just now, " +
            "and see the live location: $url"
        store.contacts.forEach { c -> SmsSender.send(ctx, c.phone, msg) { } }
    }

    // --- GPS while the app is closed -------------------------------------------------------

    @SuppressLint("MissingPermission")
    private fun startTracking() {
        if (listener != null) return
        val lm = ctx.getSystemService(LocationManager::class.java) ?: return
        val l = object : LocationListener {
            override fun onLocationChanged(loc: Location) {
                val prev = lastFix
                if (prev == null || loc.time > prev.time) lastFix = loc
            }
            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }
        var any = false
        for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            try {
                lm.requestLocationUpdates(p, 10_000L, 10f, l, Looper.getMainLooper())
                any = true
            } catch (_: Exception) {}
        }
        if (any) listener = l
    }

    private fun stopTracking() {
        val l = listener ?: return
        runCatching { ctx.getSystemService(LocationManager::class.java)?.removeUpdates(l) }
        listener = null
    }

    fun seed(loc: Location?) {
        if (loc != null && (lastFix == null || loc.time > lastFix!!.time)) lastFix = loc
    }

    companion object {
        fun iso(ms: Long): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
            .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date(ms))

        fun point(l: Location): JSONObject = JSONObject().put("lat", l.latitude).put("lng", l.longitude)
            .put("accuracy", l.accuracy.toDouble()).put("recorded_at", iso(l.time))
    }
}
