package cl.agecare.app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Fail closed: never create a general/network speech recognizer. */
class LocalDictationBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "cl.agecare.app/local_speech")
    private val handler = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var token: String? = null
    private var cutoff: Runnable? = null

    private fun available(): Boolean = Build.VERSION.SDK_INT >= 31 &&
        SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(runCatching { available() }.getOrDefault(false))
                "cancel" -> { if (call.argument<String>("id") == token) stop(); result.success(null) }
                "start" -> {
                    val id = call.argument<String>("id")
                    val locale = call.argument<String>("locale")
                    if (Build.VERSION.SDK_INT < 31 || !runCatching { available() }.getOrDefault(false) || id == null ||
                        locale == null || !locale.startsWith("es", ignoreCase = true) ||
                        activity.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        result.error("LOCAL_UNAVAILABLE", "No local Spanish recognizer or permission", null)
                    } else {
                        stop()
                        try {
                            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
                            recognizer = engine; token = id
                            fun emit(data: Map<String, Any>) {
                                if (recognizer === engine && token == id) channel.invokeMethod("event", data + ("id" to id))
                            }
                            engine.setRecognitionListener(object : RecognitionListener {
                                override fun onReadyForSpeech(params: Bundle?) {}
                                override fun onBeginningOfSpeech() {}
                                override fun onRmsChanged(rmsdB: Float) {}
                                override fun onBufferReceived(buffer: ByteArray?) {}
                                override fun onEndOfSpeech() {}
                                override fun onEvent(eventType: Int, params: Bundle?) {}
                                override fun onPartialResults(results: Bundle?) {
                                    results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let { emit(mapOf("text" to it)) }
                                }
                                override fun onResults(results: Bundle?) {
                                    if (recognizer !== engine) return
                                    results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let { emit(mapOf("text" to it)) }
                                    emit(mapOf("done" to true)); stop()
                                }
                                override fun onError(error: Int) {
                                    if (recognizer !== engine) return
                                    emit(mapOf("error" to true)); stop()
                                }
                            })
                            cutoff = Runnable { emit(mapOf("done" to true)); if (recognizer === engine) stop() }.also { handler.postDelayed(it, 30_000) }
                            engine.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            })
                            result.success(null)
                        } catch (_: Exception) {
                            stop(); result.error("LOCAL_UNAVAILABLE", "Local recognizer could not start", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun stop() {
        cutoff?.let { handler.removeCallbacks(it) }; cutoff = null
        val previous = recognizer; recognizer = null; token = null
        runCatching { previous?.cancel() }; runCatching { previous?.destroy() }
    }
    fun close() { stop(); channel.setMethodCallHandler(null) }
}
