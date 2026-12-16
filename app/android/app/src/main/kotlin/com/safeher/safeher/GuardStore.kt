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
    val callPhone: String? get() = p.getString("call_phone", null)
    val userName get() = p.getString("user_name", null) ?: "A SafeHer user"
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
        @Suppress("UNCHECKED_CAST")
        (cfg["contacts"] as? List<Map<String, Any?>>)?.let { list ->
            e.putString("contacts", JSONArray(list.map { JSONObject(mapOf("name" to it["name"], "phone" to it["phone"])) }).toString())
        }
        e.apply()
    }

    fun setAppSosActive(v: Boolean) = p.edit().putBoolean("app_sos_active", v).apply()

    var pending: JSONObject?
        get() = p.getString("pending_sos", null)?.let { runCatching { JSONObject(it) }.getOrNull() }
        set(v) { p.edit().apply { if (v == null) remove("pending_sos") else putString("pending_sos", v.toString()) }.commit() }

    fun clear() = p.edit().clear().apply()
}
