package cl.agecare.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import cl.agecare.alarm_bridge.R
import java.util.UUID

internal object IncomingHelp {
    private const val LEGACY = "agecare_help_v1"
    private const val CHANNEL = "agecare_incoming_help_v1"
    private const val MISSED = "agecare_incoming_help_missed_v1"
    private const val SILENCE = "cl.agecare.app.SILENCE_INCOMING_HELP"
    const val OPEN = "cl.agecare.app.OPEN_INCOMING_HELP"
    const val ID = "help_id"
    private const val NONCE = "help_nonce"
    private const val NOTICE = 271
    private const val SEEN_FOR = 3_600_000L
    private const val LIMIT = 60_000L

    data class Alert(val id: String, val deadline: Long, val endElapsed: Long, val nonce: String, val test: Boolean, val patient: String? = null) {
        fun remaining(): Long = minOf(deadline - System.currentTimeMillis(), endElapsed - SystemClock.elapsedRealtime())
    }
    var active: Alert? = null
        private set
    val hasPriority get() = active != null

    private fun manager(context: Context) = requireNotNull(context.getSystemService(NotificationManager::class.java))
    private fun storage(context: Context) = context.getSharedPreferences("agecare_incoming_help", Context.MODE_PRIVATE)

    fun permitted(context: Context): Boolean {
        val manager = manager(context)
        val legacy = manager.getNotificationChannel(LEGACY)
        val enabled = legacy == null || (legacy.importance > NotificationManager.IMPORTANCE_NONE && legacy.sound != null)
        if (manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Alarma de pedidos de ayuda",
                NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)
                enableVibration(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            })
        }
        if (manager.getNotificationChannel(MISSED) == null) {
            manager.createNotificationChannel(NotificationChannel(MISSED, "Pedidos de ayuda sin revisar",
                NotificationManager.IMPORTANCE_LOW).apply { setSound(null, null) })
        }
        val alarmVolume = context.getSystemService(AudioManager::class.java)?.getStreamVolume(AudioManager.STREAM_ALARM) ?: 0
        return enabled && alarmVolume > 0 && manager.areNotificationsEnabled() &&
            manager.getNotificationChannel(CHANNEL).importance == NotificationManager.IMPORTANCE_HIGH
    }

    fun offer(context: Context, id: String, expires: Long, test: Boolean, patient: String? = null): Boolean {
        val now = System.currentTimeMillis()
        if (runCatching { UUID.fromString(id).toString() }.getOrNull() != id || expires <= now) return false
        val store = storage(context)
        if (store.getLong("seen:$id", 0L) > now) return false
        val delay = minOf(expires - now, LIMIT)
        val circle = patient?.takeIf { runCatching { UUID.fromString(it).toString() }.getOrNull() == it }
        val alert = Alert(id, now + delay, SystemClock.elapsedRealtime() + delay, UUID.randomUUID().toString(), test, circle)
        val edit = store.edit().putLong("seen:$id", now + SEEN_FOR).putString("open:$id", alert.nonce)
            .putString("patient:$id", circle)
        for (key in store.all.keys.filter { it.startsWith("seen:") && store.getLong(it, 0L) <= now }) {
            edit.remove(key).remove("open:${key.removePrefix("seen:")}").remove("patient:${key.removePrefix("seen:")}")
        }
        if (!edit.commit()) return false
        if (!permitted(context) || active != null) {
            postMissed(context, alert)
            return false
        }
        active = alert
        return try {
            context.startForegroundService(Intent(context, IncomingHelpPlayer::class.java).putExtra(ID, id))
            Handler(Looper.getMainLooper()).postDelayed({ finish(context.applicationContext, id, missed = true) }, delay)
            true
        } catch (_: RuntimeException) {
            finish(context, id, missed = true)
            false
        }
    }

    private fun open(context: Context, alert: Alert): PendingIntent = PendingIntent.getActivity(context, 0,
        Intent().setClassName(context.packageName, "cl.agecare.app.MainActivity")
            .setAction(OPEN).setData(Uri.parse("agecare-help:${alert.id}/${alert.nonce}"))
            .putExtra(ID, alert.id).putExtra(NONCE, alert.nonce)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    fun captureTap(context: Context, intent: Intent): String? {
        val id = intent.getStringExtra(ID) ?: return null
        val nonce = intent.getStringExtra(NONCE) ?: return null
        val store = storage(context)
        if (store.getLong("seen:$id", 0L) <= System.currentTimeMillis() || store.getString("open:$id", null) != nonce) return null
        val nextNonce = UUID.randomUUID().toString()
        if (!store.edit().putString("open:$id", nextNonce).commit()) return null
        val alert = active?.takeIf { it.id == id } ?: Alert(
            id, System.currentTimeMillis(), SystemClock.elapsedRealtime(), nonce, false, patient(context, id))
        postMissed(context, alert.copy(nonce = nextNonce))
        finish(context, id, missed = false)
        return id
    }

    fun patient(context: Context, id: String): String? = storage(context).getString("patient:$id", null)

    fun resolve(context: Context, id: String) {
        finish(context, id, missed = false)
        storage(context).edit().remove("open:$id").remove("patient:$id").commit()
        manager(context).cancel(id, NOTICE)
    }

    private fun silence(context: Context, alert: Alert): PendingIntent = PendingIntent.getBroadcast(context, 0,
        Intent(context, IncomingHelpReceiver::class.java).setAction(SILENCE).setData(Uri.parse("agecare-help:${alert.id}"))
            .putExtra(ID, alert.id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    fun promote(service: Service, alert: Alert?) {
        val notice = Notification.Builder(service, CHANNEL)
            .setGroup("agecare_help_active_v1")
            .setGroupAlertBehavior(Notification.GROUP_ALERT_ALL)
            .setSmallIcon(R.drawable.agecare_notification)
            .setContentTitle(if (alert?.test == true) "Prueba de ayuda" else "AgeCare")
            .setContentText(if (alert?.test == true) "Esta es una prueba local." else "Pidieron ayuda en tu círculo.")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
        if (Build.VERSION.SDK_INT >= 31) notice.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        if (alert != null) {
            val silence = silence(service, alert)
            notice.setContentIntent(open(service, alert)).setDeleteIntent(silence)
                .addAction(Notification.Action.Builder(null, "Silenciar", silence).build())
            if (!alert.test) notice.addAction(Notification.Action.Builder(null, "Voy a atender", open(service, alert)).build())
        }
        service.startForeground(NOTICE, notice.build())
    }

    fun visible(context: Context) = manager(context).activeNotifications.any { it.tag == null && it.id == NOTICE }

    private fun postMissed(context: Context, alert: Alert) {
        if (alert.test || !manager(context).areNotificationsEnabled()) return
        manager(context).notify(alert.id, NOTICE, Notification.Builder(context, MISSED)
            .setGroup("agecare_help_missed_v1")
            .setSmallIcon(R.drawable.agecare_notification).setContentTitle("AgeCare")
            .setContentText("Tienes un pedido de ayuda sin revisar.")
            .setVisibility(Notification.VISIBILITY_PUBLIC).setAutoCancel(false)
            .setContentIntent(open(context, alert)).build())
    }

    fun finish(context: Context, id: String, missed: Boolean) {
        val alert = active?.takeIf { it.id == id } ?: return
        active = null
        IncomingHelpPlayer.running?.finishPlayback()
        if (missed) postMissed(context, alert)
    }

    fun clear(context: Context) {
        active?.let { finish(context, it.id, missed = false) }
        val store = storage(context)
        val edit = store.edit()
        store.all.keys.filter { it.startsWith("open:") || it.startsWith("patient:") }.forEach(edit::remove)
        edit.commit()
        val manager = manager(context)
        manager.activeNotifications.filter { it.notification.channelId == MISSED }
            .forEach { manager.cancel(it.tag, it.id) }
    }
}

class IncomingHelpReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(IncomingHelp.ID) ?: return
        IncomingHelp.finish(context, id, missed = true)
    }
}

class IncomingHelpPlayer : Service() {
    companion object {
        var running: IncomingHelpPlayer? = null
            private set
        fun playing(): Boolean = running?.player?.isPlaying == true
    }

    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var id: String? = null
    private var promotedAt = 0L
    private val controls = object : Runnable {
        override fun run() {
            val alert = IncomingHelp.active?.takeIf { it.id == id } ?: return finishPlayback()
            if (alert.remaining() <= 0 || !IncomingHelp.permitted(this@IncomingHelpPlayer)) {
                IncomingHelp.finish(this@IncomingHelpPlayer, alert.id, missed = true)
                return
            }
            if (!IncomingHelp.visible(this@IncomingHelpPlayer)) {
                if (player != null || android.os.SystemClock.elapsedRealtime() - promotedAt >= 3_000L) {
                    IncomingHelp.finish(this@IncomingHelpPlayer, alert.id, missed = true)
                    return
                }
            } else if (player == null) {
                try {
                    val sound = resources.getIdentifier("agecare_help_alarm", "raw", packageName)
                    val audio = checkNotNull(MediaPlayer.create(this@IncomingHelpPlayer, sound, CareAlarm.audio(), 0))
                    player = audio
                    audio.setWakeMode(this@IncomingHelpPlayer, PowerManager.PARTIAL_WAKE_LOCK)
                    audio.isLooping = true
                    CareAlarmPlayer.active?.pauseForHelp()
                    audio.start()
                } catch (_: RuntimeException) {
                    IncomingHelp.finish(this@IncomingHelpPlayer, alert.id, missed = true)
                    return
                }
            }
            handler.postDelayed(this, alert.remaining().coerceIn(1L, 200L))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        id = intent?.getStringExtra(IncomingHelp.ID)
        val alert = IncomingHelp.active?.takeIf { it.id == id }
        IncomingHelp.permitted(this)
        try {
            IncomingHelp.promote(this, alert)
        } catch (_: RuntimeException) {
            id?.let { IncomingHelp.finish(this, it, missed = true) }
            stopSelf()
            return START_NOT_STICKY
        }
        running = this
        promotedAt = android.os.SystemClock.elapsedRealtime()
        handler.removeCallbacks(controls)
        controls.run()
        return START_NOT_STICKY
    }

    fun finishPlayback() {
        handler.removeCallbacks(controls)
        player?.release()
        player = null
        running = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(controls)
        player?.release()
        player = null
        if (running === this) {
            running = null
            stopForeground(STOP_FOREGROUND_REMOVE)
            id?.let { IncomingHelp.finish(this, it, missed = true) }
        }
        super.onDestroy()
    }
}
