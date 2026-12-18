package vn.edu.aipms.ai_pms_mobile

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import androidx.core.content.ContextCompat
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

/**
 * Central Android OS notification, exact 30-minute meeting alarm, Direct Reply, and
 * Android 11+ Bubble / Floating Chat Head dispatcher for AI-PMS.
 */
internal object AipmsNotificationHelper {
    const val CHANNEL_MEETINGS = "aipms_meetings"
    const val CHANNEL_MEETING_ALARM = "aipms_meeting_alarm"
    const val CHANNEL_CHAT = "aipms_chat_messages"
    const val CHANNEL_GENERAL = "aipms_general"
    const val CHANNEL_BACKGROUND = "aipms_background_sync"

    const val EXTRA_ENTITY_TYPE = "aipms_entity_type"
    const val EXTRA_ENTITY_ID = "aipms_entity_id"
    const val EXTRA_PROJECT_ID = "aipms_project_id"
    const val EXTRA_TITLE = "aipms_title"
    const val EXTRA_CONVERSATION_ID = "aipms_conversation_id"
    const val EXTRA_START_AT_MS = "aipms_start_at_ms"
    const val EXTRA_PROJECT_CODE = "aipms_project_code"
    const val EXTRA_REMINDER_KEY = "aipms_reminder_key"
    const val EXTRA_STOP_ALARM = "aipms_stop_meeting_alarm"
    const val KEY_DIRECT_REPLY = "aipms_direct_reply_text"

    private const val THIRTY_MIN_MS = 30L * 60L * 1000L
    private const val FPT_PRIMARY_BLUE = 0xFF0066B3.toInt()

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val meetings = NotificationChannel(
            CHANNEL_MEETINGS,
            "Nhắc lịch họp (trước 30 phút)",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Thông báo nhắc trước 30 phút khi sắp đến giờ họp đồ án hoặc Review Chặng."
            enableVibration(true)
            enableLights(true)
            lightColor = FPT_PRIMARY_BLUE
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }

        val meetingAlarm = NotificationChannel(
            CHANNEL_MEETING_ALARM,
            "Chuông báo lịch họp (trước 30 phút)",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Phát chuông báo thức trước 30 phút khi sắp đến giờ họp; chạm để tắt chuông."
            enableVibration(false)
            setSound(null, null)
            enableLights(true)
            lightColor = FPT_PRIMARY_BLUE
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setBypassDnd(true)
        }

        val chat = NotificationChannel(
            CHANNEL_CHAT,
            "Tin nhắn & Bong bóng chat",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Tin nhắn nhóm đồ án, nhắn trực tiếp và bong bóng chat nổi."
            enableVibration(true)
            enableLights(true)
            lightColor = FPT_PRIMARY_BLUE
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setAllowBubbles(true)
            }
        }

        val general = NotificationChannel(
            CHANNEL_GENERAL,
            "Thông báo đồ án & công việc",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Thông báo công việc, báo cáo tiến độ, nhận xét tài liệu và mốc kiểm tra."
            enableVibration(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }

        val background = NotificationChannel(
            CHANNEL_BACKGROUND,
            "Đồng bộ thông báo nền",
            NotificationManager.IMPORTANCE_MIN,
        ).apply {
            description = "Giữ kết nối nhẹ để nhận thông báo và bong bóng chat khi thoát ứng dụng."
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }

        manager.createNotificationChannels(
            listOf(meetings, meetingAlarm, chat, general, background),
        )
    }

    fun isNotificationsPermissionGranted(context: Context): Boolean {
        val enabledBySystem = NotificationManagerCompat.from(context).areNotificationsEnabled()
        if (!enabledBySystem) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    fun canDrawOverlays(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return Settings.canDrawOverlays(context)
    }

    fun createDeepLinkPendingIntent(
        context: Context,
        requestCode: Int,
        entityType: String,
        entityId: Long,
        projectId: Long? = null,
        title: String? = null,
        conversationId: String? = null,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_ENTITY_TYPE, entityType)
            putExtra(EXTRA_ENTITY_ID, entityId)
            if (projectId != null && projectId > 0L) {
                putExtra(EXTRA_PROJECT_ID, projectId)
            }
            if (!title.isNullOrBlank()) {
                putExtra(EXTRA_TITLE, title)
            }
            if (!conversationId.isNullOrBlank()) {
                putExtra(EXTRA_CONVERSATION_ID, conversationId)
            }
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getActivity(context, requestCode, intent, flags)
    }

    fun showGeneralNotification(
        context: Context,
        notificationId: Int,
        title: String,
        body: String,
        entityType: String? = null,
        entityId: Long = 0L,
        projectId: Long? = null,
        channelId: String = CHANNEL_GENERAL,
    ) {
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context)) return
        if (!isNotificationsPermissionGranted(context)) return
        ensureChannels(context)

        val safeTitle = title.trim().ifEmpty { "Thông báo AI-PMS" }
        val safeBody = body.trim().ifEmpty { "Bạn có cập nhật mới trong AI-PMS." }
        val resolvedType = entityType?.trim()?.uppercase(Locale.ROOT)?.ifEmpty { "INBOX" } ?: "INBOX"
        val pendingIntent = createDeepLinkPendingIntent(
            context = context,
            requestCode = 10000 + abs(notificationId % 50000),
            entityType = resolvedType,
            entityId = entityId,
            projectId = projectId,
            title = safeTitle,
        )

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_stat_aipms)
            .setColor(FPT_PRIMARY_BLUE)
            .setContentTitle(safeTitle)
            .setContentText(safeBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(safeBody))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)

        NotificationManagerCompat.from(context).notify(notificationId, builder.build())
    }

    fun showMeetingReminderNotification(
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String?,
        startAtMs: Long,
        projectId: Long?,
        sourceType: String = "MEETING",
    ) {
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context)) return
        if (!AipmsNotificationPrefs.isMeetingRemindersEnabled(context)) return
        if (!isNotificationsPermissionGranted(context)) return
        ensureChannels(context)

        val nowMs = System.currentTimeMillis()
        val diffMin = ((startAtMs - nowMs) / 60000L).toInt()
        val leadLabel = when {
            diffMin <= 1 -> "Sắp bắt đầu ngay"
            diffMin in 27..33 -> "Sắp họp sau 30 phút"
            else -> "Sắp họp sau $diffMin phút"
        }
        val timeFmt = SimpleDateFormat("HH:mm · dd/MM", Locale.getDefault())
        val formattedTime = timeFmt.format(Date(startAtMs))
        val safeMeetingTitle = title.trim().ifEmpty { "Cuộc họp đồ án" }
        val prefix = if (!projectCode.isNullOrBlank()) "$projectCode · " else ""
        val notifTitle = "$leadLabel: $safeMeetingTitle"
        val notifBody = "${prefix}Bắt đầu lúc $formattedTime. Nhấn để mở chi tiết lịch họp và vào phòng video."

        val notifId = 30000 + abs((meetingId % 10000).toInt())
        val pendingIntent = createDeepLinkPendingIntent(
            context = context,
            requestCode = notifId,
            entityType = sourceType.uppercase(Locale.ROOT),
            entityId = meetingId,
            projectId = projectId,
            title = safeMeetingTitle,
        )

        val builder = NotificationCompat.Builder(context, CHANNEL_MEETINGS)
            .setSmallIcon(R.drawable.ic_stat_aipms)
            .setColor(FPT_PRIMARY_BLUE)
            .setContentTitle(notifTitle)
            .setContentText(notifBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(notifBody))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_EVENT)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .addAction(
                0,
                "Mở chi tiết họp",
                pendingIntent,
            )

        NotificationManagerCompat.from(context).notify(notifId, builder.build())
    }

    fun showChatMessageNotification(
        context: Context,
        conversationId: String,
        conversationTitle: String,
        senderName: String,
        messageBody: String,
        openOutsideBubble: Boolean = true,
        isOwnConfirmation: Boolean = false,
    ) {
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context)) return
        ensureChannels(context)

        val convLongId = conversationId.toLongOrNull() ?: 0L
        val safeTitle = conversationTitle.trim().ifEmpty { senderName.trim().ifEmpty { "Trò chuyện AI-PMS" } }
        val safeSender = senderName.trim().ifEmpty { "Thành viên" }
        val safeBody = messageBody.trim().ifEmpty { "Đã gửi một tệp đính kèm" }

        if (!isOwnConfirmation) {
            AipmsNotificationPrefs.appendChatBubbleMessage(
                context = context,
                conversationId = conversationId,
                senderName = safeSender,
                body = safeBody,
                isOwn = false,
            )
        }

        if (isNotificationsPermissionGranted(context)) {
            val notifId = 50000 + abs(conversationId.hashCode() % 10000)
            val contentIntent = createDeepLinkPendingIntent(
                context = context,
                requestCode = notifId,
                entityType = "CHAT",
                entityId = convLongId,
                title = safeTitle,
                conversationId = conversationId,
            )

            val shortcutId = "aipms_conv_$conversationId"
            val icon = IconCompat.createWithResource(context, R.mipmap.ic_launcher)
            val selfPerson = Person.Builder()
                .setName(AipmsNotificationPrefs.getUserName(context))
                .setKey("self")
                .build()
            val senderPerson = Person.Builder()
                .setName(safeSender)
                .setKey("sender_$conversationId")
                .setIcon(icon)
                .setImportant(true)
                .build()

            val messagingStyle = NotificationCompat.MessagingStyle(selfPerson)
                .setConversationTitle(if (safeTitle != safeSender) safeTitle else null)
                .setGroupConversation(safeTitle != safeSender)

            val history = AipmsNotificationPrefs.getChatBubbleHistory(context, conversationId)
            val start = maxOf(0, history.length() - 5)
            for (i in start until history.length()) {
                val item = history.optJSONObject(i) ?: continue
                val text = item.optString("body")
                val ts = item.optLong("timestampMs", System.currentTimeMillis())
                val own = item.optBoolean("isOwn", false)
                val who = if (own) {
                    selfPerson
                } else {
                    Person.Builder()
                        .setName(item.optString("senderName", safeSender))
                        .setIcon(icon)
                        .build()
                }
                messagingStyle.addMessage(text, ts, who)
            }

            // Publish dynamic shortcut for Android 11+ native Conversation Bubbles & ranking.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                try {
                    val launchIntent = Intent(context, MainActivity::class.java).apply {
                        action = Intent.ACTION_VIEW
                        putExtra(EXTRA_ENTITY_TYPE, "CHAT")
                        putExtra(EXTRA_ENTITY_ID, convLongId)
                        putExtra(EXTRA_CONVERSATION_ID, conversationId)
                        putExtra(EXTRA_TITLE, safeTitle)
                    }
                    val shortcut = ShortcutInfoCompat.Builder(context, shortcutId)
                        .setShortLabel(safeTitle.take(24))
                        .setLongLabel(safeTitle.take(64))
                        .setIcon(icon)
                        .setPerson(senderPerson)
                        .setLongLived(true)
                        .setLocusId(LocusIdCompat(shortcutId))
                        .setIntent(launchIntent)
                        .build()
                    ShortcutManagerCompat.pushDynamicShortcut(context, shortcut)
                } catch (_: Throwable) {
                    // Best-effort shortcut publishing.
                }
            }

            // Direct Reply right from Android Notification Shade (API 24+, works on Android 9 LDPlayer!).
            val remoteInput = RemoteInput.Builder(KEY_DIRECT_REPLY)
                .setLabel("Trả lời nhanh…")
                .build()
            val replyIntent = Intent(context, NotificationReplyReceiver::class.java).apply {
                putExtra(EXTRA_CONVERSATION_ID, conversationId)
                putExtra(EXTRA_TITLE, safeTitle)
            }
            val replyFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val replyPendingIntent = PendingIntent.getBroadcast(
                context,
                notifId + 10000,
                replyIntent,
                replyFlags,
            )
            val replyAction = NotificationCompat.Action.Builder(
                0,
                "Trả lời nhanh",
                replyPendingIntent,
            )
                .addRemoteInput(remoteInput)
                .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
                .setShowsUserInterface(false)
                .build()

            val builder = NotificationCompat.Builder(context, CHANNEL_CHAT)
                .setSmallIcon(R.drawable.ic_stat_aipms)
                .setColor(FPT_PRIMARY_BLUE)
                .setStyle(messagingStyle)
                .setShortcutId(shortcutId)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setDefaults(if (isOwnConfirmation) 0 else NotificationCompat.DEFAULT_ALL)
                .setOnlyAlertOnce(isOwnConfirmation)
                .setAutoCancel(true)
                .setContentIntent(contentIntent)
                .addAction(replyAction)

            // Attach native Android 11+ BubbleMetadata when supported.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                AipmsNotificationPrefs.isChatBubbleEnabled(context)
            ) {
                try {
                    val bubbleFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                    val bubbleIntent = Intent(context, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                        putExtra(EXTRA_ENTITY_TYPE, "CHAT")
                        putExtra(EXTRA_ENTITY_ID, convLongId)
                        putExtra(EXTRA_CONVERSATION_ID, conversationId)
                        putExtra(EXTRA_TITLE, safeTitle)
                    }
                    val bubblePending = PendingIntent.getActivity(
                        context,
                        notifId + 20000,
                        bubbleIntent,
                        bubbleFlags,
                    )
                    val bubbleMeta = NotificationCompat.BubbleMetadata.Builder(bubblePending, icon)
                        .setDesiredHeight(600)
                        .setAutoExpandBubble(false)
                        .setSuppressNotification(false)
                        .build()
                    builder.setBubbleMetadata(bubbleMeta)
                } catch (_: Throwable) {
                    // Fallback gracefully on OEMs with restricted Bubble support.
                }
            }

            NotificationManagerCompat.from(context).notify(notifId, builder.build())
        }

        // Launch Messenger-style floating Chat Head Bubble OUTSIDE the app on Android 8–16!
        if (openOutsideBubble &&
            !isOwnConfirmation &&
            AipmsNotificationPrefs.isChatBubbleEnabled(context) &&
            canDrawOverlays(context)
        ) {
            ChatHeadOverlayService.showIncomingMessage(
                context = context,
                conversationId = conversationId,
                conversationTitle = safeTitle,
                senderName = safeSender,
                messageBody = safeBody,
            )
        }
    }

    fun syncMeetingReminders(context: Context, meetings: JSONArray): Int {
        cancelAllMeetingReminders(context, clearStorage = false)
        AipmsNotificationPrefs.saveScheduledMeetings(context, meetings)
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context) ||
            !AipmsNotificationPrefs.isMeetingRemindersEnabled(context)
        ) {
            return 0
        }
        return scheduleArray(context, meetings)
    }

    fun rescheduleStoredMeetings(context: Context): Int {
        if (!AipmsNotificationPrefs.hasActiveSession(context)) return 0
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context) ||
            !AipmsNotificationPrefs.isMeetingRemindersEnabled(context)
        ) {
            return 0
        }
        return scheduleArray(context, AipmsNotificationPrefs.getScheduledMeetings(context))
    }

    private fun scheduleArray(context: Context, meetings: JSONArray): Int {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nowMs = System.currentTimeMillis()
        var scheduledCount = 0

        for (i in 0 until meetings.length()) {
            val item = meetings.optJSONObject(i) ?: continue
            val id = item.optLong("id", 0L)
            val startAtMs = item.optLong("startAtMs", 0L)
            if (id <= 0L || startAtMs <= nowMs) continue

            val title = item.optString("title", "Cuộc họp đồ án")
            val projectCode = item.optString("projectCode", "")
            val projectId = item.optLong("projectId", 0L)
            val sourceType = item.optString("sourceType", "MEETING")
            val reminderKey = "${sourceType}_${id}_${startAtMs}"
            val triggerAtMs = startAtMs - THIRTY_MIN_MS

            if (triggerAtMs <= nowMs) {
                // Meeting starts within the next 30 minutes: honor mute & alarm-sound settings.
                if (AipmsNotificationPrefs.isMeetingMuted(context, id, sourceType)) {
                    continue
                }
                if (!AipmsNotificationPrefs.isMeetingFired(context, reminderKey)) {
                    AipmsNotificationPrefs.markMeetingFired(context, reminderKey)
                    if (AipmsNotificationPrefs.isMeetingAlarmSoundEnabled(context)) {
                        MeetingAlarmRingService.startAlarm(
                            context = context,
                            meetingId = id,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = if (projectId > 0L) projectId else null,
                            sourceType = sourceType,
                        )
                    } else {
                        showMeetingReminderNotification(
                            context = context,
                            meetingId = id,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = if (projectId > 0L) projectId else null,
                            sourceType = sourceType,
                        )
                    }
                }
                continue
            }

            val pendingIntent = buildMeetingAlarmIntent(
                context = context,
                meetingId = id,
                title = title,
                projectCode = projectCode,
                startAtMs = startAtMs,
                projectId = projectId,
                sourceType = sourceType,
                reminderKey = reminderKey,
            )

            try {
                val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                    alarmManager.canScheduleExactAlarms()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    if (canExact) {
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            triggerAtMs,
                            pendingIntent,
                        )
                    } else {
                        alarmManager.setAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            triggerAtMs,
                            pendingIntent,
                        )
                    }
                } else {
                    alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                }
                scheduledCount++
            } catch (_: Throwable) {
                // Fallback gracefully if OEM blocks exact alarm.
                try {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                    scheduledCount++
                } catch (_: Throwable) {
                }
            }
        }
        return scheduledCount
    }

    fun cancelAllMeetingReminders(context: Context, clearStorage: Boolean = true) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val existing = AipmsNotificationPrefs.getScheduledMeetings(context)
        for (i in 0 until existing.length()) {
            val item = existing.optJSONObject(i) ?: continue
            val id = item.optLong("id", 0L)
            val startAtMs = item.optLong("startAtMs", 0L)
            val sourceType = item.optString("sourceType", "MEETING")
            if (id <= 0L) continue
            val pi = buildMeetingAlarmIntent(
                context = context,
                meetingId = id,
                title = item.optString("title", ""),
                projectCode = item.optString("projectCode", ""),
                startAtMs = startAtMs,
                projectId = item.optLong("projectId", 0L),
                sourceType = sourceType,
                reminderKey = "${sourceType}_${id}_${startAtMs}",
            )
            alarmManager.cancel(pi)
            pi.cancel()
        }
        if (clearStorage) {
            AipmsNotificationPrefs.saveScheduledMeetings(context, JSONArray())
        }
    }

    private fun buildMeetingAlarmIntent(
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String,
        startAtMs: Long,
        projectId: Long,
        sourceType: String,
        reminderKey: String,
    ): PendingIntent {
        val intent = Intent(context, MeetingReminderReceiver::class.java).apply {
            action = "vn.edu.aipms.ACTION_MEETING_REMINDER_$sourceType"
            putExtra(EXTRA_ENTITY_TYPE, sourceType)
            putExtra(EXTRA_ENTITY_ID, meetingId)
            putExtra(EXTRA_PROJECT_ID, projectId)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_PROJECT_CODE, projectCode)
            putExtra(EXTRA_START_AT_MS, startAtMs)
            putExtra(EXTRA_REMINDER_KEY, reminderKey)
        }
        val reqCode = 70000 + abs("${sourceType}_$meetingId".hashCode() % 20000)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getBroadcast(context, reqCode, intent, flags)
    }

    fun buildBackgroundSyncNotification(context: Context): Notification {
        ensureChannels(context)
        val pending = createDeepLinkPendingIntent(
            context = context,
            requestCode = 90001,
            entityType = "INBOX",
            entityId = 0L,
            title = "AI-PMS",
        )
        return NotificationCompat.Builder(context, CHANNEL_BACKGROUND)
            .setSmallIcon(R.drawable.ic_stat_aipms)
            .setColor(Color.parseColor("#0066B3"))
            .setContentTitle("AI-PMS đang bật thông báo nền")
            .setContentText("Nhận thông báo lịch họp và bong bóng chat ngoài ứng dụng.")
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(pending)
            .build()
    }
}
