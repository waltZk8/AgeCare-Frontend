package cl.agecare.app

import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private val cutoff = Runnable { stopAlarm() }
    private var alarm: MediaPlayer? = null
    private var previousAlarmVolume: Int? = null
    private val audioManager by lazy { getSystemService(AudioManager::class.java) }
    private var careAlarms: CareAlarmPlugin? = null
    private var localDictation: LocalDictationBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        localDictation?.close()
        localDictation = LocalDictationBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        careAlarms = flutterEngine.plugins.get(CareAlarmPlugin::class.java) as? CareAlarmPlugin
        careAlarms?.captureTap(this, intent)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cl.agecare.app/navigation_qa")
            .setMethodCallHandler { call, result ->
                if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE == 0) {
                    result.notImplemented()
                } else if (call.method == "back") {
                    result.success(null)
                    handler.post { onBackPressedDispatcher.onBackPressed() }
                } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cl.agecare.app/help_alarm")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> result.success(startAlarm())
                    "stop" -> { stopAlarm(); result.success(null) }
                    "dial" -> result.success(runCatching {
                        startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:131")))
                        true
                    }.getOrDefault(false))
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        careAlarms?.captureTap(this, intent, notify = true)
    }

    override fun onResume() {
        super.onResume()
        careAlarms?.rearm(this)
    }

    private fun startAlarm(): Boolean {
        stopAlarm()
        return runCatching {
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val player = MediaPlayer.create(this, R.raw.agecare_help_alarm, attributes, 0)
                ?: return false
            alarm = player
            player.isLooping = true
            player.setVolume(1f, 1f)
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            try {
                audioManager?.let { audio ->
                    val volume = audio.getStreamVolume(AudioManager.STREAM_ALARM)
                    val maximum = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                    if (volume < maximum) {
                        audio.setStreamVolume(AudioManager.STREAM_ALARM, maximum, 0)
                    }
                    previousAlarmVolume = volume
                }
            } catch (_: SecurityException) {
                // Play at the current system volume if Android blocks the change.
            }
            player.start()
            handler.postDelayed(cutoff, 60_000L)
            true
        }.getOrElse {
            stopAlarm()
            false
        }
    }

    private fun stopAlarm() {
        handler.removeCallbacks(cutoff)
        val player = alarm
        alarm = null
        val volume = previousAlarmVolume
        previousAlarmVolume = null
        try {
            player?.release()
        } finally {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            if (volume != null) {
                try {
                    audioManager?.setStreamVolume(AudioManager.STREAM_ALARM, volume, 0)
                } catch (_: SecurityException) {
                    // A system audio policy can also block restoration.
                }
            }
        }
    }

    override fun onStop() {
        localDictation?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        localDictation?.close()
        stopAlarm()
        super.onDestroy()
    }
}
