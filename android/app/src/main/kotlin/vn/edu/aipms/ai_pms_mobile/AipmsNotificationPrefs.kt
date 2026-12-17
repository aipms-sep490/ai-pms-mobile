package vn.edu.aipms.ai_pms_mobile

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Thread-safe local store for notification preferences, scheduled 30-minute meeting alarms,
 * background sync cursors, and active session credentials (cleared immediately on sign-out).
 */
internal object AipmsNotificationPrefs {
    private const val PREF_NAME = "aipms_native_notifications_v1"

    private const val KEY_NOTIFICATIONS_ENABLED = "notifications_enabled"
    private const val KEY_MEETING_REMINDERS_ENABLED = "meeting_reminders_enabled"
    private const val KEY_MEETING_ALARM_SOUND_ENABLED = "meeting_alarm_sound_enabled"
    private const val KEY_CHAT_BUBBLE_ENABLED = "chat_bubble_enabled"
    private const val KEY_BACKGROUND_SYNC_ENABLED = "background_sync_enabled"
    private const val KEY_MUTED_MEETING_IDS = "muted_meeting_ids"
    private const val KEY_ACTIVE_ALARM_JSON = "active_meeting_alarm_json"

    private const val KEY_API_BASE_URL = "session_api_base_url"
    private const val KEY_ACCESS_TOKEN = "session_access_token"
    private const val KEY_USER_ID = "session_user_id"
    private const val KEY_USER_NAME = "session_user_name"

    private const val KEY_SCHEDULED_MEETINGS = "scheduled_meetings_json"
    private const val KEY_FIRED_MEETING_KEYS = "fired_meeting_keys"
    private const val KEY_LAST_NOTIF_ID = "last_seen_notif_id"
    private const val KEY_SEEN_NOTIF_IDS = "seen_notif_ids"
    private const val KEY_LAST_CHAT_MAP = "last_chat_msg_by_conv"
    private const val KEY_CHAT_HISTORY_MAP = "chat_bubble_history_by_conv"

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)

    fun isNotificationsEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_NOTIFICATIONS_ENABLED, true)

    fun isMeetingRemindersEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_MEETING_REMINDERS_ENABLED, true)

    fun isMeetingAlarmSoundEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_MEETING_ALARM_SOUND_ENABLED, true)

    fun isChatBubbleEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_CHAT_BUBBLE_ENABLED, true)

    fun isBackgroundSyncEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_BACKGROUND_SYNC_ENABLED, true)

    fun updatePreferences(
        context: Context,
        notificationsEnabled: Boolean? = null,
        meetingRemindersEnabled: Boolean? = null,
        meetingAlarmSoundEnabled: Boolean? = null,
        chatBubbleEnabled: Boolean? = null,
        backgroundSyncEnabled: Boolean? = null,
    ) {
        val editor = prefs(context).edit()
        notificationsEnabled?.let { editor.putBoolean(KEY_NOTIFICATIONS_ENABLED, it) }
        meetingRemindersEnabled?.let { editor.putBoolean(KEY_MEETING_REMINDERS_ENABLED, it) }
        meetingAlarmSoundEnabled?.let { editor.putBoolean(KEY_MEETING_ALARM_SOUND_ENABLED, it) }
        chatBubbleEnabled?.let { editor.putBoolean(KEY_CHAT_BUBBLE_ENABLED, it) }
        backgroundSyncEnabled?.let { editor.putBoolean(KEY_BACKGROUND_SYNC_ENABLED, it) }
        editor.apply()
    }

    fun isMeetingMuted(context: Context, meetingId: Long): Boolean {
        if (meetingId <= 0L) return false
        val set = prefs(context).getStringSet(KEY_MUTED_MEETING_IDS, emptySet()) ?: emptySet()
        return set.contains(meetingId.toString())
    }

    fun setMeetingMuted(context: Context, meetingId: Long, muted: Boolean): Set<String> {
        val current = (prefs(context).getStringSet(KEY_MUTED_MEETING_IDS, emptySet()) ?: emptySet())
            .toMutableSet()
        if (muted) {
            current.add(meetingId.toString())
        } else {
            current.remove(meetingId.toString())
        }
        prefs(context).edit().putStringSet(KEY_MUTED_MEETING_IDS, current).apply()
        return current
    }

    fun getMutedMeetingIds(context: Context): List<Long> {
        val set = prefs(context).getStringSet(KEY_MUTED_MEETING_IDS, emptySet()) ?: emptySet()
        return set.mapNotNull { it.toLongOrNull() }
    }

    fun saveActiveMeetingAlarm(
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String?,
        startAtMs: Long,
        projectId: Long?,
        sourceType: String,
    ) {
        val obj = JSONObject()
            .put("ringing", true)
            .put("meetingId", meetingId)
            .put("title", title)
            .put("projectCode", projectCode ?: "")
            .put("startAtMs", startAtMs)
            .put("projectId", projectId ?: 0L)
            .put("sourceType", sourceType)
        prefs(context).edit().putString(KEY_ACTIVE_ALARM_JSON, obj.toString()).apply()
    }

    fun getActiveMeetingAlarm(context: Context): Map<String, Any>? {
        val raw = prefs(context).getString(KEY_ACTIVE_ALARM_JSON, null) ?: return null
        return try {
            val obj = JSONObject(raw)
            if (!obj.optBoolean("ringing", false)) return null
            mapOf(
                "ringing" to true,
                "meetingId" to obj.optLong("meetingId", 0L),
                "title" to obj.optString("title", "Cuộc họp đồ án"),
                "projectCode" to obj.optString("projectCode", ""),
                "startAtMs" to obj.optLong("startAtMs", 0L),
                "projectId" to obj.optLong("projectId", 0L),
                "sourceType" to obj.optString("sourceType", "MEETING"),
            )
        } catch (_: Throwable) {
            null
        }
    }

    fun clearActiveMeetingAlarm(context: Context) {
        prefs(context).edit().remove(KEY_ACTIVE_ALARM_JSON).apply()
    }

    fun saveSession(
        context: Context,
        apiBaseUrl: String,
        accessToken: String,
        userId: Long,
        userName: String,
    ) {
        val p = prefs(context)
        val previousUserId = p.getLong(KEY_USER_ID, 0L)
        val editor = p.edit()
            .putString(KEY_API_BASE_URL, apiBaseUrl.trim().trimEnd('/'))
            .putString(KEY_ACCESS_TOKEN, accessToken.trim())
            .putLong(KEY_USER_ID, userId)
            .putString(KEY_USER_NAME, userName.trim())
        if (previousUserId != 0L && previousUserId != userId) {
            editor
                .remove(KEY_SCHEDULED_MEETINGS)
                .remove(KEY_FIRED_MEETING_KEYS)
                .remove(KEY_LAST_NOTIF_ID)
                .remove(KEY_SEEN_NOTIF_IDS)
                .remove(KEY_LAST_CHAT_MAP)
                .remove(KEY_CHAT_HISTORY_MAP)
        }
        editor.apply()
    }

    fun clearSession(context: Context) {
        prefs(context).edit()
            .remove(KEY_API_BASE_URL)
            .remove(KEY_ACCESS_TOKEN)
            .remove(KEY_USER_ID)
            .remove(KEY_USER_NAME)
            .remove(KEY_SCHEDULED_MEETINGS)
            .remove(KEY_FIRED_MEETING_KEYS)
            .remove(KEY_LAST_NOTIF_ID)
            .remove(KEY_SEEN_NOTIF_IDS)
            .remove(KEY_LAST_CHAT_MAP)
            .remove(KEY_CHAT_HISTORY_MAP)
            .remove(KEY_MUTED_MEETING_IDS)
            .remove(KEY_ACTIVE_ALARM_JSON)
            .apply()
    }

    fun getApiBaseUrl(context: Context): String? =
        prefs(context).getString(KEY_API_BASE_URL, null)?.takeIf { it.isNotBlank() }

    fun getAccessToken(context: Context): String? =
        prefs(context).getString(KEY_ACCESS_TOKEN, null)?.takeIf { it.isNotBlank() }

    fun getUserId(context: Context): Long =
        prefs(context).getLong(KEY_USER_ID, 0L)

    fun getUserName(context: Context): String =
        prefs(context).getString(KEY_USER_NAME, null)?.takeIf { it.isNotBlank() } ?: "Bạn"

    fun hasActiveSession(context: Context): Boolean =
        getUserId(context) > 0L && getAccessToken(context) != null && getApiBaseUrl(context) != null

    fun saveScheduledMeetings(context: Context, array: JSONArray) {
        prefs(context).edit().putString(KEY_SCHEDULED_MEETINGS, array.toString()).apply()
    }

    fun getScheduledMeetings(context: Context): JSONArray {
        val raw = prefs(context).getString(KEY_SCHEDULED_MEETINGS, null) ?: return JSONArray()
        return try {
            JSONArray(raw)
        } catch (_: Throwable) {
            JSONArray()
        }
    }

    fun isMeetingFired(context: Context, key: String): Boolean {
        val set = prefs(context).getStringSet(KEY_FIRED_MEETING_KEYS, emptySet()) ?: emptySet()
        return set.contains(key)
    }

    fun markMeetingFired(context: Context, key: String) {
        val current = (prefs(context).getStringSet(KEY_FIRED_MEETING_KEYS, emptySet()) ?: emptySet())
            .toMutableList()
        if (!current.contains(key)) {
            current.add(key)
        }
        val trimmed = if (current.size > 120) current.takeLast(120) else current
        prefs(context).edit().putStringSet(KEY_FIRED_MEETING_KEYS, trimmed.toSet()).apply()
    }

    fun getLastNotifId(context: Context): Long =
        prefs(context).getLong(KEY_LAST_NOTIF_ID, -1L)

    fun setLastNotifId(context: Context, id: Long) {
        prefs(context).edit().putLong(KEY_LAST_NOTIF_ID, id).apply()
    }

    fun markNotifSeen(context: Context, id: Long): Boolean {
        val key = id.toString()
        val current = (prefs(context).getStringSet(KEY_SEEN_NOTIF_IDS, emptySet()) ?: emptySet())
            .toMutableList()
        if (current.contains(key)) return false
        current.add(key)
        val trimmed = if (current.size > 200) current.takeLast(200) else current
        prefs(context).edit().putStringSet(KEY_SEEN_NOTIF_IDS, trimmed.toSet()).apply()
        return true
    }

    fun getLastChatMessageMap(context: Context): JSONObject {
        val raw = prefs(context).getString(KEY_LAST_CHAT_MAP, null) ?: return JSONObject()
        return try {
            JSONObject(raw)
        } catch (_: Throwable) {
            JSONObject()
        }
    }

    fun saveLastChatMessageMap(context: Context, map: JSONObject) {
        prefs(context).edit().putString(KEY_LAST_CHAT_MAP, map.toString()).apply()
    }

    fun appendChatBubbleMessage(
        context: Context,
        conversationId: String,
        senderName: String,
        body: String,
        isOwn: Boolean,
        timestampMs: Long = System.currentTimeMillis(),
    ): JSONArray {
        val rootRaw = prefs(context).getString(KEY_CHAT_HISTORY_MAP, null)
        val root = try {
            if (rootRaw != null) JSONObject(rootRaw) else JSONObject()
        } catch (_: Throwable) {
            JSONObject()
        }
        val list = root.optJSONArray(conversationId) ?: JSONArray()
        val entry = JSONObject()
            .put("senderName", senderName)
            .put("body", body)
            .put("isOwn", isOwn)
            .put("timestampMs", timestampMs)
        list.put(entry)
        val trimmed = JSONArray()
        val start = maxOf(0, list.length() - 12)
        for (i in start until list.length()) {
            trimmed.put(list.get(i))
        }
        root.put(conversationId, trimmed)
        prefs(context).edit().putString(KEY_CHAT_HISTORY_MAP, root.toString()).apply()
        return trimmed
    }

    fun getChatBubbleHistory(context: Context, conversationId: String): JSONArray {
        val rootRaw = prefs(context).getString(KEY_CHAT_HISTORY_MAP, null) ?: return JSONArray()
        return try {
            JSONObject(rootRaw).optJSONArray(conversationId) ?: JSONArray()
        } catch (_: Throwable) {
            JSONArray()
        }
    }
}
