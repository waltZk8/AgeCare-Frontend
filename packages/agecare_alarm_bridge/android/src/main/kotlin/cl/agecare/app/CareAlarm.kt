package cl.agecare.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import cl.agecare.alarm_bridge.R
import org.json.JSONObject
import java.util.UUID

internal object CareAlarm {
    const val FALLBACK_CHANNEL = "agecare_care_alarm_v1"
    const val CHANNEL = "agecare_care_player_v1"
    const val MISSED_CHANNEL = "agecare_care_unreviewed_v1"
    const val REVIEW_CHANNEL = "agecare_review_v2"
    const val OPEN = "cl.agecare.app.care.OPEN"
    const val FIRE = "cl.agecare.app.care.FIRE"
    const val STOP = "cl.agecare.app.care.STOP"
    const val SNOOZE = "cl.agecare.app.care.SNOOZE"
    const val DISMISS = "cl.agecare.app.care.DISMISS"
    const val DISMISS_MISSED = "cl.agecare.app.care.DISMISS_MISSED"
    const val EXPIRE = "cl.agecare.app.care.EXPIRE"
    const val ID = "alarm_id"
    const val OPEN_TOKEN = "alarm_open_token"
    const val TIME = "alarm_time"
    const val NOTICE = 103
    const val MISSED_NOTICE = 104
    const val MAX_RING = 5 * 60_000L
    private const val SNOOZE_DELAY = 10 * 60_000L
    private const val MISS_WINDOW = 12 * 60 * 60_000L
    private val armed = mutableSetOf<Int>()
    private var confirmedExact: Boolean? = null
    private var promotionPending = false

    // Android keeps only an opaque integer and timing. Clinical context is in
    // the account-bound Flutter store and is fetched after opening the app.
    data class Plan(val id: Int, val at: Long, val test: Boolean, val phase: String,
        val openToken: String = UUID.randomUUID().toString())
    private fun prefs(context: Context) =
        context.getSharedPreferences("agecare_care_alarms_v1", Context.MODE_PRIVATE)
    private fun plans(context: Context): List<Plan> = prefs(context).all.mapNotNull { (key, value) ->
        runCatching {
            val row = JSONObject(value as String)
            Plan(key.toInt(), row.getLong("at"), row.getBoolean("test"), row.getString("phase"),
                row.getString("openToken"))
        }.getOrNull()
    }
    private fun write(context: Context, plan: Plan) {
        val json = JSONObject().put("at", plan.at).put("test", plan.test).put("phase", plan.phase)
            .put("openToken", plan.openToken)
        check(prefs(context).edit().putString(plan.id.toString(), json.toString()).commit())
    }
    private fun forget(context: Context, id: Int) {
        check(prefs(context).edit().remove(id.toString()).commit())
    }
    private fun notifications(context: Context) =
        requireNotNull(context.getSystemService(NotificationManager::class.java))
    fun audio() = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()

    fun initialize(context: Context) {
        val manager = notifications(context)
        val previous = manager.getNotificationChannel("agecare_review")
        val blocked = previous != null && (previous.importance == NotificationManager.IMPORTANCE_NONE ||
            previous.sound == null)
        val importance = if (blocked) NotificationManager.IMPORTANCE_NONE else NotificationManager.IMPORTANCE_HIGH
        if (manager.getNotificationChannel(REVIEW_CHANNEL) == null) {
            val review = NotificationChannel(REVIEW_CHANNEL, "Revisión de agenda", importance)
            review.description = "Avisos locales para revisar la agenda vigente."
            review.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            manager.createNotificationChannel(review)
        }
        val sound = Uri.parse("android.resource://${context.packageName}/${R.raw.agecare_care_alarm}")
        if (manager.getNotificationChannel(FALLBACK_CHANNEL) == null) {
            val backup = NotificationChannel(FALLBACK_CHANNEL, "Alarmas de cuidado (respaldo)", importance)
            backup.description = "Aviso con sonido si Android no permite reproducir la alarma."
            backup.setSound(sound, audio())
            backup.enableVibration(true)
            backup.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            manager.createNotificationChannel(backup)
        }
        val oldAlarm = manager.getNotificationChannel(FALLBACK_CHANNEL)
        val alarmBlocked = blocked || oldAlarm == null ||
            oldAlarm.importance < NotificationManager.IMPORTANCE_DEFAULT || oldAlarm.sound == null ||
            manager.getNotificationChannel(REVIEW_CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE
        if (manager.getNotificationChannel(CHANNEL) == null) {
            val player = NotificationChannel(CHANNEL, "Controles de alarmas de cuidado",
                if (alarmBlocked) NotificationManager.IMPORTANCE_NONE else NotificationManager.IMPORTANCE_HIGH)
            player.setSound(null, null)
            player.enableVibration(true)
            player.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            manager.createNotificationChannel(player)
        }
        if (manager.getNotificationChannel(MISSED_CHANNEL) == null) {
            val missed = NotificationChannel(MISSED_CHANNEL, "Recordatorios sin revisar",
                if (alarmBlocked) NotificationManager.IMPORTANCE_NONE else NotificationManager.IMPORTANCE_LOW)
            missed.setSound(null, null)
            missed.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            manager.createNotificationChannel(missed)
        }
    }

    fun permitted(context: Context): Boolean {
        initialize(context)
        val manager = notifications(context)
        val backup = manager.getNotificationChannel(FALLBACK_CHANNEL) ?: return false
        return manager.areNotificationsEnabled() &&
            backup.importance >= NotificationManager.IMPORTANCE_DEFAULT && backup.sound != null &&
            (manager.getNotificationChannel(REVIEW_CHANNEL)?.importance ?: 0) > NotificationManager.IMPORTANCE_NONE &&
            (manager.getNotificationChannel(CHANNEL)?.importance ?: 0) >= NotificationManager.IMPORTANCE_HIGH
    }

    fun unreviewedChannelEnabled(context: Context): Boolean {
        val channel = notifications(context).getNotificationChannel(MISSED_CHANNEL)
        return channel != null && channel.importance > NotificationManager.IMPORTANCE_NONE
    }

    private fun alarms(context: Context) = requireNotNull(context.getSystemService(AlarmManager::class.java))
    private fun action(context: Context, plan: Plan, action: String): PendingIntent =
        PendingIntent.getBroadcast(context, plan.id,
            Intent(context, CareAlarmReceiver::class.java).setAction(action)
                .putExtra(ID, plan.id).putExtra(TIME, plan.at),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    private fun launcher(context: Context) = Intent().setClassName(
        context.packageName, "cl.agecare.app.MainActivity",
    )

    private fun open(context: Context, plan: Plan): PendingIntent =
        PendingIntent.getActivity(context, plan.id,
            launcher(context).setAction(OPEN)
                .putExtra(ID, plan.id)
                .putExtra(OPEN_TOKEN, plan.openToken)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun exact(context: Context) =
        Build.VERSION.SDK_INT < 31 || alarms(context).canScheduleExactAlarms()

    private fun arm(context: Context, plan: Plan) {
        val pending = action(context, plan, FIRE)
        val alarm = alarms(context)
        val exact = exact(context)
        if (exact != confirmedExact) armed.clear()
        confirmedExact = exact
        armed.remove(plan.id)
        if (exact) {
            try {
                val show = PendingIntent.getActivity(context, 0, launcher(context),
                    PendingIntent.FLAG_IMMUTABLE)
                alarm.setAlarmClock(AlarmManager.AlarmClockInfo(plan.at, show), pending)
                armed.add(plan.id)
                return
            } catch (_: SecurityException) {
                // The permission can change between checking and scheduling.
                armed.clear()
                confirmedExact = exact(context)
            }
        }
        alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, plan.at, pending)
        armed.add(plan.id)
    }

    fun schedule(context: Context, plan: Plan) {
        require(plan.id >= 999)
        initialize(context)
        if (plans(context).any { it.id == plan.id }) cancel(context, plan.id)
        write(context, plan)
        try {
            arm(context, plan)
        } catch (error: Exception) {
            forget(context, plan.id)
            throw error
        }
    }

    fun phases(context: Context): Map<String, String> =
        plans(context).associate { it.id.toString() to it.phase }

    fun pending(context: Context): List<Int> {
        if (confirmedExact != exact(context)) armed.clear()
        if (!permitted(context)) return emptyList()
        val now = System.currentTimeMillis()
        return plans(context).filter {
            it.id in armed && it.at > now && (it.phase == "scheduled" || it.phase == "snoozed")
        }.map { it.id }
    }

    fun cancel(context: Context, id: Int, preserveMissed: Boolean = false) {
        val plan = plans(context).firstOrNull { it.id == id } ?: return
        if (preserveMissed && plan.phase == "missed") return
        remove(context, plan)
        if (plan.phase == "ringing") refreshPlayer(context)
        if (plan.phase == "missed") refreshMissed(context)
    }

    fun clear(context: Context) {
        plans(context).forEach { remove(context, it) }
        refreshPlayer(context)
        refreshMissed(context)
    }

    private fun remove(context: Context, plan: Plan) {
        forget(context, plan.id)
        armed.remove(plan.id)
        alarms(context).cancel(action(context, plan, FIRE))
        alarms(context).cancel(action(context, plan, EXPIRE))
    }

    private fun ringing(context: Context) = plans(context).filter { it.phase == "ringing" }
    private fun first(context: Context) = ringing(context).minWithOrNull(
        compareBy<Plan> { it.test }.thenBy { it.at }.thenBy { it.id },
    )

    private fun notification(
        context: Context,
        plan: Plan,
        player: Boolean,
        alertOnce: Boolean = true,
    ): Notification {
        val launch = open(context, plan)
        val builder = Notification.Builder(context, if (player) CHANNEL else FALLBACK_CHANNEL)
            .setGroup("agecare_care_active_v1")
            .setGroupAlertBehavior(Notification.GROUP_ALERT_ALL)
            .setSmallIcon(R.drawable.agecare_notification)
            .setContentTitle(if (plan.test) "AgeCare · Prueba de alarma" else "AgeCare · Alarma")
            .setContentText(if (plan.test) "Esta es una prueba de sonido." else "Abre AgeCare para consultar el recordatorio.")
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(Notification.CATEGORY_ALARM)
            .setOnlyAlertOnce(alertOnce)
            .setContentIntent(launch)
            .setDeleteIntent(action(context, plan, DISMISS))
            .addAction(Notification.Action.Builder(null, "Detener", action(context, plan, STOP)).build())
            .addAction(Notification.Action.Builder(null, "Posponer 10 min", action(context, plan, SNOOZE)).build())
            .addAction(Notification.Action.Builder(null, "Abrir", launch).build())
        if (player && Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    fun promote(service: Service) {
        initialize(service)
        val plan = first(service)
        val notice = if (plan == null) {
            Notification.Builder(service, CHANNEL)
                .setGroup("agecare_care_active_v1")
                .setGroupAlertBehavior(Notification.GROUP_ALERT_ALL)
                .setSmallIcon(R.drawable.agecare_notification)
                .setContentTitle("AgeCare")
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .build()
        } else notification(service, plan, true)
        service.startForeground(NOTICE, notice)
        promotionPending = false
    }

    private fun refreshPlayer(context: Context) {
        val plan = first(context)
        if (plan == null) {
            val player = CareAlarmPlayer.active
            if (player == null) notifications(context).cancel(NOTICE) else player.finishPlayback()
        } else if (ringNoticeVisible(context)) {
            notifications(context).notify(NOTICE, notification(context, plan, CareAlarmPlayer.active != null))
        }
    }

    fun ringNoticeVisible(context: Context) =
        notifications(context).activeNotifications.any { it.id == NOTICE }

    private fun missed(context: Context) = plans(context).filter { it.phase == "missed" }

    private fun refreshMissed(context: Context) {
        val manager = notifications(context)
        val plan = missed(context).maxByOrNull { it.at }
        if (plan != null) initialize(context)
        if (plan == null || !manager.areNotificationsEnabled() || !unreviewedChannelEnabled(context)) {
            manager.cancel(MISSED_NOTICE)
            return
        }
        manager.notify(MISSED_NOTICE, Notification.Builder(context, MISSED_CHANNEL)
            .setGroup("agecare_care_missed_v1")
            .setSmallIcon(R.drawable.agecare_notification)
            .setContentTitle("AgeCare")
            .setContentText("Tienes un recordatorio sin revisar")
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open(context, plan))
            .setDeleteIntent(action(context, plan, DISMISS_MISSED))
            .build())
    }

    private fun markMissed(context: Context, plan: Plan) {
        armed.remove(plan.id)
        alarms(context).cancel(action(context, plan, FIRE))
        alarms(context).cancel(action(context, plan, EXPIRE))
        write(context, plan.copy(phase = "missed"))
    }

    fun dismiss(context: Context, id: Int, expectedTime: Long, unreviewed: Boolean = false) {
        val group = if (unreviewed) missed(context) else ringing(context)
        if (group.none { it.id == id && it.at == expectedTime }) return
        for (plan in group) {
            if (unreviewed) remove(context, plan) else markMissed(context, plan)
        }
        if (!unreviewed) refreshPlayer(context)
        refreshMissed(context)
    }

    var denyPromotionForTest = false

    fun fire(context: Context, id: Int, expectedTime: Long) {
        val due = plans(context).firstOrNull { it.id == id && it.at == expectedTime } ?: return
        if (due.phase != "scheduled" && due.phase != "snoozed") return
        armed.remove(id)
        if (!permitted(context)) {
            markMissed(context, due)
            refreshMissed(context)
            return
        }
        val active = due.copy(at = System.currentTimeMillis(), phase = "ringing")
        write(context, active)
        alarms(context).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, active.at + MAX_RING, action(context, active, EXPIRE))
        if (CareAlarmPlayer.active != null || promotionPending) {
            refreshPlayer(context)
            return
        }
        promotionPending = true
        try {
            check(!denyPromotionForTest) { "QA foreground-service denial" }
            context.startForegroundService(Intent(context, CareAlarmPlayer::class.java))
            return
        } catch (_: IllegalStateException) {
            // Inexact alarms do not always qualify for a foreground-service start.
        } catch (_: SecurityException) {
            // Android can deny foreground-service permission after the alarm was armed.
        }
        promotionPending = false
        // This delivery is a new alarm, even when the group already has a notice.
        first(context)?.let {
            notifications(context).notify(NOTICE, notification(context, it, player = false, alertOnce = false))
        }
    }

    fun respond(context: Context, id: Int, snooze: Boolean, expectedTime: Long? = null) {
        val active = ringing(context)
        if (active.none { it.id == id && (expectedTime == null || expectedTime == it.at) }) return
        val next = System.currentTimeMillis() + SNOOZE_DELAY
        for (plan in active) {
            if (snooze) {
                val shift = plan.copy(at = next, phase = "snoozed")
                alarms(context).cancel(action(context, plan, EXPIRE))
                write(context, shift)
                runCatching { arm(context, shift) }
            } else {
                remove(context, plan)
            }
        }
        refreshPlayer(context)
    }

    fun acceptOpen(context: Context, intent: Intent): List<Int>? {
        val id = intent.getIntExtra(ID, -1)
        val token = intent.getStringExtra(OPEN_TOKEN) ?: return null
        val selected = plans(context).firstOrNull { it.id == id && it.openToken == token } ?: return null
        val group = when (selected.phase) {
            "ringing" -> ringing(context)
            "missed" -> missed(context)
            else -> return null
        }
        group.forEach { remove(context, it) }
        if (selected.phase == "ringing") refreshPlayer(context) else refreshMissed(context)
        return group.map { it.id }
    }

    fun expire(context: Context): Long? {
        val now = System.currentTimeMillis()
        var expired = false
        for (plan in ringing(context)) {
            if (plan.at + MAX_RING <= now) {
                markMissed(context, plan)
                expired = true
            }
        }
        if (expired) {
            refreshPlayer(context)
            refreshMissed(context)
        }
        return ringing(context).minOfOrNull { it.at + MAX_RING - now }
    }

    fun rearm(context: Context, boot: Boolean = false) {
        val now = System.currentTimeMillis()
        for (plan in plans(context)) {
            when (plan.phase) {
                "missed" -> if (plan.at < now - MISS_WINDOW) remove(context, plan)
                "ringing" -> if (boot || plan.at + MAX_RING <= now ||
                         (!promotionPending && CareAlarmPlayer.active == null && !ringNoticeVisible(context))) {
                    if (plan.at >= now - MISS_WINDOW) markMissed(context, plan) else remove(context, plan)
                }
                "scheduled", "snoozed" -> if (plan.at <= now) {
                    // On the same process, an already submitted alarm may still be in
                    // Android's delivery window. Leave a live request alone.
                    if (boot || plan.id !in armed || confirmedExact != exact(context) || plan.at < now - MAX_RING) {
                        if (plan.at >= now - MISS_WINDOW) markMissed(context, plan) else remove(context, plan)
                    }
                } else {
                    runCatching { arm(context, plan) }
                }
            }
        }
        refreshMissed(context)
    }

    fun leaveUnreviewed(context: Context) {
        first(context)?.let { dismiss(context, it.id, it.at) }
    }

    fun dropRequestForTest(context: Context, id: Int) {
        val plan = plans(context).first { it.id == id }
        alarms(context).cancel(action(context, plan, FIRE))
        armed.remove(id)
    }
}

class CareAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(CareAlarm.ID, -1)
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED -> CareAlarm.rearm(context, boot = true)
            Intent.ACTION_MY_PACKAGE_REPLACED, AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED ->
                CareAlarm.rearm(context)
            CareAlarm.FIRE -> CareAlarm.fire(context, id, intent.getLongExtra(CareAlarm.TIME, -1L))
            CareAlarm.STOP, CareAlarm.SNOOZE -> CareAlarm.respond(
                context, id, intent.action == CareAlarm.SNOOZE, intent.getLongExtra(CareAlarm.TIME, -1L))
            CareAlarm.DISMISS, CareAlarm.DISMISS_MISSED -> CareAlarm.dismiss(
                context, id, intent.getLongExtra(CareAlarm.TIME, -1L), intent.action == CareAlarm.DISMISS_MISSED)
            CareAlarm.EXPIRE -> CareAlarm.expire(context)
        }
    }
}

class CareAlarmPlayer : Service() {
    companion object {
        private const val CONTROLS_WAIT_MS = 10_000L

        var active: CareAlarmPlayer? = null
            private set
        fun playing(): Boolean = active?.player?.isPlaying == true
    }

    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var pausedForHelp = false
    private var promotedAt = 0L
    private val controls = object : Runnable {
        override fun run() {
            val service = this@CareAlarmPlayer
            val remaining = CareAlarm.expire(service)
            if (remaining == null) {
                if (active === service) finishPlayback()
                return
            }
            if (!CareAlarm.permitted(service)) {
                CareAlarm.leaveUnreviewed(service)
                return
            }
            if (!CareAlarm.ringNoticeVisible(service)) {
                // Wait for the first notification to be posted before ever starting audio.
                if (player != null || android.os.SystemClock.elapsedRealtime() - promotedAt >= CONTROLS_WAIT_MS) {
                    CareAlarm.leaveUnreviewed(service)
                    return
                }
            } else if (IncomingHelp.hasPriority) {
                if (runCatching { pauseForHelp() }.isFailure) {
                    CareAlarm.leaveUnreviewed(service)
                    return
                }
            } else if (pausedForHelp) {
                pausedForHelp = false
                if (runCatching { player?.start() }.isFailure) {
                    CareAlarm.leaveUnreviewed(service)
                    return
                }
            } else if (player == null) {
                val audio = runCatching {
                    MediaPlayer.create(service, R.raw.agecare_care_alarm, CareAlarm.audio(), 0)
                }.getOrNull()
                if (audio == null) {
                    CareAlarm.leaveUnreviewed(service)
                    return
                }
                player = audio
                try {
                    audio.setWakeMode(service, PowerManager.PARTIAL_WAKE_LOCK)
                    audio.isLooping = true
                    audio.start()
                } catch (_: RuntimeException) {
                    CareAlarm.leaveUnreviewed(service)
                    return
                }
            }
            handler.postDelayed(this, remaining.coerceIn(1L, 300L))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    fun pauseForHelp() {
        val audio = player ?: return
        if (!pausedForHelp) {
            audio.pause()
            pausedForHelp = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        CareAlarm.promote(this)
        active = this
        promotedAt = android.os.SystemClock.elapsedRealtime()
        handler.removeCallbacks(controls)
        controls.run()
        return START_NOT_STICKY
    }

    fun finishPlayback() {
        handler.removeCallbacks(controls)
        player?.release()
        player = null
        pausedForHelp = false
        if (active === this) active = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(controls)
        player?.release()
        if (active === this) active = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
