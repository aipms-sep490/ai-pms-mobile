package vn.edu.aipms.ai_pms_mobile

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Thread-safe local store for notification preferences, scheduled 30-minute meeting alarms,
 * background sync cursors, and active session credentials (cleared immediately on sign-out).
 */
internal object AipmsNotificationPrefs {
    private const val PREF_NAME = "aipms_native_notifications_v1"

    private const val KEY_NOTIFICATIONS_ENABLED = "notifications_enabled"
    private const val KEY_MEETING_REMINDERS_ENABLED = "meeting_reminders_enabled"
    private const val KEY_MEETING_START_SOON_ALERT_ENABLED = "meeting_start_soon_alert_enabled"
    private const val KEY_MEETING_ALARM_SOUND_ENABLED = "meeting_alarm_sound_enabled"
    private const val KEY_CHAT_BUBBLE_ENABLED = "chat_bubble_enabled"
    private const val KEY_BACKGROUND_SYNC_ENABLED = "background_sync_enabled"
    private const val KEY_MUTED_MEETING_IDS = "muted_meeting_ids"
    private const val KEY_ATTENDED_MEETING_IDS = "attended_meeting_ids"
    private const val KEY_ACTIVE_ALARM_JSON = "active_meeting_alarm_json"

    private const val KEY_API_BASE_URL = "session_api_base_url"
    private const val KEY_ACCESS_TOKEN = "session_access_token"
    private const val KEY_ACCESS_TOKEN_ENC = "session_access_token_enc_v1"
    private const val KEY_USER_ID = "session_user_id"
    private const val KEY_USER_NAME = "session_user_name"
    private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
    private const val KEYSTORE_ALIAS = "aipms_native_session_aes_gcm_v1"
    private const val ENC_PREFIX = "enc_v1:"
    private const val GCM_IV_LEN = 12
    private const val GCM_TAG_BITS = 128

    private const val KEY_SCHEDULED_MEETINGS = "scheduled_meetings_json"
    private const val KEY_FIRED_MEETING_KEYS = "fired_meeting_keys"
    private const val KEY_LAST_NOTIF_ID = "last_seen_notif_id"
    private const val KEY_SEEN_NOTIF_IDS = "seen_notif_ids"
    private const val KEY_LAST_CHAT_MAP = "last_chat_msg_by_conv"
    private const val KEY_CHAT_SYNC_INITIALIZED = "chat_sync_initialized"
    private const val KEY_CHAT_HISTORY_MAP = "chat_bubble_history_by_conv"

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)

    fun isNotificationsEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_NOTIFICATIONS_ENABLED, true)

    fun isMeetingRemindersEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_MEETING_REMINDERS_ENABLED, true)

    fun isMeetingStartSoonAlertEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_MEETING_START_SOON_ALERT_ENABLED, true)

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
        meetingStartSoonAlertEnabled: Boolean? = null,
        meetingAlarmSoundEnabled: Boolean? = null,
        chatBubbleEnabled: Boolean? = null,
        backgroundSyncEnabled: Boolean? = null,
    ) {
        val editor = prefs(context).edit()
        notificationsEnabled?.let { editor.putBoolean(KEY_NOTIFICATIONS_ENABLED, it) }
        meetingRemindersEnabled?.let { editor.putBoolean(KEY_MEETING_REMINDERS_ENABLED, it) }
        meetingStartSoonAlertEnabled?.let { editor.putBoolean(KEY_MEETING_START_SOON_ALERT_ENABLED, it) }
        meetingAlarmSoundEnabled?.let { editor.putBoolean(KEY_MEETING_ALARM_SOUND_ENABLED, it) }
        chatBubbleEnabled?.let { editor.putBoolean(KEY_CHAT_BUBBLE_ENABLED, it) }
        backgroundSyncEnabled?.let { editor.putBoolean(KEY_BACKGROUND_SYNC_ENABLED, it) }
        editor.apply()
    }

    private fun getOrCreateSecretKey(): SecretKey? {
        return try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            val existing = ks.getKey(KEYSTORE_ALIAS, null) as? SecretKey
            if (existing != null) return existing
            val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
            val spec = KeyGenParameterSpec.Builder(
                KEYSTORE_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
            keyGen.init(spec)
            keyGen.generateKey()
        } catch (_: Throwable) {
            null
        }
    }

    private fun encryptToken(plain: String): String? {
        val key = getOrCreateSecretKey() ?: return null
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key)
            val iv = cipher.iv
            val cipherBytes = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
            val combined = ByteArray(iv.size + cipherBytes.size)
            System.arraycopy(iv, 0, combined, 0, iv.size)
            System.arraycopy(cipherBytes, 0, combined, iv.size, cipherBytes.size)
            ENC_PREFIX + Base64.encodeToString(combined, Base64.NO_WRAP)
        } catch (_: Throwable) {
            null
        }
    }

    private fun decryptToken(stored: String): String? {
        if (!stored.startsWith(ENC_PREFIX)) return stored.takeIf { it.isNotBlank() }
        val key = getOrCreateSecretKey() ?: return null
        return try {
            val combined = Base64.decode(stored.removePrefix(ENC_PREFIX), Base64.NO_WRAP)
            if (combined.size <= GCM_IV_LEN) return null
            val iv = combined.copyOfRange(0, GCM_IV_LEN)
            val cipherBytes = combined.copyOfRange(GCM_IV_LEN, combined.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
            String(cipher.doFinal(cipherBytes), Charsets.UTF_8).takeIf { it.isNotBlank() }
        } catch (_: Throwable) {
            null
        }
    }

    fun isMeetingMuted(context: Context, meetingId: Long, sourceType: String? = null): Boolean {
        if (meetingId <= 0L) return false
        val set = prefs(context).getStringSet(KEY_MUTED_MEETING_IDS, emptySet()) ?: emptySet()
        val scopedKey = sourceType?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }?.let { "$it:$meetingId" }
        return (scopedKey != null && set.contains(scopedKey)) || set.contains(meetingId.toString())
    }

    fun setMeetingMuted(
        context: Context,
        meetingId: Long,
        muted: Boolean,
        sourceType: String? = null,
    ): Set<String> {
        val current = (prefs(context).getStringSet(KEY_MUTED_MEETING_IDS, emptySet()) ?: emptySet())
            .toMutableSet()
        val scopedKey = sourceType?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }?.let { "$it:$meetingId" }
        if (muted) {
            if (scopedKey != null) {
                current.add(scopedKey)
            } else {
                current.add(meetingId.toString())
            }
        } else {
            current.remove(meetingId.toString())
            if (scopedKey != null) {
                current.remove(scopedKey)
            }
            current.removeAll { it.endsWith(":$meetingId") }
        }
        prefs(context).edit().putStringSet(KEY_MUTED_MEETING_IDS, current).apply()
        return current
    }

    fun getMutedMeetingIds(context: Context): List<Long> {
        val set = prefs(context).getStringSet(KEY_MUTED_MEETING_IDS, emptySet()) ?: emptySet()
        return set.mapNotNull { entry ->
            val numeric = entry.substringAfter(':', entry)
            numeric.toLongOrNull()
        }.distinct()
    }

    fun isMeetingAttended(context: Context, meetingId: Long, sourceType: String? = null): Boolean {
        if (meetingId <= 0L) return false
        val set = prefs(context).getStringSet(KEY_ATTENDED_MEETING_IDS, emptySet()) ?: emptySet()
        val scopedKey = sourceType?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }?.let { "$it:$meetingId" }
        return (scopedKey != null && set.contains(scopedKey)) || set.contains(meetingId.toString())
    }

    fun setMeetingAttended(
        context: Context,
        meetingId: Long,
        attended: Boolean,
        sourceType: String? = null,
    ): Set<String> {
        val current = (prefs(context).getStringSet(KEY_ATTENDED_MEETING_IDS, emptySet()) ?: emptySet())
            .toMutableSet()
        val scopedKey = sourceType?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }?.let { "$it:$meetingId" }
        if (attended) {
            if (scopedKey != null) {
                current.add(scopedKey)
            } else {
                current.add(meetingId.toString())
            }
        } else {
            current.remove(meetingId.toString())
            if (scopedKey != null) {
                current.remove(scopedKey)
            }
            current.removeAll { it.endsWith(":$meetingId") }
        }
        val trimmed = if (current.size > 120) current.toList().takeLast(120).toSet() else current
        prefs(context).edit().putStringSet(KEY_ATTENDED_MEETING_IDS, trimmed).apply()
        return trimmed
    }

    fun getAttendedMeetingIds(context: Context): List<Long> {
        val set = prefs(context).getStringSet(KEY_ATTENDED_MEETING_IDS, emptySet()) ?: emptySet()
        return set.mapNotNull { entry ->
            val numeric = entry.substringAfter(':', entry)
            numeric.toLongOrNull()
        }.distinct()
    }

    fun saveActiveMeetingAlarm(
        context: Context,
        meetingId: Long,
        title: String,
        projectCode: String?,
        startAtMs: Long,
        projectId: Long?,
        sourceType: String,
        reminderStage: String = AipmsNotificationHelper.STAGE_PRE_30M,
    ) {
        val obj = JSONObject()
            .put("ringing", true)
            .put("meetingId", meetingId)
            .put("title", title)
            .put("projectCode", projectCode ?: "")
            .put("startAtMs", startAtMs)
            .put("projectId", projectId ?: 0L)
            .put("sourceType", sourceType)
            .put("reminderStage", reminderStage)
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
                "reminderStage" to obj.optString("reminderStage", AipmsNotificationHelper.STAGE_PRE_30M),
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
        val trimmedToken = accessToken.trim()
        val encrypted = encryptToken(trimmedToken)
        val editor = p.edit()
            .putString(KEY_API_BASE_URL, apiBaseUrl.trim().trimEnd('/'))
            .putLong(KEY_USER_ID, userId)
            .putString(KEY_USER_NAME, userName.trim())
        if (encrypted != null) {
            editor
                .putString(KEY_ACCESS_TOKEN_ENC, encrypted)
                .remove(KEY_ACCESS_TOKEN)
        } else {
            editor
                .putString(KEY_ACCESS_TOKEN, trimmedToken)
                .remove(KEY_ACCESS_TOKEN_ENC)
        }
        if (previousUserId != 0L && previousUserId != userId) {
            editor
                .remove(KEY_SCHEDULED_MEETINGS)
                .remove(KEY_FIRED_MEETING_KEYS)
                .remove(KEY_ATTENDED_MEETING_IDS)
                .remove(KEY_LAST_NOTIF_ID)
                .remove(KEY_SEEN_NOTIF_IDS)
                .remove(KEY_LAST_CHAT_MAP)
                .remove(KEY_CHAT_SYNC_INITIALIZED)
                .remove(KEY_CHAT_HISTORY_MAP)
        }
        editor.apply()
    }

    fun clearSession(context: Context) {
        prefs(context).edit()
            .remove(KEY_API_BASE_URL)
            .remove(KEY_ACCESS_TOKEN)
            .remove(KEY_ACCESS_TOKEN_ENC)
            .remove(KEY_USER_ID)
            .remove(KEY_USER_NAME)
            .remove(KEY_SCHEDULED_MEETINGS)
            .remove(KEY_FIRED_MEETING_KEYS)
            .remove(KEY_LAST_NOTIF_ID)
            .remove(KEY_SEEN_NOTIF_IDS)
            .remove(KEY_LAST_CHAT_MAP)
            .remove(KEY_CHAT_SYNC_INITIALIZED)
            .remove(KEY_CHAT_HISTORY_MAP)
            .remove(KEY_MUTED_MEETING_IDS)
            .remove(KEY_ATTENDED_MEETING_IDS)
            .remove(KEY_ACTIVE_ALARM_JSON)
            .apply()
    }

    fun getApiBaseUrl(context: Context): String? =
        prefs(context).getString(KEY_API_BASE_URL, null)?.takeIf { it.isNotBlank() }

    fun getAccessToken(context: Context): String? {
        val p = prefs(context)
        val enc = p.getString(KEY_ACCESS_TOKEN_ENC, null)
        if (!enc.isNullOrBlank()) {
            return decryptToken(enc)
        }
        val legacy = p.getString(KEY_ACCESS_TOKEN, null)?.takeIf { it.isNotBlank() } ?: return null
        // Migrate legacy plaintext token into Keystore-encrypted slot transparently.
        val migrated = encryptToken(legacy)
        if (migrated != null) {
            p.edit()
                .putString(KEY_ACCESS_TOKEN_ENC, migrated)
                .remove(KEY_ACCESS_TOKEN)
                .apply()
        }
        return legacy
    }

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

    fun isChatSyncInitialized(context: Context): Boolean =
        prefs(context).getBoolean(KEY_CHAT_SYNC_INITIALIZED, false)

    fun markChatSyncInitialized(context: Context) {
        prefs(context).edit().putBoolean(KEY_CHAT_SYNC_INITIALIZED, true).apply()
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
