package vn.edu.aipms.ai_pms_mobile

import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

/**
 * Plays a continuous, recognizable pre-meeting alarm bell (30 minutes prior)
 * with rhythmic vibration and a persistent tap-to-silence notification.
 *
 * Silenced immediately when the user:
 *  - taps "Tắt chuông" on the notification,
 *  - taps the notification itself (also opens the meeting detail),
 *  - taps "Tắt chuông" in the in-app ringing banner, or
 *  - reaches the 60-second safety auto-stop timeout.
 */
class MeetingAlarmRingService : Service() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var mediaPlayer: MediaPlayer? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var vibrator: Vibrator? = null
    private var autoStopRunnable: Runnable? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP_ALARM -> {
                stopRingingAndShutdown()
                return START_NOT_STICKY
            }

            ACTION_START_ALARM -> {
                val meetingId = intent.getLongExtra(AipmsNotificationHelper.EXTRA_ENTITY_ID, 0L)
                val title = intent.getStringExtra(AipmsNotificationHelper.EXTRA_TITLE)
                    ?.trim().orEmpty().ifEmpty { "Cuộc họp đồ án" }
                val projectCode = intent.getStringExtra(AipmsNotificationHelper.EXTRA_PROJECT_CODE)
                val startAtMs = intent.getLongExtra(
                    AipmsNotificationHelper.EXTRA_START_AT_MS,
                    System.currentTimeMillis() + 30L * 60L * 1000L,
                )
                val projectId = intent.getLongExtra(AipmsNotificationHelper.EXTRA_PROJECT_ID, 0L)
                val sourceType = intent.getStringExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE)
                    ?: "MEETING"
                val reminderStage = intent.getStringExtra(AipmsNotificationHelper.EXTRA_REMINDER_STAGE)
                    ?: AipmsNotificationHelper.STAGE_PRE_30M

                startRinging(
                    meetingId = if (meetingId > 0L) meetingId else 1L,
                    title = title,
                    projectCode = projectCode,
                    startAtMs = startAtMs,
                    projectId = if (projectId > 0L) projectId else null,
                    sourceType = sourceType,
                    reminderStage = reminderStage,
                )
                return START_NOT_STICKY
            }

            else -> {
                stopSelf()
                return START_NOT_STICKY
            }
        }
    }

    private fun startRinging(
        meetingId: Long,
        title: String,
        projectCode: String?,
        startAtMs: Long,
        projectId: Long?,
        sourceType: String,
        reminderStage: String = AipmsNotificationHelper.STAGE_PRE_30M,
    ) {
        stopAudioAndVibration()
        AipmsNotificationHelper.ensureChannels(this)

        val normalizedStage = reminderStage.trim().uppercase(Locale.ROOT)
            .ifEmpty { AipmsNotificationHelper.STAGE_PRE_30M }
        val isStartSoon = normalizedStage == AipmsNotificationHelper.STAGE_START_SOON_2M

        AipmsNotificationPrefs.saveActiveMeetingAlarm(
            context = this,
            meetingId = meetingId,
            title = title,
            projectCode = projectCode,
            startAtMs = startAtMs,
            projectId = projectId,
            sourceType = sourceType,
            reminderStage = normalizedStage,
        )

        val nowMs = System.currentTimeMillis()
        val diffMin = kotlin.math.ceil((startAtMs - nowMs).toDouble() / 60000.0).toInt().coerceAtLeast(0)
        val leadLabel = if (isStartSoon) {
            when {
                diffMin <= 1 -> "Sắp bắt đầu ngay · Chưa tham dự"
                else -> "Còn $diffMin phút · Bạn chưa tham dự"
            }
        } else {
            when {
                diffMin <= 1 -> "Sắp bắt đầu ngay"
                diffMin in 27..33 -> "Chuông nhắc họp · còn 30 phút"
                else -> "Chuông nhắc họp · còn $diffMin phút"
            }
        }
        val formattedTime = SimpleDateFormat("HH:mm · dd/MM", Locale.getDefault())
            .format(Date(startAtMs))
        val prefix = if (!projectCode.isNullOrBlank()) "$projectCode · " else ""
        val body = if (isStartSoon) {
            "${prefix}Cuộc họp bắt đầu lúc $formattedTime. Bạn chưa tham dự — chạm để tắt chuông và tham gia ngay!"
        } else {
            "${prefix}Bắt đầu lúc $formattedTime. Chạm để tắt chuông và mở lịch họp."
        }

        val openAndSilenceIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE, sourceType.uppercase(Locale.ROOT))
            putExtra(AipmsNotificationHelper.EXTRA_ENTITY_ID, meetingId)
            if (projectId != null && projectId > 0L) {
                putExtra(AipmsNotificationHelper.EXTRA_PROJECT_ID, projectId)
            }
            putExtra(AipmsNotificationHelper.EXTRA_TITLE, title)
            putExtra(AipmsNotificationHelper.EXTRA_STOP_ALARM, true)
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val openPending = PendingIntent.getActivity(
            this,
            39000 + abs((meetingId % 1000).toInt()),
            openAndSilenceIntent,
            piFlags,
        )

        val stopIntent = Intent(this, MeetingAlarmStopReceiver::class.java).apply {
            action = ACTION_STOP_ALARM
        }
        val stopPending = PendingIntent.getBroadcast(
            this,
            39500,
            stopIntent,
            piFlags,
        )

        val notification = NotificationCompat.Builder(
            this,
            AipmsNotificationHelper.CHANNEL_MEETING_ALARM,
        )
            .setSmallIcon(R.drawable.ic_stat_aipms)
            .setColor(if (isStartSoon) 0xFFBE2638.toInt() else 0xFF0066B3.toInt())
            .setContentTitle("$leadLabel: $title")
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(true)
            .setContentIntent(openPending)
            .setDeleteIntent(stopPending)
            .addAction(0, "Tắt chuông", stopPending)
            .addAction(0, if (isStartSoon) "Tham gia ngay" else "Mở lịch họp", openPending)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    ALARM_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(ALARM_NOTIFICATION_ID, notification)
            }
        } catch (_: Throwable) {
            if (AipmsNotificationHelper.isNotificationsPermissionGranted(this)) {
                NotificationManagerCompat.from(this).notify(ALARM_NOTIFICATION_ID, notification)
            }
        }

        startAlarmAudio()
        startAlarmVibration()

        MainActivity.notifyMeetingAlarmChanged(
            mapOf(
                "ringing" to true,
                "meetingId" to meetingId,
                "title" to title,
                "projectCode" to (projectCode ?: ""),
                "startAtMs" to startAtMs,
                "projectId" to (projectId ?: 0L),
                "sourceType" to sourceType,
                "reminderStage" to normalizedStage,
            ),
        )

        val stopper = Runnable { stopRingingAndShutdown() }
        autoStopRunnable = stopper
        mainHandler.postDelayed(stopper, AUTO_STOP_TIMEOUT_MS)
    }

    private fun startAlarmAudio() {
        val alarmAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            audioManager = am
            if (am != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                        .setAudioAttributes(alarmAttrs)
                        .setWillPauseWhenDucked(false)
                        .build()
                    audioFocusRequest = req
                    am.requestAudioFocus(req)
                } else {
                    @Suppress("DEPRECATION")
                    am.requestAudioFocus(
                        null,
                        AudioManager.STREAM_ALARM,
                        AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
                    )
                }
            }
        } catch (_: Throwable) {
        }

        val uris = listOfNotNull(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
        )
        for (uri in uris) {
            var candidate: MediaPlayer? = null
            try {
                candidate = MediaPlayer().apply {
                    setAudioAttributes(alarmAttrs)
                    setDataSource(this@MeetingAlarmRingService, uri)
                    isLooping = true
                    prepare()
                    start()
                }
                mediaPlayer = candidate
                return
            } catch (_: Throwable) {
                try {
                    candidate?.release()
                } catch (_: Throwable) {
                }
                // Try next fallback ringtone URI cleanly without leaking MediaPlayer.
            }
        }
    }

    private fun startAlarmVibration() {
        try {
            val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            vibrator = vib
            val pattern = longArrayOf(0L, 550L, 350L, 550L, 900L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val effect = VibrationEffect.createWaveform(pattern, 0)
                val attrs = VibrationAttributes.Builder()
                    .setUsage(VibrationAttributes.USAGE_ALARM)
                    .build()
                vib?.vibrate(effect, attrs)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                vib?.vibrate(pattern, 0)
            }
        } catch (_: Throwable) {
            // Best-effort vibration on emulator/devices without vibrator hardware.
        }
    }

    private fun stopAudioAndVibration() {
        autoStopRunnable?.let { mainHandler.removeCallbacks(it) }
        autoStopRunnable = null
        try {
            mediaPlayer?.let { p ->
                if (p.isPlaying) p.stop()
                p.reset()
                p.release()
            }
        } catch (_: Throwable) {
        }
        mediaPlayer = null
        try {
            val am = audioManager
            if (am != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
                } else {
                    @Suppress("DEPRECATION")
                    am.abandonAudioFocus(null)
                }
            }
        } catch (_: Throwable) {
        }
        audioFocusRequest = null
        audioManager = null
        try {
            vibrator?.cancel()
        } catch (_: Throwable) {
        }
        vibrator = null
    }

    private fun stopRingingAndShutdown() {
        stopAudioAndVibration()
        AipmsNotificationPrefs.clearActiveMeetingAlarm(this)
        try {
            NotificationManagerCompat.from(this).cancel(ALARM_NOTIFICATION_ID)
        } catch (_: Throwable) {
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {
        }
        MainActivity.notifyMeetingAlarmChanged(mapOf("ringing" to false))
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopRingingAndShutdown()
    }

    override fun onDestroy() {
        stopAudioAndVibration()
        AipmsNotificationPrefs.clearActiveMeetingAlarm(this)
        super.onDestroy()
    }

    companion object {
        const val ACTION_START_ALARM = "vn.edu.aipms.action.START_MEETING_ALARM"
        const val ACTION_STOP_ALARM = "vn.edu.aipms.action.STOP_MEETING_ALARM"
        private const val ALARM_NOTIFICATION_ID = 39991
        private const val AUTO_STOP_TIMEOUT_MS = 60_000L

        fun startAlarm(
            context: Context,
            meetingId: Long,
            title: String,
            projectCode: String?,
            startAtMs: Long,
            projectId: Long?,
            sourceType: String = "MEETING",
            reminderStage: String = AipmsNotificationHelper.STAGE_PRE_30M,
        ) {
            val intent = Intent(context, MeetingAlarmRingService::class.java).apply {
                action = ACTION_START_ALARM
                putExtra(AipmsNotificationHelper.EXTRA_ENTITY_ID, meetingId)
                putExtra(AipmsNotificationHelper.EXTRA_TITLE, title)
                if (!projectCode.isNullOrBlank()) {
                    putExtra(AipmsNotificationHelper.EXTRA_PROJECT_CODE, projectCode)
                }
                putExtra(AipmsNotificationHelper.EXTRA_START_AT_MS, startAtMs)
                if (projectId != null && projectId > 0L) {
                    putExtra(AipmsNotificationHelper.EXTRA_PROJECT_ID, projectId)
                }
                putExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE, sourceType)
                putExtra(AipmsNotificationHelper.EXTRA_REMINDER_STAGE, reminderStage)
            }
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Throwable) {
                try {
                    context.startService(intent)
                } catch (_: Throwable) {
                    // Fallback to standard meeting notification if OS blocks FGS start.
                    AipmsNotificationHelper.showMeetingReminderNotification(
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
        }

        fun stopAlarm(context: Context) {
            AipmsNotificationPrefs.clearActiveMeetingAlarm(context)
            try {
                NotificationManagerCompat.from(context).cancel(ALARM_NOTIFICATION_ID)
            } catch (_: Throwable) {
            }
            try {
                context.stopService(Intent(context, MeetingAlarmRingService::class.java))
            } catch (_: Throwable) {
            }
            MainActivity.notifyMeetingAlarmChanged(mapOf("ringing" to false))
        }
    }
}
