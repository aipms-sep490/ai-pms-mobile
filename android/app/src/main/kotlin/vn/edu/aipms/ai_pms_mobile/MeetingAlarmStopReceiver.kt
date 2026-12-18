package vn.edu.aipms.ai_pms_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Safely silences the active pre-meeting alarm bell from notification action buttons
 * or swipe-dismiss without triggering Android 12+ background startService restrictions.
 */
class MeetingAlarmStopReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        MeetingAlarmRingService.stopAlarm(context.applicationContext)
    }
}
