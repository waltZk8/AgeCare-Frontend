package cl.agecare.app

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.app.NotificationManager
import androidx.work.WorkInfo
import androidx.work.WorkManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.channels.FileLock
import java.nio.channels.OverlappingFileLockException

class CareAlarmPlugin : FlutterPlugin {
    private companion object {
        val processGuard = Any()
        val lockedFiles = mutableSetOf<Boolean>()
    }

    private var channel: MethodChannel? = null
    private val pendingTap = linkedSetOf<Int>()
    private var pendingHelpTap: String? = null
    private val locks = mutableMapOf<Boolean, Pair<RandomAccessFile, FileLock>>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        val messenger = MethodChannel(binding.binaryMessenger, "cl.agecare.app/care_alarms")
        channel = messenger
        messenger.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "permitted" -> result.success(CareAlarm.permitted(context))
                    "unreviewedChannelEnabled" -> {
                        CareAlarm.initialize(context)
                        result.success(CareAlarm.unreviewedChannelEnabled(context))
                    }
                    "schedule" -> {
                        val id = requireNotNull(call.argument<Int>("id"))
                        val time = requireNotNull(call.argument<Number>("time")).toLong()
                        CareAlarm.schedule(context, CareAlarm.Plan(id, time, call.argument<Boolean>("test") == true, "scheduled"))
                        result.success(null)
                    }
                    "cancel" -> {
                        CareAlarm.cancel(context, requireNotNull(call.argument<Int>("id")))
                        result.success(null)
                    }
                    "phases" -> result.success(CareAlarm.phases(context))
                    "pending" -> result.success(CareAlarm.pending(context))
                    "rearm" -> {
                        CareAlarm.rearm(context)
                        result.success(null)
                    }
                    "helpPermitted" -> result.success(IncomingHelp.permitted(context))
                    "offerHelp" -> result.success(IncomingHelp.offer(context,
                        requireNotNull(call.argument<String>("id")),
                        requireNotNull(call.argument<Number>("expires")).toLong(),
                        call.argument<Boolean>("test") == true, call.argument<String>("patient")))
                    "helpPatient" -> result.success(IncomingHelp.patient(context, requireNotNull(call.arguments as? String)))
                    "resolveHelp" -> {
                        IncomingHelp.resolve(context, requireNotNull(call.arguments as? String))
                        result.success(null)
                    }
                    "takeHelpTap" -> {
                        result.success(pendingHelpTap)
                        pendingHelpTap = null
                    }
                    "clearIncomingHelp" -> {
                        pendingHelpTap = null
                        IncomingHelp.clear(context)
                        result.success(null)
                    }
                    "qaCareServiceDenied" -> {
                        check(context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
                        CareAlarm.denyPromotionForTest = call.arguments == true
                        result.success(null)
                    }
                    "qaHelpPlaying", "qaHelpSilence", "qaHelpNotices", "qaHelpBody", "qaHelpAttend", "qaHelpFail" -> {
                        check(context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
                        if (call.method == "qaHelpPlaying") result.success(IncomingHelpPlayer.playing())
                        else if (call.method == "qaHelpNotices") {
                            val manager = requireNotNull(context.getSystemService(NotificationManager::class.java))
                            result.success(manager.activeNotifications.filter {
                                it.notification.channelId.startsWith("agecare_incoming_help")
                            }.map {
                                mapOf("channel" to it.notification.channelId,
                                    "group" to it.notification.group,
                                    "summary" to (it.notification.flags and android.app.Notification.FLAG_GROUP_SUMMARY != 0),
                                    "title" to it.notification.extras.getCharSequence(android.app.Notification.EXTRA_TITLE)?.toString(),
                                    "text" to it.notification.extras.getCharSequence(android.app.Notification.EXTRA_TEXT)?.toString(),
                                    "body" to (it.notification.contentIntent != null),
                                    "auto_cancel" to (it.notification.flags and android.app.Notification.FLAG_AUTO_CANCEL != 0),
                                    "id" to it.tag,
                                    "actions" to it.notification.actions?.map { action -> action.title.toString() }.orEmpty())
                            })
                        }
                        else {
                            val manager = requireNotNull(context.getSystemService(NotificationManager::class.java))
                            val selectedChannel = if (call.arguments == true) "agecare_incoming_help_missed_v1" else "agecare_incoming_help_v1"
                            val notice = manager.activeNotifications.first { it.notification.channelId == selectedChannel &&
                                it.notification.flags and android.app.Notification.FLAG_GROUP_SUMMARY == 0 }
                            when (call.method) {
                                "qaHelpBody" -> requireNotNull(notice.notification.contentIntent).send()
                                "qaHelpAttend" -> notice.notification.actions.first { it.title.toString() == "Voy a atender" }.actionIntent.send()
                                "qaHelpFail" -> IncomingHelp.active?.let { IncomingHelp.finish(context, it.id, missed = true) }
                                else -> notice.notification.actions.first { it.title.toString() == "Silenciar" }.actionIntent.send()
                            }
                            result.success(null)
                        }
                    }
                    "clear" -> {
                        CareAlarm.clear(context)
                        pendingTap.clear()
                        result.success(null)
                    }
                    "takeTap" -> {
                        val ids = pendingTap.toList().takeIf { it.isNotEmpty() }
                        pendingTap.clear()
                        result.success(ids)
                    }
                    "tryLock" -> result.success(tryLock(context, call.arguments == true))
                    "hasWaitingReminderWork" -> {
                        val name = requireNotNull(call.arguments as? String)
                        val work = WorkManager.getInstance(context).getWorkInfosForUniqueWork(name)
                        work.addListener({
                            try {
                                result.success(work.get().any {
                                    it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.BLOCKED
                                })
                            } catch (_: Exception) {
                                result.error("CARE_ALARM_ERROR", "No se pudo comprobar la tarea de agenda.", null)
                            }
                        }, context.mainExecutor)
                    }
                    "unlock" -> {
                        unlock(call.arguments == true)
                        result.success(null)
                    }
                    "qaNotice", "qaAction", "qaDismiss", "qaPlaying", "qaDropRequest" -> {
                        check(context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
                        val manager = requireNotNull(context.getSystemService(NotificationManager::class.java))
                        val id = if (call.arguments == true) CareAlarm.MISSED_NOTICE else CareAlarm.NOTICE
                        val notice = manager.activeNotifications.firstOrNull { it.id == id }?.notification
                        when (call.method) {
                            "qaNotice" -> result.success(notice?.let { mapOf("channel" to it.channelId,
                                "group" to it.group,
                                "summary" to (it.flags and android.app.Notification.FLAG_GROUP_SUMMARY != 0),
                                "title" to it.extras.getCharSequence(android.app.Notification.EXTRA_TITLE)?.toString(),
                                "text" to it.extras.getCharSequence(android.app.Notification.EXTRA_TEXT)?.toString(),
                                "sound" to manager.getNotificationChannel(it.channelId)?.sound?.toString(),
                                "actions" to it.actions?.map { action -> action.title.toString() }) })
                            "qaAction" -> {
                                val title = call.arguments as String
                                requireNotNull(notice?.actions?.firstOrNull { it.title.toString() == title })
                                    .actionIntent.send()
                                result.success(null)
                            }
                            "qaDismiss" -> {
                                requireNotNull(notice?.deleteIntent).send()
                                result.success(null)
                            }
                            "qaPlaying" -> result.success(CareAlarmPlayer.playing())
                            "qaDropRequest" -> {
                                CareAlarm.dropRequestForTest(context, call.arguments as Int)
                                result.success(null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("CARE_ALARM_ERROR", "No se pudo gestionar la alarma.", null)
            }
        }
    }

    fun captureTap(context: Context, intent: Intent?, notify: Boolean = false) {
        if (intent?.action == IncomingHelp.OPEN) {
            intent.action = null
            val id = IncomingHelp.captureTap(context, intent) ?: return
            pendingHelpTap = id
            if (notify) channel?.invokeMethod("helpTap", null)
            return
        }
        if (intent?.action != CareAlarm.OPEN) return
        intent.action = null
        val ids = runCatching { CareAlarm.acceptOpen(context, intent) }.getOrNull() ?: return
        pendingTap.addAll(ids)
        if (notify) channel?.invokeMethod("tap", null)
    }

    fun rearm(context: Context) {
        runCatching { CareAlarm.rearm(context) }
    }

    private fun tryLock(context: Context, hintQueue: Boolean): Boolean = synchronized(processGuard) {
        if (hintQueue in lockedFiles) return false
        val name = if (hintQueue) "agecare-reminder-hint.lock" else "agecare-reminder.lock"
        val file = RandomAccessFile(File(context.noBackupFilesDir, name), "rw")
        try {
            // The OS releases the lock if the process dies. Java also rejects
            // overlapping locks held by separate engines in the same process.
            val lock = file.channel.tryLock() ?: return false
            locks[hintQueue] = file to lock
            lockedFiles.add(hintQueue)
            return true
        } catch (_: OverlappingFileLockException) {
            return false
        } finally {
            if (hintQueue !in locks) file.close()
        }
    }

    private fun unlock(hintQueue: Boolean) = synchronized(processGuard) {
        val (file, lock) = locks.remove(hintQueue) ?: return
        try {
            lock.release()
        } finally {
            lockedFiles.remove(hintQueue)
            file.close()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        for (hintQueue in locks.keys.toList()) {
            runCatching { unlock(hintQueue) }
        }
    }
}
