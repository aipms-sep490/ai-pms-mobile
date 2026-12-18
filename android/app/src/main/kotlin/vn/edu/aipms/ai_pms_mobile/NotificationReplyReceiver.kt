package vn.edu.aipms.ai_pms_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.RemoteInput
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Handles inline Direct Reply right from Android Notification Shade (without opening AI-PMS).
 */
class NotificationReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val results = RemoteInput.getResultsFromIntent(intent) ?: return
        val rawReplyText = results.getCharSequence(AipmsNotificationHelper.KEY_DIRECT_REPLY)
            ?.toString()?.trim().orEmpty()
        val conversationId = intent.getStringExtra(AipmsNotificationHelper.EXTRA_CONVERSATION_ID)
            ?.trim().orEmpty()
        val title = intent.getStringExtra(AipmsNotificationHelper.EXTRA_TITLE) ?: "Trò chuyện"
        if (rawReplyText.isEmpty() || conversationId.isEmpty()) return
        val replyText = if (rawReplyText.length > 4000) rawReplyText.take(4000) else rawReplyText

        val pendingResult = goAsync()
        val appContext = context.applicationContext
        executor.execute {
            try {
                val sent = sendChatMessageDirect(appContext, conversationId, replyText)
                if (sent) {
                    AipmsNotificationPrefs.appendChatBubbleMessage(
                        context = appContext,
                        conversationId = conversationId,
                        senderName = AipmsNotificationPrefs.getUserName(appContext),
                        body = replyText,
                        isOwn = true,
                    )
                    AipmsNotificationHelper.showChatMessageNotification(
                        context = appContext,
                        conversationId = conversationId,
                        conversationTitle = title,
                        senderName = AipmsNotificationPrefs.getUserName(appContext),
                        messageBody = replyText,
                        openOutsideBubble = false,
                        isOwnConfirmation = true,
                    )
                    ChatHeadOverlayService.notifyLocalReplySent(appContext, conversationId, replyText)
                } else {
                    AipmsNotificationHelper.showGeneralNotification(
                        context = appContext,
                        notificationId = 59001,
                        title = "Chưa gửi được tin nhắn nhanh",
                        body = "Mở AI-PMS để gửi lại tin nhắn tới $title.",
                        entityType = "CHAT",
                        entityId = conversationId.toLongOrNull() ?: 0L,
                        channelId = AipmsNotificationHelper.CHANNEL_CHAT,
                    )
                }
            } finally {
                pendingResult.finish()
            }
        }
    }

    companion object {
        private val executor = Executors.newSingleThreadExecutor()

        fun sendChatMessageDirect(
            context: Context,
            conversationId: String,
            body: String,
        ): Boolean {
            val baseUrl = AipmsNotificationPrefs.getApiBaseUrl(context) ?: return false
            val token = AipmsNotificationPrefs.getAccessToken(context) ?: return false
            var conn: HttpURLConnection? = null
            return try {
                val url = URL("$baseUrl/api/v1/chat/conversations/$conversationId/messages")
                conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 10_000
                    readTimeout = 10_000
                    doOutput = true
                    setRequestProperty("Authorization", "Bearer $token")
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                    setRequestProperty("Accept", "application/json")
                }
                val payload = JSONObject()
                    .put("body", body)
                    .put("clientMessageId", UUID.randomUUID().toString())
                    .toString()
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(payload)
                    writer.flush()
                }
                val code = conn.responseCode
                code in 200..299
            } catch (_: Throwable) {
                false
            } finally {
                conn?.disconnect()
            }
        }
    }
}
