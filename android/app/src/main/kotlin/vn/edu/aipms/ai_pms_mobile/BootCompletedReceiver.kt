package vn.edu.aipms.ai_pms_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Restores stored 30-minute meeting alarms and lightweight background notification sync
 * after device reboot or app package upgrade.
 */
class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }
        if (!AipmsNotificationPrefs.hasActiveSession(context)) return
        AipmsNotificationHelper.ensureChannels(context)
        AipmsNotificationHelper.rescheduleStoredMeetings(context)
        if (AipmsNotificationPrefs.isBackgroundSyncEnabled(context) &&
            AipmsNotificationPrefs.isNotificationsEnabled(context)
        ) {
            AipmsBackgroundSyncService.start(context)
        }
    }
}
