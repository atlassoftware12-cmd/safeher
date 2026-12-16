package com.safeher.safeher

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

data class GuardContact(val name: String, val phone: String)

/**
 * What the background service needs to send an SOS without the Flutter app running:
 * the settings, the trusted contacts and the user's name, copied here by the app
 * whenever they change. Also holds an SOS sent while the app was closed, until the app
 * picks it up and turns it into a live-tracking alert on the server.
 */
class GuardStore(ctx: Context) {
    private val p = ctx.applicationContext.getSharedPreferences("safeher_guard", Context.MODE_PRIVATE)

    val shake get() = p.getBoolean("shake", false)
    val power get() = p.getBoolean("power", false)
    val autoCall get() = p.getBoolean("auto_call", true)
    val recordAudio get() = p.getBoolean("record_audio", true)
    val autoSiren get() = p.getBoolean("auto_siren", false)
    val callPhone: String? get() = p.getString("call_phone", null)
    val userName get() = p.getString("user_name", null) ?: "A SafeHer user"
    /** "Morang district, Nepal": said in the SOS when GPS has no fix. */
    val homeArea get() = p.getString("home_area", null)?.takeIf { it.isNotBlank() }
    val signedIn get() = p.getBoolean("signed_in", false)
    /** An SOS started inside the app is running: the service must not start another. */
    val appSosActive get() = p.getBoolean("app_sos_active", false)

    val contacts: List<GuardContact>
        get() {
            val arr = JSONArray(p.getString("contacts", "[]"))
            return (0 until arr.length()).map { arr.getJSONObject(it).let { o -> GuardContact(o.getString("name"), o.getString("phone")) } }
        }

    /** Check-in timer: if she hasn't tapped "I'm safe" by this time (epoch ms), SOS goes out. */
    var checkInDeadline: Long?
        get() = p.getLong("checkin_deadline", 0L).takeIf { it > 0 }
        set(v) { p.edit().apply { if (v == null) remove("checkin_deadline") else putLong("checkin_deadline", v) }.commit() }

    /** The service should run: signed in, with a trigger switched on or a check-in running. */
    val wanted get() = signedIn && (shake || power || checkInDeadline != null)

    fun save(cfg: Map<String, Any?>) {
        val e = p.edit()
        (cfg["shake"] as? Boolean)?.let { e.putBoolean("shake", it) }
        (cfg["power"] as? Boolean)?.let { e.putBoolean("power", it) }
        (cfg["autoCall"] as? Boolean)?.let { e.putBoolean("auto_call", it) }
        (cfg["recordAudio"] as? Boolean)?.let { e.putBoolean("record_audio", it) }
        (cfg["signedIn"] as? Boolean)?.let { e.putBoolean("signed_in", it) }
        if (cfg.containsKey("callPhone")) e.putString("call_phone", cfg["callPhone"] as? String)
        (cfg["userName"] as? String)?.let { e.putString("user_name", it) }
        (cfg["homeArea"] as? String)?.let { e.putString("home_area", it) }
        (cfg["apiBase"] as? String)?.let { e.putString("api_base", it) }
        (cfg["autoSiren"] as? Boolean)?.let { e.putBoolean("auto_siren", it) }
        @Suppress("UNCHECKED_CAST")
        (cfg["contacts"] as? List<Map<String, Any?>>)?.let { list ->
            e.putString("contacts", JSONArray(list.map { JSONObject(mapOf("name" to it["name"], "phone" to it["phone"])) }).toString())
        }
        e.apply()
    }

    // --- talking to the server without the app ---------------------------------------

    val apiBase: String? get() = p.getString("api_base", null)
    var sosKey: String?
        get() = p.getString("sos_key", null)
        set(v) { p.edit().apply { if (v == null) remove("sos_key") else putString("sos_key", v) }.apply() }
    val online get() = apiBase != null && sosKey != null

    /** Server time of the last blood-request check (ISO 8601). */
    var bloodSince: String?
        get() = p.getString("blood_since", null)
        set(v) { p.edit().putString("blood_since", v).apply() }

    /** The SOS whose audio / location the service is sending (also for SOS started in the app). */
    var uplinkAlertId: String?
        get() = p.getString("up_alert", null)
        set(v) { p.edit().apply { if (v == null) remove("up_alert") else putString("up_alert", v) }.commit() }
    var uplinkShareUrl: String?
        get() = p.getString("up_url", null)
        set(v) { p.edit().putString("up_url", v).apply() }
    var uplinkAudioSmsSent: Boolean
        get() = p.getBoolean("up_audio_sms", false)
        set(v) { p.edit().putBoolean("up_audio_sms", v).apply() }
    /** Recording folder of this SOS, so clips of an older SOS are never sent. */
    var uplinkSession: String?
        get() = p.getString("up_session", null)
        set(v) { p.edit().putString("up_session", v).apply() }
    var uplinkUploaded: Set<String>
        get() = p.getStringSet("up_clips", emptySet()) ?: emptySet()
        set(v) { p.edit().putStringSet("up_clips", v).apply() }
    var uplinkTracking: Boolean
        get() = p.getBoolean("up_track", false)
        set(v) { p.edit().putBoolean("up_track", v).apply() }

    fun clearUplink() = p.edit().remove("up_alert").remove("up_url").remove("up_audio_sms").remove("up_session")
        .remove("up_clips").remove("up_track").commit()

    fun setAppSosActive(v: Boolean) = p.edit().putBoolean("app_sos_active", v).apply()

    var pending: JSONObject?
        get() = p.getString("pending_sos", null)?.let { runCatching { JSONObject(it) }.getOrNull() }
        set(v) { p.edit().apply { if (v == null) remove("pending_sos") else putString("pending_sos", v.toString()) }.commit() }

    fun clear() = p.edit().clear().apply()
}
