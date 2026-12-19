package vn.edu.aipms.ai_pms_mobile

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/**
 * Lightweight native background listener active while the user is signed in and the app is
 * minimized, ensuring real OS notifications, 30-minute meeting alarms, and outside-app
 * Messenger-style Chat Head bubbles continue arriving even without Firebase server credentials.
 */
class AipmsBackgroundSyncService : Service() {

    private var scheduler: ScheduledExecutorService? = null
    private var tickCount: Int = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        AipmsNotificationHelper.ensureChannels(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP ||
            !AipmsNotificationPrefs.hasActiveSession(this) ||
            !AipmsNotificationPrefs.isNotificationsEnabled(this) ||
            !AipmsNotificationPrefs.isBackgroundSyncEnabled(this)
        ) {
            stopSelf()
            return START_NOT_STICKY
        }

        val notif = AipmsNotificationHelper.buildBackgroundSyncNotification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    FOREGROUND_NOTIF_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(FOREGROUND_NOTIF_ID, notif)
            }
        } catch (_: Throwable) {
            stopSelf()
            return START_NOT_STICKY
        }

        if (scheduler == null) {
            val exec = Executors.newSingleThreadScheduledExecutor()
            scheduler = exec
            exec.scheduleWithFixedDelay(
                { pollOnceSafely() },
                5L,
                POLL_INTERVAL_SECONDS,
                TimeUnit.SECONDS,
            )
        }
        return START_STICKY
    }

    private fun pollOnceSafely() {
        try {
            if (!AipmsNotificationPrefs.hasActiveSession(this) ||
                !AipmsNotificationPrefs.isNotificationsEnabled(this) ||
                !AipmsNotificationPrefs.isBackgroundSyncEnabled(this)
            ) {
                stopSelf()
                return
            }

            val baseUrl = AipmsNotificationPrefs.getApiBaseUrl(this) ?: return
            val token = AipmsNotificationPrefs.getAccessToken(this) ?: return
            val selfUserId = AipmsNotificationPrefs.getUserId(this).toString()

            val notifStatus = pollNotifications(baseUrl, token)
            if (notifStatus == 401) {
                // Token expired; stop polling gracefully until the user refreshes in-app.
                stopSelf()
                return
            }

            val chatStatus = pollChatConversations(baseUrl, token, selfUserId)
            if (chatStatus == 401) {
                stopSelf()
                return
            }

            // Refresh upcoming 30-min meeting alarms every ~10 minutes in background.
            if (tickCount % 40 == 0 && AipmsNotificationPrefs.isMeetingRemindersEnabled(this)) {
                pollUpcomingMeetings(baseUrl, token)
            }
            tickCount++
        } catch (_: Throwable) {
            // Transient network error: retry next tick silently.
        }
    }

    private fun httpGetJson(urlStr: String, token: String): Pair<Int, String?> {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 10_000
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

    private fun pollNotifications(baseUrl: String, token: String): Int {
        val (code, body) = httpGetJson("$baseUrl/api/v1/notifications?isRead=false&pageSize=10", token)
        if (code != 200 || body.isNullOrBlank()) return code

        val root = JSONObject(body)
        val items = root.optJSONArray("items") ?: return code
        val previousMax = AipmsNotificationPrefs.getLastNotifId(this)
        var highest = previousMax

        // First baseline prime: store highest ID so we never spam historical unread notifications.
        if (previousMax < 0L) {
            var initMax = 0L
            for (i in 0 until items.length()) {
                val obj = items.optJSONObject(i) ?: continue
                val id = obj.optLong("notificationId", obj.optLong("id", 0L))
                if (id > initMax) initMax = id
            }
            AipmsNotificationPrefs.setLastNotifId(this, initMax)
            return code
        }

        for (i in items.length() - 1 downTo 0) {
            val obj = items.optJSONObject(i) ?: continue
            val id = obj.optLong("notificationId", obj.optLong("id", 0L))
            if (id <= previousMax) continue
            if (id > highest) highest = id
            if (!AipmsNotificationPrefs.markNotifSeen(this, id)) continue

            val title = obj.optString("title", "Thông báo AI-PMS")
            val content = obj.optString("content", "")
            val entityType = obj.optString("relatedEntityType", "INBOX")
            val entityId = obj.optLong("relatedEntityId", 0L)
            val channel = if (entityType.uppercase(Locale.ROOT).contains("MEETING")) {
                AipmsNotificationHelper.CHANNEL_MEETINGS
            } else {
                AipmsNotificationHelper.CHANNEL_GENERAL
            }
            AipmsNotificationHelper.showGeneralNotification(
                context = this,
                notificationId = 20000 + abs((id % 25000L).toInt()),
                title = title,
                body = content,
                entityType = entityType,
                entityId = entityId,
                channelId = channel,
            )
        }

        if (highest > previousMax) {
            AipmsNotificationPrefs.setLastNotifId(this, highest)
        }
        return code
    }

    private fun pollChatConversations(baseUrl: String, token: String, selfUserId: String): Int {
        val (code, body) = httpGetJson("$baseUrl/api/v1/chat/conversations?pageSize=15", token)
        if (code != 200 || body.isNullOrBlank()) return code

        val root = JSONObject(body)
        val items = root.optJSONArray("items") ?: return code
        val seenMap = AipmsNotificationPrefs.getLastChatMessageMap(this)
        val firstRun = !AipmsNotificationPrefs.isChatSyncInitialized(this)
        var dirty = false

        for (i in 0 until items.length()) {
            val conv = items.optJSONObject(i) ?: continue
            val convId = conv.optString("id", "").trim()
            if (convId.isEmpty()) continue
            val lastMsg = conv.optJSONObject("lastMessage") ?: continue
            val msgId = lastMsg.optString("id", "").trim()
            if (msgId.isEmpty()) continue

            val prevMsgId = seenMap.optString(convId, "")
            if (firstRun) {
                seenMap.put(convId, msgId)
                dirty = true
                continue
            }
            if (msgId == prevMsgId) continue

            seenMap.put(convId, msgId)
            dirty = true

            val senderId = lastMsg.optString("senderId", "").trim()
            val unread = conv.optInt("unreadCount", 0)
            if (senderId == selfUserId || unread <= 0) continue

            val convTitle = conv.optString("title", "").ifBlank {
                lastMsg.optString("senderName", "Trò chuyện AI-PMS")
            }
            val senderName = lastMsg.optString("senderName", convTitle)
            val msgBody = lastMsg.optString("body", "").ifBlank { "Đã gửi tệp đính kèm" }

            AipmsNotificationHelper.showChatMessageNotification(
                context = this,
                conversationId = convId,
                conversationTitle = convTitle,
                senderName = senderName,
                messageBody = msgBody,
                openOutsideBubble = true,
            )
        }

        if (firstRun) {
            AipmsNotificationPrefs.markChatSyncInitialized(this)
        }
        if (dirty) {
            AipmsNotificationPrefs.saveLastChatMessageMap(this, seenMap)
        }
        return code
    }

    private fun pollUpcomingMeetings(baseUrl: String, token: String) {
        val nowMs = System.currentTimeMillis()
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        val fromIso = URLEncoder.encode(fmt.format(Date(nowMs)), "UTF-8")
        val toIso = URLEncoder.encode(fmt.format(Date(nowMs + 14L * 24L * 3600L * 1000L)), "UTF-8")
        // Omit sourceType query param so both MEETING and STAGE_REVIEW_SESSION reminders are synced.
        val url = "$baseUrl/api/v1/calendar?from=$fromIso&to=$toIso&pageSize=40"
        val (code, body) = httpGetJson(url, token)
        if (code != 200 || body.isNullOrBlank()) return

        val root = JSONObject(body)
        val items = root.optJSONArray("items") ?: return
        val scheduled = JSONArray()
        for (i in 0 until items.length()) {
            val item = items.optJSONObject(i) ?: continue
            val sourceType = item.optString("sourceType", "MEETING").uppercase(Locale.ROOT)
            if (sourceType != "MEETING" && sourceType != "STAGE_REVIEW_SESSION") continue
            val status = item.optString("status", "").uppercase(Locale.ROOT)
            if (status == "CANCELLED" || status == "COMPLETED") continue
            val id = item.optLong("sourceId", 0L)
            val rawStart = item.optString("startAt", "").ifBlank { item.optString("dueAt", "") }
            val startMs = parseIsoUtcMs(rawStart) ?: continue
            if (id <= 0L || startMs <= nowMs) continue

            scheduled.put(
                JSONObject()
                    .put("id", id)
                    .put("projectId", item.optLong("projectId", 0L))
                    .put("title", item.optString("title", "Cuộc họp đồ án"))
                    .put("projectCode", item.optString("projectCode", ""))
                    .put("startAtMs", startMs)
                    .put("sourceType", sourceType),
            )
        }
        // Always sync (even when empty) so cancelled/completed meetings clear stale alarms.
        AipmsNotificationHelper.syncMeetingReminders(this, scheduled)
    }

    private fun parseIsoUtcMs(raw: String): Long? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null
        // Normalize .NET 7-digit ticks (e.g. .1234567Z -> .123Z) and 1-2 digit fractions
        // so SimpleDateFormat (.SSS) never adds +20.5 minutes drift.
        val normalized = trimmed
            .replace(FRACTION_OVER_3_REGEX, ".$1")
            .replace(FRACTION_1_OR_2_REGEX) { match ->
                ".${match.groupValues[1].padEnd(3, '0')}"
            }
        val patterns = listOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
        )
        for (pattern in patterns) {
            try {
                val sdf = SimpleDateFormat(pattern, Locale.US).apply {
                    isLenient = false
                    timeZone = TimeZone.getTimeZone("UTC")
                }
                val parsed = sdf.parse(normalized)
                if (parsed != null) return parsed.time
            } catch (_: Throwable) {
            }
        }
        return null
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15 (API 35) enforces a 6-hour limit on dataSync foreground services.
        // Stop cleanly here to avoid RemoteServiceException crash.
        scheduler?.shutdownNow()
        scheduler = null
        stopSelf()
    }

    override fun onDestroy() {
        scheduler?.shutdownNow()
        scheduler = null
        super.onDestroy()
    }

    companion object {
        private const val ACTION_START = "vn.edu.aipms.BG_SYNC_START"
        private const val ACTION_STOP = "vn.edu.aipms.BG_SYNC_STOP"
        private const val FOREGROUND_NOTIF_ID = 90001
        private const val POLL_INTERVAL_SECONDS = 15L
        private val FRACTION_OVER_3_REGEX = Regex("\\.(\\d{3})\\d+")
        private val FRACTION_1_OR_2_REGEX = Regex("\\.(\\d{1,2})(?=[Zz+-]|$)")

        fun start(context: Context) {
            if (!AipmsNotificationPrefs.hasActiveSession(context)) return
            if (!AipmsNotificationPrefs.isNotificationsEnabled(context) ||
                !AipmsNotificationPrefs.isBackgroundSyncEnabled(context)
            ) {
                return
            }
            val intent = Intent(context, AipmsBackgroundSyncService::class.java).apply {
                action = ACTION_START
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Throwable) {
                // On Android 12+, background start restrictions may apply; safe no-op.
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, AipmsBackgroundSyncService::class.java))
            } catch (_: Throwable) {
            }
        }
    }
}
