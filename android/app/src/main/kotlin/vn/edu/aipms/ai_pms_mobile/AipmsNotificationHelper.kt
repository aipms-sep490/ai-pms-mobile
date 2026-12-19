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
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.ceil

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
    const val EXTRA_REMINDER_STAGE = "aipms_reminder_stage"
    const val EXTRA_STOP_ALARM = "aipms_stop_meeting_alarm"
    const val KEY_DIRECT_REPLY = "aipms_direct_reply_text"

    const val STAGE_PRE_30M = "PRE_30M"
    const val STAGE_START_SOON_2M = "START_SOON_2M"

    private const val THIRTY_MIN_MS = 30L * 60L * 1000L
    private const val TWO_MIN_MS = 2L * 60L * 1000L
    private const val FPT_PRIMARY_BLUE = 0xFF0066B3.toInt()
    private const val FPT_DANGER_RED = 0xFFBE2638.toInt()
    private val attendanceCheckExecutor = Executors.newSingleThreadExecutor()

    enum class AttendanceCheckDecision {
        NOT_ATTENDED,
        ALREADY_ATTENDED_OR_DECLINED,
        MEETING_INACTIVE,
    }

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val meetings = NotificationChannel(
            CHANNEL_MEETINGS,
            "Nhắc lịch họp (trước 30p & 2p)",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Thông báo trước 30 phút và nhắc khẩn trước 2 phút nếu chưa tham dự cuộc họp đồ án."
            enableVibration(true)
            enableLights(true)
            lightColor = FPT_PRIMARY_BLUE
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }

        val meetingAlarm = NotificationChannel(
            CHANNEL_MEETING_ALARM,
            "Chuông báo lịch họp (trước 30p & 2p)",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Phát chuông báo thức trước 30 phút và nhắc lại trước 2 phút nếu chưa tham dự; chạm để tắt chuông."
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
        reminderStage: String = STAGE_PRE_30M,
    ) {
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context)) return
        if (!AipmsNotificationPrefs.isMeetingRemindersEnabled(context)) return
        if (!isNotificationsPermissionGranted(context)) return
        ensureChannels(context)

        val isStartSoon = reminderStage.trim().uppercase(Locale.ROOT) == STAGE_START_SOON_2M
        val nowMs = System.currentTimeMillis()
        val diffMin = ceil((startAtMs - nowMs).toDouble() / 60000.0).toInt().coerceAtLeast(0)
        val leadLabel = if (isStartSoon) {
            when {
                diffMin <= 1 -> "Sắp bắt đầu ngay (chưa tham dự)"
                else -> "Sắp bắt đầu sau $diffMin phút (chưa tham dự)"
            }
        } else {
            when {
                diffMin <= 1 -> "Sắp bắt đầu ngay"
                diffMin in 27..33 -> "Sắp họp sau 30 phút"
                else -> "Sắp họp sau $diffMin phút"
            }
        }
        val timeFmt = SimpleDateFormat("HH:mm · dd/MM", Locale.getDefault())
        val formattedTime = timeFmt.format(Date(startAtMs))
        val safeMeetingTitle = title.trim().ifEmpty { "Cuộc họp đồ án" }
        val prefix = if (!projectCode.isNullOrBlank()) "$projectCode · " else ""
        val notifTitle = "$leadLabel: $safeMeetingTitle"
        val notifBody = if (isStartSoon) {
            "${prefix}Bắt đầu lúc $formattedTime · Bạn chưa tham dự cuộc họp. Nhấn để mở và tham gia ngay!"
        } else {
            "${prefix}Bắt đầu lúc $formattedTime. Nhấn để mở chi tiết lịch họp và vào phòng video."
        }

        val notifBase = if (isStartSoon) 35000 else 30000
        val notifId = notifBase + abs((meetingId % 4500).toInt())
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
            .setColor(if (isStartSoon) FPT_DANGER_RED else FPT_PRIMARY_BLUE)
            .setContentTitle(notifTitle)
            .setContentText(notifBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(notifBody))
            .setPriority(if (isStartSoon) NotificationCompat.PRIORITY_MAX else NotificationCompat.PRIORITY_HIGH)
            .setCategory(if (isStartSoon) NotificationCompat.CATEGORY_ALARM else NotificationCompat.CATEGORY_EVENT)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .addAction(
                0,
                if (isStartSoon) "Tham gia ngay" else "Mở chi tiết họp",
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
        cancelAllMeetingReminders(context, clearStorage = false)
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
        val startSoonEnabled = AipmsNotificationPrefs.isMeetingStartSoonAlertEnabled(context)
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
            val muted = AipmsNotificationPrefs.isMeetingMuted(context, id, sourceType)
            val attended = AipmsNotificationPrefs.isMeetingAttended(context, id, sourceType)

            var scheduledThisMeeting = false

            // Stage 1: 30-minute pre-meeting reminder (skip immediate fire if already in the final 2-min window).
            val key30m = "${sourceType}_${id}_${startAtMs}"
            val trigger30m = startAtMs - THIRTY_MIN_MS
            val trigger2m = startAtMs - TWO_MIN_MS

            if (trigger30m <= nowMs) {
                if (!muted && !attended && nowMs < trigger2m &&
                    !AipmsNotificationPrefs.isMeetingFired(context, key30m)
                ) {
                    AipmsNotificationPrefs.markMeetingFired(context, key30m)
                    dispatchMeetingAlert(
                        context = context,
                        meetingId = id,
                        title = title,
                        projectCode = projectCode,
                        startAtMs = startAtMs,
                        projectId = if (projectId > 0L) projectId else null,
                        sourceType = sourceType,
                        reminderStage = STAGE_PRE_30M,
                    )
                }
            } else if (!muted) {
                if (armSingleAlarm(
                        alarmManager = alarmManager,
                        context = context,
                        meetingId = id,
                        title = title,
                        projectCode = projectCode,
                        startAtMs = startAtMs,
                        projectId = projectId,
                        sourceType = sourceType,
                        reminderKey = key30m,
                        reminderStage = STAGE_PRE_30M,
                        triggerAtMs = trigger30m,
                    )
                ) {
                    scheduledThisMeeting = true
                }
            }

            // Stage 2: 2-minute pre-start alert when user has NOT attended yet.
            if (startSoonEnabled && !muted && !attended) {
                val key2m = "${sourceType}_${id}_${startAtMs}_START2M"
                if (trigger2m <= nowMs) {
                    if (!AipmsNotificationPrefs.isMeetingFired(context, key2m)) {
                        dispatchStartSoonIfUnattendedAsync(
                            context = context.applicationContext,
                            meetingId = id,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = if (projectId > 0L) projectId else null,
                            sourceType = sourceType,
                            reminderKey = key2m,
                        )
                    }
                } else {
                    if (armSingleAlarm(
                            alarmManager = alarmManager,
                            context = context,
                            meetingId = id,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = projectId,
                            sourceType = sourceType,
                            reminderKey = key2m,
                            reminderStage = STAGE_START_SOON_2M,
                            triggerAtMs = trigger2m,
                        )
                    ) {
                        scheduledThisMeeting = true
                    }
                }
            }

            if (scheduledThisMeeting) {
                scheduledCount++
            }
        }
        return scheduledCount
    }

    private fun armSingleAlarm(
        alarmManager: AlarmManager,
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String,
        startAtMs: Long,
        projectId: Long,
        sourceType: String,
        reminderKey: String,
        reminderStage: String,
        triggerAtMs: Long,
    ): Boolean {
        val pendingIntent = buildMeetingAlarmIntent(
            context = context,
            meetingId = meetingId,
            title = title,
            projectCode = projectCode,
            startAtMs = startAtMs,
            projectId = projectId,
            sourceType = sourceType,
            reminderKey = reminderKey,
            reminderStage = reminderStage,
        )
        return try {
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
            true
        } catch (_: Throwable) {
            try {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    fun dispatchMeetingAlert(
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String?,
        startAtMs: Long,
        projectId: Long?,
        sourceType: String,
        reminderStage: String,
    ) {
        if (AipmsNotificationPrefs.isMeetingAlarmSoundEnabled(context)) {
            MeetingAlarmRingService.startAlarm(
                context = context,
                meetingId = meetingId,
                title = title,
                projectCode = projectCode,
                startAtMs = startAtMs,
                projectId = projectId,
                sourceType = sourceType,
                reminderStage = reminderStage,
            )
        } else {
            showMeetingReminderNotification(
                context = context,
                meetingId = meetingId,
                title = title,
                projectCode = projectCode,
                startAtMs = startAtMs,
                projectId = projectId,
                sourceType = sourceType,
                reminderStage = reminderStage,
            )
        }
    }

    fun dispatchStartSoonIfUnattendedAsync(
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String?,
        startAtMs: Long,
        projectId: Long?,
        sourceType: String,
        reminderKey: String,
        onFinished: (() -> Unit)? = null,
    ) {
        val appCtx = context.applicationContext
        attendanceCheckExecutor.execute {
            try {
                if (!AipmsNotificationPrefs.hasActiveSession(appCtx) ||
                    !AipmsNotificationPrefs.isNotificationsEnabled(appCtx) ||
                    !AipmsNotificationPrefs.isMeetingRemindersEnabled(appCtx) ||
                    !AipmsNotificationPrefs.isMeetingStartSoonAlertEnabled(appCtx)
                ) {
                    return@execute
                }
                if (AipmsNotificationPrefs.isMeetingMuted(appCtx, meetingId, sourceType) ||
                    AipmsNotificationPrefs.isMeetingAttended(appCtx, meetingId, sourceType) ||
                    AipmsNotificationPrefs.isMeetingFired(appCtx, reminderKey)
                ) {
                    return@execute
                }

                when (checkBackendAttendanceStatus(appCtx, meetingId, sourceType)) {
                    AttendanceCheckDecision.ALREADY_ATTENDED_OR_DECLINED -> {
                        AipmsNotificationPrefs.setMeetingAttended(appCtx, meetingId, true, sourceType)
                        AipmsNotificationPrefs.markMeetingFired(appCtx, reminderKey)
                        return@execute
                    }

                    AttendanceCheckDecision.MEETING_INACTIVE -> {
                        AipmsNotificationPrefs.markMeetingFired(appCtx, reminderKey)
                        return@execute
                    }

                    AttendanceCheckDecision.NOT_ATTENDED -> {
                        AipmsNotificationPrefs.markMeetingFired(appCtx, reminderKey)
                        dispatchMeetingAlert(
                            context = appCtx,
                            meetingId = meetingId,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = projectId,
                            sourceType = sourceType,
                            reminderStage = STAGE_START_SOON_2M,
                        )
                    }
                }
            } catch (_: Throwable) {
                // Fail-open on unexpected errors so a real meeting start alert is never silently lost.
            } finally {
                onFinished?.invoke()
            }
        }
    }

    /**
     * Checks live BE meeting status, participant attendance/RSVP, and LiveKit video presence
     * before firing the 2-minute unattended alarm. Fails open (NOT_ATTENDED) when offline or
     * transient HTTP errors occur so students/lecturers don't miss meetings due to brief blips.
     */
    fun checkBackendAttendanceStatus(
        context: Context,
        meetingId: Long,
        sourceType: String,
    ): AttendanceCheckDecision {
        if (sourceType.uppercase(Locale.ROOT) != "MEETING" || meetingId <= 0L) {
            return AttendanceCheckDecision.NOT_ATTENDED
        }
        val baseUrl = AipmsNotificationPrefs.getApiBaseUrl(context) ?: return AttendanceCheckDecision.NOT_ATTENDED
        val token = AipmsNotificationPrefs.getAccessToken(context) ?: return AttendanceCheckDecision.NOT_ATTENDED
        val selfUserId = AipmsNotificationPrefs.getUserId(context)
        if (selfUserId <= 0L) return AttendanceCheckDecision.NOT_ATTENDED

        val (detailCode, detailBody) = httpGetQuick("$baseUrl/api/v1/meetings/$meetingId", token)
        if (detailCode == 404 || detailCode == 410) {
            return AttendanceCheckDecision.MEETING_INACTIVE
        }
        var isInAppVideo = false
        if (detailCode == 200 && !detailBody.isNullOrBlank()) {
            try {
                val obj = JSONObject(detailBody)
                val meetingStatus = obj.optString("status", "").trim().uppercase(Locale.ROOT)
                if (meetingStatus == "CANCELLED" || meetingStatus == "COMPLETED") {
                    return AttendanceCheckDecision.MEETING_INACTIVE
                }
                isInAppVideo = obj.optString("videoChannel", "").trim().uppercase(Locale.ROOT) == "IN_APP_VIDEO"
                val participants = obj.optJSONArray("participants")
                if (participants != null) {
                    for (i in 0 until participants.length()) {
                        val p = participants.optJSONObject(i) ?: continue
                        if (p.optLong("userId", 0L) != selfUserId) continue
                        val att = p.optString("attendanceStatus", "").trim().uppercase(Locale.ROOT)
                        val rsvp = p.optString("rsvpStatus", "").trim().uppercase(Locale.ROOT)
                        if (att == "ATTENDED" || att == "PRESENT" || att == "JOINED" || rsvp == "DECLINED") {
                            return AttendanceCheckDecision.ALREADY_ATTENDED_OR_DECLINED
                        }
                    }
                }
            } catch (_: Throwable) {
            }
        }

        if (isInAppVideo) {
            val (presCode, presBody) = httpGetQuick("$baseUrl/api/v1/meetings/$meetingId/video/presence", token)
            if (presCode == 200 && !presBody.isNullOrBlank()) {
                try {
                    val obj = JSONObject(presBody)
                    val list = obj.optJSONArray("participants")
                    if (list != null) {
                        for (i in 0 until list.length()) {
                            val p = list.optJSONObject(i) ?: continue
                            if (p.optLong("userId", 0L) != selfUserId) continue
                            val firstJoined = p.optString("firstJoinedAt", "").trim()
                            val connCount = p.optInt("connectionCount", 0)
                            val totalSec = p.optLong("totalConnectedSeconds", 0L)
                            if ((firstJoined.isNotEmpty() && firstJoined != "null") || connCount > 0 || totalSec > 0L) {
                                return AttendanceCheckDecision.ALREADY_ATTENDED_OR_DECLINED
                            }
                        }
                    }
                } catch (_: Throwable) {
                }
            }
        }

        return AttendanceCheckDecision.NOT_ATTENDED
    }

    private fun httpGetQuick(urlStr: String, token: String): Pair<Int, String?> {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 3500
                readTimeout = 3500
                setRequestProperty("Authorization", "Bearer $token")
                setRequestProperty("Accept", "application/json")
            }
            val code = conn.responseCode
            if (code !in 200..299) {
                Pair(code, null)
            } else {
                val body = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8))
                    .use { it.readText() }
                Pair(code, body)
            }
        } catch (_: Throwable) {
            Pair(-1, null)
        } finally {
            conn?.disconnect()
        }
    }

    fun cancelMeetingStartSoonAlarm(
        context: Context,
        meetingId: Long,
        sourceType: String = "MEETING",
    ) {
        if (meetingId <= 0L) return
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = buildMeetingAlarmIntent(
            context = context,
            meetingId = meetingId,
            title = "",
            projectCode = "",
            startAtMs = 0L,
            projectId = 0L,
            sourceType = sourceType,
            reminderKey = "",
            reminderStage = STAGE_START_SOON_2M,
        )
        alarmManager.cancel(pi)
        pi.cancel()
        val notifId = 35000 + abs((meetingId % 4500).toInt())
        try {
            NotificationManagerCompat.from(context).cancel(notifId)
        } catch (_: Throwable) {
        }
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
            for (stage in listOf(STAGE_PRE_30M, STAGE_START_SOON_2M)) {
                val suffix = if (stage == STAGE_START_SOON_2M) "_START2M" else ""
                val pi = buildMeetingAlarmIntent(
                    context = context,
                    meetingId = id,
                    title = item.optString("title", ""),
                    projectCode = item.optString("projectCode", ""),
                    startAtMs = startAtMs,
                    projectId = item.optLong("projectId", 0L),
                    sourceType = sourceType,
                    reminderKey = "${sourceType}_${id}_${startAtMs}$suffix",
                    reminderStage = stage,
                )
                alarmManager.cancel(pi)
                pi.cancel()
            }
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
        reminderStage: String = STAGE_PRE_30M,
    ): PendingIntent {
        val normalizedStage = reminderStage.trim().uppercase(Locale.ROOT).ifEmpty { STAGE_PRE_30M }
        val intent = Intent(context, MeetingReminderReceiver::class.java).apply {
            action = "vn.edu.aipms.ACTION_MEETING_REMINDER_${sourceType}_$normalizedStage"
            putExtra(EXTRA_ENTITY_TYPE, sourceType)
            putExtra(EXTRA_ENTITY_ID, meetingId)
            putExtra(EXTRA_PROJECT_ID, projectId)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_PROJECT_CODE, projectCode)
            putExtra(EXTRA_START_AT_MS, startAtMs)
            putExtra(EXTRA_REMINDER_KEY, reminderKey)
            putExtra(EXTRA_REMINDER_STAGE, normalizedStage)
        }
        val baseCode = if (normalizedStage == STAGE_START_SOON_2M) 85000 else 70000
        val reqCode = baseCode + abs("${sourceType}_${normalizedStage}_$meetingId".hashCode() % 14000)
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
