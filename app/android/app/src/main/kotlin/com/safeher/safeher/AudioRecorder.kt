package com.safeher.safeher

import android.Manifest
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Records the sound around her during an SOS: a 10-second first clip, then one-minute AAC clips
 * (files/recordings/<start time>/clip-000.m4a ...). Clips are small (~250 KB), so each one
 * can be uploaded for contacts as soon as it is finished, and a lost phone loses at most
 * the current minute. Runs inside [GuardService], so it continues with the app closed.
 *
 * Android silences other apps' microphones during a phone call, so clips recorded while
 * the automatic call is in progress are quiet; recording before and after it is normal.
 */
object AudioRecorder {
    /** The first clip is short so contacts can hear something within seconds. */
    private const val FIRST_CLIP_MS = 10_000L
    private const val CLIP_MS = 60_000L
    const val MAX_CLIPS = 16 // 10 s + 15 minutes per SOS

    private val main = Handler(Looper.getMainLooper())
    private var recorder: MediaRecorder? = null
    private var current: File? = null
    private var dir: File? = null
    private var seq = 0
    private var app: Context? = null

    val running get() = recorder != null
    /** Folder name of the session being recorded (or last recorded in this process). */
    val sessionId: String? get() = dir?.name
    /** Called on the main thread each time a clip is finished and ready to upload. */
    var onClipFinished: (() -> Unit)? = null

    fun isCurrent(f: File) = running && f == current
    var startedAt = 0L
        private set

    fun hasPermission(ctx: Context) =
        ctx.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun root(ctx: Context) = File(ctx.filesDir, "recordings")

    /** Starts a new recording session. False without the microphone permission. */
    fun start(ctx: Context): Boolean {
        if (running) return true
        if (!hasPermission(ctx)) return false
        app = ctx.applicationContext
        startedAt = System.currentTimeMillis()
        dir = File(root(ctx), SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date(startedAt))).apply { mkdirs() }
        seq = 0
        return startClip()
    }

    private fun startClip(): Boolean {
        val ctx = app ?: return false
        val f = File(dir, "clip-%03d.m4a".format(Locale.US, seq))
        val r = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(ctx) else @Suppress("DEPRECATION") MediaRecorder()
        return try {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioChannels(1)
            r.setAudioSamplingRate(22_050)
            r.setAudioEncodingBitRate(32_000)
            r.setOutputFile(f.path)
            r.prepare()
            r.start()
            recorder = r
            current = f
            main.postDelayed(::rotate, if (seq == 0) FIRST_CLIP_MS else CLIP_MS)
            true
        } catch (_: Exception) {
            r.release()
            f.delete()
            recorder = null
            current = null
            false
        }
    }

    private fun finishClip() {
        main.removeCallbacksAndMessages(null)
        val r = recorder ?: return
        recorder = null
        try {
            r.stop()
        } catch (_: RuntimeException) {
            current?.delete() // stopped within a moment of starting: no valid audio
        }
        r.release()
        current = null
        onClipFinished?.invoke()
    }

    private fun rotate() {
        finishClip()
        seq += 1
        if (seq < MAX_CLIPS) startClip()
    }

    fun stop() = finishClip()

    // --- reading clips back -------------------------------------------------------------

    /** Finished clips of the newest session (the one being recorded, if any). */
    fun latestClips(ctx: Context): JSONObject? {
        val d = dir ?: root(ctx).listFiles()?.filter { it.isDirectory }?.maxByOrNull { it.name } ?: return null
        return session(ctx, d)
    }

    /** All sessions on this phone, newest first. */
    fun sessions(ctx: Context): JSONArray =
        JSONArray(root(ctx).listFiles()?.filter { it.isDirectory }?.sortedByDescending { it.name }
            ?.map { session(ctx, it) } ?: emptyList<JSONObject>())

    private fun session(ctx: Context, d: File): JSONObject {
        val clips = d.listFiles { f -> f.name.endsWith(".m4a") && f != current && f.length() > 0 }
            ?.sortedBy { it.name } ?: emptyList()
        return JSONObject()
            .put("id", d.name)
            .put("recording", d == dir && running)
            .put("clips", JSONArray(clips.map { f ->
                JSONObject().put("path", f.path)
                    .put("seq", f.name.removePrefix("clip-").removeSuffix(".m4a").toIntOrNull() ?: 0)
                    .put("recordedAt", f.lastModified() - durationMs(f))
                    .put("durationMs", durationMs(f))
                    .put("bytes", f.length())
            }))
    }

    fun durationMs(f: File): Long = runCatching {
        MediaMetadataRetriever().run {
            setDataSource(f.path)
            val d = extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            release()
            d
        }
    }.getOrDefault(0L)

    fun deleteSession(ctx: Context, id: String): Boolean {
        val d = File(root(ctx), id)
        if (d == dir && running) return false
        if (d.parentFile != root(ctx)) return false // only our own folders
        return d.deleteRecursively()
    }

    /** Copies a session's clips to Downloads/SafeHer so she can hand them to the police. */
    fun saveToDownloads(ctx: Context, id: String): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return -1
        val d = File(root(ctx), id)
        if (d.parentFile != root(ctx)) return 0
        var saved = 0
        d.listFiles { f -> f.name.endsWith(".m4a") && f != current }?.sortedBy { it.name }?.forEach { f ->
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, "SafeHer-$id-${f.name}")
                put(MediaStore.Downloads.MIME_TYPE, "audio/mp4")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/SafeHer")
            }
            val uri = ctx.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return@forEach
            ctx.contentResolver.openOutputStream(uri)?.use { out -> f.inputStream().use { it.copyTo(out) } }
            saved += 1
        }
        return saved
    }

    // --- playback in the app ---------------------------------------------------------------

    private var player: MediaPlayer? = null

    /** Plays a clip; [done] runs when it ends or is stopped. Returns false if it can't play. */
    fun play(path: String, done: () -> Unit): Boolean {
        stopPlayback()
        return try {
            player = MediaPlayer().apply {
                setDataSource(path)
                setOnCompletionListener { stopPlayback(); done() }
                prepare()
                start()
            }
            true
        } catch (_: Exception) {
            stopPlayback()
            false
        }
    }

    fun stopPlayback() {
        player?.runCatching { stop() }
        player?.release()
        player = null
    }
}
