package vn.edu.aipms.ai_pms_mobile

import android.Manifest
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

class MainActivity : FlutterActivity() {

    private var notifChannel: MethodChannel? = null
    private var initialTapPayload: Map<String, Any>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeInstance = this
        AipmsNotificationHelper.ensureChannels(this)
        if (intent?.getBooleanExtra(AipmsNotificationHelper.EXTRA_STOP_ALARM, false) == true) {
            MeetingAlarmRingService.stopAlarm(this)
            intent.removeExtra(AipmsNotificationHelper.EXTRA_STOP_ALARM)
        }
        extractNotificationPayload(intent)?.let { initialTapPayload = it }
    }

    override fun onDestroy() {
        if (activeInstance === this) activeInstance = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(AipmsNotificationHelper.EXTRA_STOP_ALARM, false)) {
            MeetingAlarmRingService.stopAlarm(this)
            intent.removeExtra(AipmsNotificationHelper.EXTRA_STOP_ALARM)
        }
        val payload = extractNotificationPayload(intent) ?: return
        val channel = notifChannel
        if (channel != null) {
            channel.invokeMethod("onNotificationTap", payload)
        } else {
            initialTapPayload = payload
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ai_pms/pdf")
            .setMethodCallHandler { call, result ->
                if (call.method != "view") {
                    result.notImplemented()
                } else {
                    val bytes = call.argument<ByteArray>("data")
                    if (bytes == null) result.error("pdf", "Missing PDF", null)
                    else showPdf(this, bytes, call.argument<Int>("page") ?: 1, result)
                }
            }
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        )
        notifChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "initialize" -> {
                    AipmsNotificationHelper.ensureChannels(this)
                    result.success(buildStatusMap())
                }

                "getStatus" -> {
                    result.success(buildStatusMap())
                }

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(AipmsNotificationHelper.isNotificationsPermissionGranted(this))
                    } else if (ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS,
                        ) == PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(true)
                    } else {
                        pendingPermissionResult?.success(false)
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_POST_NOTIFICATIONS,
                        )
                    }
                }

                "openOverlayPermissionSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName"),
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    } else {
                        result.success(true)
                    }
                }

                "openNotificationSettings" -> {
                    try {
                        val settingsIntent = Intent().apply {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                action = Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            } else {
                                action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                data = Uri.parse("package:$packageName")
                            }
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(settingsIntent)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }

                "updatePreferences" -> {
                    val notificationsEnabled = call.argument<Boolean>("notificationsEnabled")
                    val meetingRemindersEnabled = call.argument<Boolean>("meetingRemindersEnabled")
                    val meetingStartSoonAlertEnabled = call.argument<Boolean>("meetingStartSoonAlertEnabled")
                    val meetingAlarmSoundEnabled = call.argument<Boolean>("meetingAlarmSoundEnabled")
                    val chatBubbleEnabled = call.argument<Boolean>("chatBubbleEnabled")
                    val backgroundSyncEnabled = call.argument<Boolean>("backgroundSyncEnabled")
                    AipmsNotificationPrefs.updatePreferences(
                        context = this,
                        notificationsEnabled = notificationsEnabled,
                        meetingRemindersEnabled = meetingRemindersEnabled,
                        meetingStartSoonAlertEnabled = meetingStartSoonAlertEnabled,
                        meetingAlarmSoundEnabled = meetingAlarmSoundEnabled,
                        chatBubbleEnabled = chatBubbleEnabled,
                        backgroundSyncEnabled = backgroundSyncEnabled,
                    )
                    if (meetingRemindersEnabled == false || notificationsEnabled == false) {
                        MeetingAlarmRingService.stopAlarm(this)
                        AipmsNotificationHelper.cancelAllMeetingReminders(this, clearStorage = false)
                    } else if (meetingRemindersEnabled == true || meetingStartSoonAlertEnabled != null) {
                        AipmsNotificationHelper.rescheduleStoredMeetings(this)
                    }
                    if (meetingAlarmSoundEnabled == false) {
                        MeetingAlarmRingService.stopAlarm(this)
                    }
                    if (chatBubbleEnabled == false) {
                        ChatHeadOverlayService.dismiss(this)
                    }
                    if (backgroundSyncEnabled == false || notificationsEnabled == false) {
                        AipmsBackgroundSyncService.stop(this)
                    }
                    result.success(buildStatusMap())
                }

                "syncSessionCredentials" -> {
                    val apiBaseUrl = call.argument<String>("apiBaseUrl").orEmpty()
                    val accessToken = call.argument<String>("accessToken").orEmpty()
                    val userId = (call.argument<Number>("userId")?.toLong()) ?: 0L
                    val userName = call.argument<String>("userName").orEmpty()
                    if (apiBaseUrl.isNotBlank() && accessToken.isNotBlank() && userId > 0L) {
                        AipmsNotificationPrefs.saveSession(
                            context = this,
                            apiBaseUrl = apiBaseUrl,
                            accessToken = accessToken,
                            userId = userId,
                            userName = userName,
                        )
                    }
                    result.success(true)
                }

                "clearSessionCredentials" -> {
                    MeetingAlarmRingService.stopAlarm(this)
                    AipmsBackgroundSyncService.stop(this)
                    ChatHeadOverlayService.dismiss(this)
                    AipmsNotificationHelper.cancelAllMeetingReminders(this, clearStorage = true)
                    AipmsNotificationPrefs.clearSession(this)
                    result.success(true)
                }

                "showNotification" -> {
                    val id = (call.argument<Number>("id")?.toInt())
                        ?: (System.currentTimeMillis() % 100000L).toInt()
                    val title = call.argument<String>("title").orEmpty()
                    val body = call.argument<String>("body").orEmpty()
                    val entityType = call.argument<String>("entityType")
                    val entityId = call.argument<Number>("entityId")?.toLong() ?: 0L
                    val projectId = call.argument<Number>("projectId")?.toLong()
                    val channelId = call.argument<String>("channelId")
                        ?: AipmsNotificationHelper.CHANNEL_GENERAL
                    if (id > 0) {
                        AipmsNotificationPrefs.markNotifSeen(this, id.toLong())
                        val prevMax = AipmsNotificationPrefs.getLastNotifId(this)
                        if (prevMax >= 0L && id.toLong() > prevMax) {
                            AipmsNotificationPrefs.setLastNotifId(this, id.toLong())
                        }
                    }
                    AipmsNotificationHelper.showGeneralNotification(
                        context = this,
                        notificationId = id,
                        title = title,
                        body = body,
                        entityType = entityType,
                        entityId = entityId,
                        projectId = projectId,
                        channelId = channelId,
                    )
                    result.success(true)
                }

                "showMeetingReminder" -> {
                    val meetingId = call.argument<Number>("meetingId")?.toLong() ?: 0L
                    val title = call.argument<String>("title").orEmpty()
                    val projectCode = call.argument<String>("projectCode")
                    val startAtMs = call.argument<Number>("startAtMs")?.toLong()
                        ?: (System.currentTimeMillis() + 30L * 60L * 1000L)
                    val projectId = call.argument<Number>("projectId")?.toLong()
                    val sourceType = call.argument<String>("sourceType") ?: "MEETING"
                    val reminderStage = call.argument<String>("reminderStage")
                        ?: AipmsNotificationHelper.STAGE_PRE_30M
                    val ringAlarm = call.argument<Boolean>("ringAlarm")
                        ?: AipmsNotificationPrefs.isMeetingAlarmSoundEnabled(this)
                    if (ringAlarm) {
                        MeetingAlarmRingService.startAlarm(
                            context = this,
                            meetingId = if (meetingId > 0L) meetingId else 1L,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = projectId,
                            sourceType = sourceType,
                            reminderStage = reminderStage,
                        )
                    } else {
                        AipmsNotificationHelper.showMeetingReminderNotification(
                            context = this,
                            meetingId = if (meetingId > 0L) meetingId else 1L,
                            title = title,
                            projectCode = projectCode,
                            startAtMs = startAtMs,
                            projectId = projectId,
                            sourceType = sourceType,
                            reminderStage = reminderStage,
                        )
                    }
                    result.success(true)
                }

                "stopMeetingAlarm" -> {
                    MeetingAlarmRingService.stopAlarm(this)
                    result.success(true)
                }

                "getActiveMeetingAlarm" -> {
                    result.success(AipmsNotificationPrefs.getActiveMeetingAlarm(this))
                }

                "setMeetingMuted" -> {
                    val meetingId = call.argument<Number>("meetingId")?.toLong() ?: 0L
                    val muted = call.argument<Boolean>("muted") ?: false
                    val sourceType = call.argument<String>("sourceType")
                    if (meetingId > 0L) {
                        AipmsNotificationPrefs.setMeetingMuted(this, meetingId, muted, sourceType)
                        if (muted) {
                            val active = AipmsNotificationPrefs.getActiveMeetingAlarm(this)
                            if ((active?.get("meetingId") as? Number)?.toLong() == meetingId) {
                                MeetingAlarmRingService.stopAlarm(this)
                            }
                        }
                        AipmsNotificationHelper.rescheduleStoredMeetings(this)
                    }
                    result.success(AipmsNotificationPrefs.getMutedMeetingIds(this))
                }

                "getMutedMeetingIds" -> {
                    result.success(AipmsNotificationPrefs.getMutedMeetingIds(this))
                }

                "markMeetingAttended" -> {
                    val meetingId = call.argument<Number>("meetingId")?.toLong() ?: 0L
                    val attended = call.argument<Boolean>("attended") ?: true
                    val sourceType = call.argument<String>("sourceType") ?: "MEETING"
                    if (meetingId > 0L) {
                        AipmsNotificationPrefs.setMeetingAttended(this, meetingId, attended, sourceType)
                        if (attended) {
                            AipmsNotificationHelper.cancelMeetingStartSoonAlarm(this, meetingId, sourceType)
                            val active = AipmsNotificationPrefs.getActiveMeetingAlarm(this)
                            if ((active?.get("meetingId") as? Number)?.toLong() == meetingId) {
                                MeetingAlarmRingService.stopAlarm(this)
                            }
                        } else {
                            AipmsNotificationHelper.rescheduleStoredMeetings(this)
                        }
                    }
                    result.success(AipmsNotificationPrefs.getAttendedMeetingIds(this))
                }

                "getAttendedMeetingIds" -> {
                    result.success(AipmsNotificationPrefs.getAttendedMeetingIds(this))
                }

                "showChatNotification" -> {
                    val conversationId = call.argument<String>("conversationId").orEmpty()
                    val conversationTitle = call.argument<String>("conversationTitle").orEmpty()
                    val senderName = call.argument<String>("senderName").orEmpty()
                    val body = call.argument<String>("body").orEmpty()
                    val openOutsideBubble = call.argument<Boolean>("openOutsideBubble") ?: true
                    AipmsNotificationHelper.showChatMessageNotification(
                        context = this,
                        conversationId = conversationId.ifEmpty { "0" },
                        conversationTitle = conversationTitle,
                        senderName = senderName,
                        messageBody = body,
                        openOutsideBubble = openOutsideBubble,
                    )
                    result.success(true)
                }

                "showChatBubble" -> {
                    val conversationId = call.argument<String>("conversationId").orEmpty().trim()
                    val conversationTitle = call.argument<String>("conversationTitle").orEmpty()
                    val senderName = call.argument<String>("senderName").orEmpty()
                    val body = call.argument<String>("body").orEmpty()
                    val autoExpand = call.argument<Boolean>("autoExpand") ?: false
                    if (!AipmsNotificationHelper.canDrawOverlays(this)) {
                        result.success(false)
                    } else {
                        if (conversationId.isNotEmpty() && body.isNotBlank()) {
                            AipmsNotificationPrefs.appendChatBubbleMessage(
                                context = this,
                                conversationId = conversationId,
                                senderName = senderName.ifEmpty { conversationTitle },
                                body = body,
                                isOwn = false,
                            )
                        }
                        ChatHeadOverlayService.showIncomingMessage(
                            context = this,
                            conversationId = conversationId,
                            conversationTitle = conversationTitle,
                            senderName = senderName,
                            messageBody = body,
                            incrementUnread = false,
                            autoExpand = autoExpand,
                        )
                        result.success(true)
                    }
                }

                "dismissChatBubble" -> {
                    ChatHeadOverlayService.dismiss(this)
                    result.success(true)
                }

                "syncMeetingReminders" -> {
                    val rawList = call.argument<List<Map<String, Any?>>>("meetings") ?: emptyList()
                    val array = JSONArray()
                    for (entry in rawList) {
                        val obj = JSONObject()
                        obj.put("id", (entry["id"] as? Number)?.toLong() ?: 0L)
                        obj.put("projectId", (entry["projectId"] as? Number)?.toLong() ?: 0L)
                        obj.put("title", (entry["title"] as? String).orEmpty())
                        obj.put("projectCode", (entry["projectCode"] as? String).orEmpty())
                        obj.put("startAtMs", (entry["startAtMs"] as? Number)?.toLong() ?: 0L)
                        obj.put("sourceType", (entry["sourceType"] as? String) ?: "MEETING")
                        array.put(obj)
                    }
                    val count = AipmsNotificationHelper.syncMeetingReminders(this, array)
                    result.success(count)
                }

                "setBackgroundSyncActive" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    if (active) {
                        AipmsBackgroundSyncService.start(this)
                    } else {
                        AipmsBackgroundSyncService.stop(this)
                    }
                    result.success(true)
                }

                "consumeInitialLaunchPayload" -> {
                    val payload = initialTapPayload
                    initialTapPayload = null
                    result.success(payload)
                }

                "getSupportedAbis" -> {
                    result.success(Build.SUPPORTED_ABIS.toList())
                }

                "canScheduleExactAlarms" -> {
                    result.success(canScheduleExactAlarmsCompat())
                }

                "openExactAlarmSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        try {
                            val settingsIntent = Intent(
                                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                Uri.parse("package:$packageName"),
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    } else {
                        result.success(true)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }

    private fun canScheduleExactAlarmsCompat(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return am.canScheduleExactAlarms()
    }

    private fun buildStatusMap(): Map<String, Any> {
        val scheduledCount = AipmsNotificationPrefs.getScheduledMeetings(this).length()
        return mapOf(
            "notificationsGranted" to AipmsNotificationHelper.isNotificationsPermissionGranted(this),
            "overlayGranted" to AipmsNotificationHelper.canDrawOverlays(this),
            "canScheduleExactAlarms" to canScheduleExactAlarmsCompat(),
            "notificationsEnabled" to AipmsNotificationPrefs.isNotificationsEnabled(this),
            "meetingRemindersEnabled" to AipmsNotificationPrefs.isMeetingRemindersEnabled(this),
            "meetingStartSoonAlertEnabled" to AipmsNotificationPrefs.isMeetingStartSoonAlertEnabled(this),
            "meetingAlarmSoundEnabled" to AipmsNotificationPrefs.isMeetingAlarmSoundEnabled(this),
            "chatBubbleEnabled" to AipmsNotificationPrefs.isChatBubbleEnabled(this),
            "backgroundSyncEnabled" to AipmsNotificationPrefs.isBackgroundSyncEnabled(this),
            "scheduledMeetingsCount" to scheduledCount,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun extractNotificationPayload(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        val entityType = intent.getStringExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE)
            ?.trim().orEmpty()
        if (entityType.isEmpty()) return null
        val map = mutableMapOf<String, Any>(
            "entityType" to entityType,
            "entityId" to intent.getLongExtra(AipmsNotificationHelper.EXTRA_ENTITY_ID, 0L),
        )
        val projectId = intent.getLongExtra(AipmsNotificationHelper.EXTRA_PROJECT_ID, 0L)
        if (projectId > 0L) map["projectId"] = projectId
        intent.getStringExtra(AipmsNotificationHelper.EXTRA_TITLE)?.takeIf { it.isNotBlank() }?.let {
            map["title"] = it
        }
        intent.getStringExtra(AipmsNotificationHelper.EXTRA_CONVERSATION_ID)?.takeIf { it.isNotBlank() }?.let {
            map["conversationId"] = it
        }
        // Consume extras so rotation/re-create doesn't re-trigger navigation.
        intent.removeExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE)
        return map
    }

    companion object {
        private const val CHANNEL_NAME = "vn.edu.aipms/native_notifications"
        private const val REQ_POST_NOTIFICATIONS = 4109
        @Volatile
        private var activeInstance: MainActivity? = null

        fun notifyMeetingAlarmChanged(state: Map<String, Any>) {
            val activity = activeInstance ?: return
            activity.runOnUiThread {
                try {
                    activity.notifChannel?.invokeMethod("onMeetingAlarmChanged", state)
                } catch (_: Throwable) {
                }
            }
        }
    }
}
