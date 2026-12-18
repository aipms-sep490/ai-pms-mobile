package vn.edu.aipms.ai_pms_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Fires exact 30-minute pre-meeting OS notifications via AlarmManager even when AI-PMS is closed.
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

        val title = intent.getStringExtra(AipmsNotificationHelper.EXTRA_TITLE) ?: "Cuộc họp đồ án"
        val projectCode = intent.getStringExtra(AipmsNotificationHelper.EXTRA_PROJECT_CODE)
        val projectId = intent.getLongExtra(AipmsNotificationHelper.EXTRA_PROJECT_ID, 0L)
        val sourceType = intent.getStringExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE) ?: "MEETING"
        val reminderKey = intent.getStringExtra(AipmsNotificationHelper.EXTRA_REMINDER_KEY)
            ?: "${sourceType}_${meetingId}_${startAtMs}"

        if (AipmsNotificationPrefs.isMeetingMuted(context, meetingId, sourceType)) return
        if (AipmsNotificationPrefs.isMeetingFired(context, reminderKey)) return
        AipmsNotificationPrefs.markMeetingFired(context, reminderKey)

        if (AipmsNotificationPrefs.isMeetingAlarmSoundEnabled(context)) {
            MeetingAlarmRingService.startAlarm(
                context = context,
                meetingId = meetingId,
                title = title,
                projectCode = projectCode,
                startAtMs = startAtMs,
                projectId = if (projectId > 0L) projectId else null,
                sourceType = sourceType,
            )
        } else {
            AipmsNotificationHelper.showMeetingReminderNotification(
                context = context,
                meetingId = meetingId,
                title = title,
                projectCode = projectCode,
                startAtMs = startAtMs,
                projectId = if (projectId > 0L) projectId else null,
                sourceType = sourceType,
            )
        }
    }
}
