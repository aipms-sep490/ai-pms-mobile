package vn.edu.aipms.ai_pms_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Fires exact 30-minute pre-meeting and 2-minute unattended-start OS notifications/alarms
 * via AlarmManager even when AI-PMS is closed.
 */
class MeetingReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!AipmsNotificationPrefs.hasActiveSession(context)) return
        if (!AipmsNotificationPrefs.isNotificationsEnabled(context) ||
            !AipmsNotificationPrefs.isMeetingRemindersEnabled(context)
        ) {
            return
        }

        val meetingId = intent.getLongExtra(AipmsNotificationHelper.EXTRA_ENTITY_ID, 0L)
        val startAtMs = intent.getLongExtra(AipmsNotificationHelper.EXTRA_START_AT_MS, 0L)
        if (meetingId <= 0L || startAtMs <= 0L) return

        // Never ring an alarm for a meeting that already started more than 5 minutes ago
        // (e.g., delayed Doze wake-up or reboot broadcast delivery).
        val nowMs = System.currentTimeMillis()
        if (nowMs > startAtMs + 5L * 60_000L) return

        val title = intent.getStringExtra(AipmsNotificationHelper.EXTRA_TITLE) ?: "Cuộc họp đồ án"
        val projectCode = intent.getStringExtra(AipmsNotificationHelper.EXTRA_PROJECT_CODE)
        val projectId = intent.getLongExtra(AipmsNotificationHelper.EXTRA_PROJECT_ID, 0L)
        val sourceType = intent.getStringExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE) ?: "MEETING"
        val reminderStage = intent.getStringExtra(AipmsNotificationHelper.EXTRA_REMINDER_STAGE)
            ?.trim()?.uppercase()
            ?.takeIf { it.isNotEmpty() }
            ?: AipmsNotificationHelper.STAGE_PRE_30M
        val isStartSoon = reminderStage == AipmsNotificationHelper.STAGE_START_SOON_2M
        val suffix = if (isStartSoon) "_START2M" else ""
        val reminderKey = intent.getStringExtra(AipmsNotificationHelper.EXTRA_REMINDER_KEY)
            ?: "${sourceType}_${meetingId}_${startAtMs}$suffix"

        if (AipmsNotificationPrefs.isMeetingMuted(context, meetingId, sourceType)) return
        if (AipmsNotificationPrefs.isMeetingFired(context, reminderKey)) return

        if (isStartSoon) {
            if (!AipmsNotificationPrefs.isMeetingStartSoonAlertEnabled(context)) return
            if (AipmsNotificationPrefs.isMeetingAttended(context, meetingId, sourceType)) return

            val pendingResult = goAsync()
            AipmsNotificationHelper.dispatchStartSoonIfUnattendedAsync(
                context = context.applicationContext,
                meetingId = meetingId,
                title = title,
                projectCode = projectCode,
                startAtMs = startAtMs,
                projectId = if (projectId > 0L) projectId else null,
                sourceType = sourceType,
                reminderKey = reminderKey,
                onFinished = {
                    try {
                        pendingResult.finish()
                    } catch (_: Throwable) {
                    }
                },
            )
            return
        }

        AipmsNotificationPrefs.markMeetingFired(context, reminderKey)
        AipmsNotificationHelper.dispatchMeetingAlert(
            context = context,
            meetingId = meetingId,
            title = title,
            projectCode = projectCode,
            startAtMs = startAtMs,
            projectId = if (projectId > 0L) projectId else null,
            sourceType = sourceType,
            reminderStage = reminderStage,
        )
    }
}
