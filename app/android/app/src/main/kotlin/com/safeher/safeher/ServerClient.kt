package com.safeher.safeher

import android.os.Handler
import android.os.Looper
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * The few server calls the background service makes, authenticated with this phone's
 * SOS key (it can only send an SOS and add location / audio / delivery results to it).
 * Runs off the main thread; callbacks come back on the main thread.
 */
object ServerClient {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    class Result(val status: Int, val body: String?) {
        val ok get() = status in 200..299
        val json get() = runCatching { JSONObject(body ?: "") }.getOrNull()
    }

    private fun call(store: GuardStore, method: String, path: String, json: JSONObject? = null,
                     file: File? = null, contentType: String? = null, readTimeoutMs: Int = 50_000): Result {
        val base = store.apiBase ?: return Result(0, null)
        val key = store.sosKey ?: return Result(0, null)
        return try {
            val c = (URL(base.trimEnd('/') + path).openConnection() as HttpURLConnection).apply {
                requestMethod = method
                connectTimeout = 10_000
                readTimeout = readTimeoutMs // a sleeping free-tier server takes ~30-50 s to wake
                setRequestProperty("X-SOS-Key", key)
                setRequestProperty("Accept", "application/json")
            }
            when {
                json != null -> {
                    c.doOutput = true
                    c.setRequestProperty("Content-Type", "application/json")
                    c.outputStream.use { it.write(json.toString().toByteArray()) }
                }
                file != null -> {
                    c.doOutput = true
                    c.setRequestProperty("Content-Type", contentType ?: "application/octet-stream")
                    c.setFixedLengthStreamingMode(file.length())
                    c.outputStream.use { out -> file.inputStream().use { it.copyTo(out) } }
                }
            }
            val code = c.responseCode
            val body = (if (code < 400) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() }
            c.disconnect()
            Result(code, body)
        } catch (_: Exception) {
            Result(0, null) // offline, timeout, DNS...
        }
    }

    /** Blocking GET, for callers already on a background thread. */
    fun get(store: GuardStore, path: String): Result = call(store, "GET", path, readTimeoutMs = 60_000)

    fun async(store: GuardStore, method: String, path: String, json: JSONObject? = null,
              file: File? = null, contentType: String? = null, done: (Result) -> Unit) {
        io.execute {
            val r = call(store, method, path, json, file, contentType)
            main.post { done(r) }
        }
    }
}
