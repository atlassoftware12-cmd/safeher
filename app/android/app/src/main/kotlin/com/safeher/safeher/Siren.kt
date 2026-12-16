package com.safeher.safeher

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.PI
import kotlin.math.sin

/**
 * Emergency siren: a police-style wail (rising and falling tone) alternating with a
 * shouted "Help! Help! Call the police!" from the phone's text-to-speech voice.
 * Plays on the alarm stream at full volume, so it is loud even when the phone is on
 * silent, and needs no sound files. Runs on its own thread until stopped.
 */
object Siren {
    private const val RATE = 22_050
    private const val WAIL_MS = 4_000
    private const val PHRASE = "Help! Help! Call the police!"

    @Volatile var on = false
        private set
    private var thread: Thread? = null
    private var tts: TextToSpeech? = null
    @Volatile private var ttsReady = false
    private var savedVolume: Int? = null

    private val alarm: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    fun start(ctx: Context) {
        if (on) return
        on = true
        val app = ctx.applicationContext
        val am = app.getSystemService(AudioManager::class.java)
        runCatching {
            savedVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
            am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        }
        ttsReady = false
        tts = TextToSpeech(app) { status ->
            val t = tts
            if (status == TextToSpeech.SUCCESS && t != null) {
                t.setAudioAttributes(alarm)
                t.language = Locale.US
                t.setSpeechRate(1.1f)
                ttsReady = true
            }
        }
        thread = Thread({ loop() }, "SafeHer-siren").apply { start() }
    }

    fun stop(ctx: Context) {
        if (!on) return
        on = false
        thread?.interrupt()
        thread = null
        tts?.runCatching { stop(); shutdown() }
        tts = null
        ttsReady = false
        val v = savedVolume ?: return
        savedVolume = null
        runCatching {
            ctx.applicationContext.getSystemService(AudioManager::class.java)
                .setStreamVolume(AudioManager.STREAM_ALARM, v, 0)
        }
    }

    private fun loop() {
        val minBuf = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val track = AudioTrack.Builder()
            .setAudioAttributes(alarm)
            .setAudioFormat(AudioFormat.Builder().setSampleRate(RATE)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(maxOf(minBuf, RATE / 5 * 2))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        val chunk = ShortArray(RATE / 20) // 50 ms
        var phase = 0.0
        var t = 0.0
        try {
            track.play()
            while (on) {
                // Wail: the tone sweeps 650 Hz -> 1500 Hz -> 650 Hz every 2 s.
                val end = t + WAIL_MS / 1000.0
                while (on && t < end) {
                    for (i in chunk.indices) {
                        val cycle = (t % 2.0) / 2.0
                        val sweep = if (cycle < 0.5) cycle * 2 else (1 - cycle) * 2
                        val freq = 650 + 850 * sweep
                        phase += 2 * PI * freq / RATE
                        if (phase > 2 * PI) phase -= 2 * PI
                        // Fundamental plus odd harmonics: harsher and louder than a pure tone.
                        val v = sin(phase) + 0.35 * sin(3 * phase) + 0.15 * sin(5 * phase)
                        chunk[i] = (v / 1.5 * Short.MAX_VALUE * 0.95).toInt().toShort()
                        t += 1.0 / RATE
                    }
                    track.write(chunk, 0, chunk.size)
                }
                if (!on) break
                shout()
            }
        } catch (_: InterruptedException) {
        } catch (_: Exception) {
        } finally {
            runCatching { track.pause(); track.flush(); track.release() }
        }
    }

    /** Speaks the phrase and waits until it has been said (max 5 s). */
    private fun shout() {
        val t = tts
        if (!ttsReady || t == null) return
        val done = CountDownLatch(1)
        t.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) {}
            override fun onDone(id: String?) = done.countDown()
            @Deprecated("Deprecated in Java")
            override fun onError(id: String?) = done.countDown()
        })
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1f) }
        if (t.speak(PHRASE, TextToSpeech.QUEUE_FLUSH, params, "help") == TextToSpeech.SUCCESS) {
            done.await(5, TimeUnit.SECONDS)
        }
    }
}
