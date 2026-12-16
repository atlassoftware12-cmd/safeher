package com.safeher.safeher

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit

/**
 * Blood request notifications without the app open (and without Firebase).
 *
 * Asks the server "what happened since last time?" with the phone's SOS key, then:
 *  - a new request she can donate to: shown if it is near enough. Distance is worked
 *    out here, so her location never leaves the phone. Critical requests are shown
 *    whatever the distance.
 *  - a donor offered blood for her request: "A donor (O+) can give…"
 *  - her offer was accepted: open the app to see the contact.
 * Runs from WorkManager every 15 minutes, every 3 minutes while the protection
 * service is running, and when the app opens.
 */
object BloodAlerts {
    private const val CHANNEL = "blood"
    private const val WORK = "safeher-blood"
    const val EXTRA_OPEN = "open_tab"

    /** km from her for each urgency; critical has no limit. */
    private val radiusKm = mapOf("normal" to 30.0, "urgent" to 100.0)

    private val lock = Any()

    fun schedule(ctx: Context, on: Boolean) {
        val wm = WorkManager.getInstance(ctx.applicationContext)
        if (!on) {
            wm.cancelUniqueWork(WORK)
            return
        }
        val req = PeriodicWorkRequestBuilder<BloodWorker>(15, TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        wm.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
    }

    /** Runs on a background thread. Returns false if the server could not be reached. */
    fun check(ctx: Context): Boolean = synchronized(lock) {
        val store = GuardStore(ctx)
        if (!store.signedIn || !store.online) return true
        val since = store.bloodSince ?: iso(System.currentTimeMillis() - 60 * 60 * 1000L)
        val r = ServerClient.get(store, "/blood/inbox?since=" + java.net.URLEncoder.encode(since, "UTF-8"))
        if (!r.ok) return r.status in 400..499 // 4xx: nothing to retry
        val box = r.json ?: return false
        val here = lastLocation(ctx)
        createChannel(ctx)

        val reqs = box.optJSONArray("requests")
        for (i in 0 until (reqs?.length() ?: 0)) {
            val q = reqs!!.getJSONObject(i)
            val km = distanceKm(here, q)
            val limit = radiusKm[q.optString("urgency")]
            if (limit != null && km != null && km > limit) continue
            val urgency = when (q.optString("urgency")) { "critical" -> "CRITICAL · "; "urgent" -> "Urgent · "; else -> "" }
            val where = listOfNotNull(q.optString("hospital").ifBlank { null },
                q.optString("district").takeIf { it.isNotBlank() && it != "null" }).joinToString(", ")
            val dist = km?.let { if (it < 1) " · under 1 km away" else " · %.0f km away".format(it) } ?: ""
            notify(ctx, "req:" + q.getString("id"),
                "${urgency}${q.getString("blood_group")} blood needed",
                "${q.optInt("units", 1)} unit(s) at $where$dist. You can donate — tap to help.",
                critical = q.optString("urgency") == "critical")
        }
        val offers = box.optJSONArray("offers")
        for (i in 0 until (offers?.length() ?: 0)) {
            val o = offers!!.getJSONObject(i)
            notify(ctx, "offer:" + o.getString("id"),
                "A ${o.getString("donor_group")} donor can give blood",
                "For your ${o.getString("request_group")} request. Tap to accept and share contacts.", critical = true)
        }
        val accepted = box.optJSONArray("accepted")
        for (i in 0 until (accepted?.length() ?: 0)) {
            val q = accepted!!.getJSONObject(i)
            notify(ctx, "acc:" + q.getString("id"),
                "Your offer to donate ${q.getString("blood_group")} was accepted",
                "Tap to see who to contact at ${q.optString("hospital")}.", critical = true)
        }
        store.bloodSince = box.optString("server_time").ifBlank { null } ?: since
        true
    }

    private fun iso(ms: Long): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date(ms))

    private fun lastLocation(ctx: Context): Location? {
        val ok = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!ok) return null
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return try {
            lm.getProviders(true).mapNotNull { lm.getLastKnownLocation(it) }.maxByOrNull { it.time }
        } catch (_: SecurityException) {
            null
        }
    }

    private fun distanceKm(here: Location?, q: JSONObject): Double? {
        if (here == null || q.isNull("lat") || q.isNull("lng")) return null
        val out = FloatArray(1)
        Location.distanceBetween(here.latitude, here.longitude, q.getDouble("lat"), q.getDouble("lng"), out)
        return out[0] / 1000.0
    }

    private fun createChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "Blood requests", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Someone near you needs your blood group, offers to donate, or accepted your offer"
        })
    }

    private fun notify(ctx: Context, key: String, title: String, text: String, critical: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val open = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_OPEN, "blood")
        val pi = PendingIntent.getActivity(ctx, key.hashCode(), open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, CHANNEL) else Notification.Builder(ctx)
        val n = b.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(pi)
            .setAutoCancel(true)
            .setCategory(if (critical) Notification.CATEGORY_ALARM else Notification.CATEGORY_RECOMMENDATION)
            // No names or numbers in these texts; still keep them off the lock screen.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build()
        ctx.getSystemService(NotificationManager::class.java).notify(key.hashCode(), n)
    }
}

class BloodWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result = if (BloodAlerts.check(applicationContext)) Result.success() else Result.retry()
}
