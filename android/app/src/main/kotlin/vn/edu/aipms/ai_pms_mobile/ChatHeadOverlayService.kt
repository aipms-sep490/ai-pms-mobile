package vn.edu.aipms.ai_pms_mobile

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Messenger-style floating Chat Head Bubble & Quick-Reply popup rendered outside the app
 * over the Home Screen / other apps using Android WindowManager overlay (API 26–36).
 */
class ChatHeadOverlayService : Service() {

    private lateinit var windowManager: WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val networkExecutor = Executors.newSingleThreadExecutor()

    private var bubbleContainer: FrameLayout? = null
    private var bubbleParams: WindowManager.LayoutParams? = null
    private var badgeView: TextView? = null

    private var previewView: LinearLayout? = null
    private var previewParams: WindowManager.LayoutParams? = null
    private var previewSenderView: TextView? = null
    private var previewBodyView: TextView? = null

    private var dismissZoneView: FrameLayout? = null
    private var dismissZoneParams: WindowManager.LayoutParams? = null

    private var popupContainer: LinearLayout? = null
    private var popupParams: WindowManager.LayoutParams? = null
    private var popupTitleView: TextView? = null
    private var popupMessagesContainer: LinearLayout? = null
    private var popupScrollView: ScrollView? = null
    private var popupStatusView: TextView? = null
    private var popupInputView: EditText? = null
    private var popupSendBtn: TextView? = null

    private var activeConversationId: String = ""
    private var activeConversationTitle: String = "Trò chuyện AI-PMS"
    private var activeSenderName: String = ""
    private var activeLastMessage: String = ""
    private var unreadCount: Int = 0
    private var popupExpanded: Boolean = false
    private var sendingReply: Boolean = false

    private val hidePreviewRunnable = Runnable { removePreviewSafely() }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics,
    ).toInt()

    private fun overlayWindowType(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        when (intent.action) {
            ACTION_DISMISS -> {
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_LOCAL_REPLY -> {
                val convId = intent.getStringExtra(EXTRA_CONV_ID).orEmpty()
                if (convId.isNotEmpty() && convId == activeConversationId && popupExpanded) {
                    refreshPopupMessages()
                }
                return START_NOT_STICKY
            }

            else -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                val convId = intent.getStringExtra(EXTRA_CONV_ID).orEmpty().ifEmpty { "0" }
                val convTitle = intent.getStringExtra(EXTRA_CONV_TITLE).orEmpty()
                    .ifEmpty { "Trò chuyện AI-PMS" }
                val sender = intent.getStringExtra(EXTRA_SENDER_NAME).orEmpty()
                    .ifEmpty { convTitle }
                val body = intent.getStringExtra(EXTRA_MESSAGE_BODY).orEmpty()
                    .ifEmpty { "Bạn có tin nhắn mới" }
                val incrementUnread = intent.getBooleanExtra(EXTRA_INCREMENT_UNREAD, true)
                val autoExpand = intent.getBooleanExtra(EXTRA_AUTO_EXPAND, false)

                val sameConv = convId == activeConversationId
                activeConversationId = convId
                activeConversationTitle = convTitle
                activeSenderName = sender
                activeLastMessage = body
                unreadCount = if (popupExpanded && sameConv) {
                    0
                } else if (incrementUnread) {
                    unreadCount + 1
                } else {
                    maxOf(unreadCount, 1)
                }

                ensureBubbleView()
                updateBadge()

                if (autoExpand) {
                    showPopup()
                } else if (popupExpanded) {
                    popupTitleView?.text = activeConversationTitle
                    refreshPopupMessages()
                } else {
                    showPreviewPill(sender, body)
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun ensureBubbleView() {
        if (bubbleContainer != null) return

        val screenWidth = resources.displayMetrics.widthPixels
        val sizePx = dp(62)

        val root = FrameLayout(this)

        // Outer circular elevated blue-ringed chat bubble
        val circle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
                setStroke(dp(3), Color.parseColor("#0066B3"))
            }
            clipToOutline = true
            elevation = dp(8).toFloat()
            val pad = dp(10)
            setPadding(pad, pad, pad, pad)
        }

        val iconView = ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher)
            scaleType = ImageView.ScaleType.FIT_CENTER
            contentDescription = "Bong bóng chat AI-PMS"
        }
        circle.addView(
            iconView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )

        val circleLp = FrameLayout.LayoutParams(dp(56), dp(56), Gravity.BOTTOM or Gravity.START)
        root.addView(circle, circleLp)

        // Unread count pill on top-right
        val badge = TextView(this).apply {
            textSize = 11f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            minWidth = dp(20)
            setPadding(dp(5), dp(1), dp(5), dp(1))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(10).toFloat()
                setColor(Color.parseColor("#BE2638"))
                setStroke(dp(2), Color.WHITE)
            }
            elevation = dp(10).toFloat()
        }
        val badgeLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            dp(20),
            Gravity.TOP or Gravity.END,
        )
        root.addView(badge, badgeLp)
        badgeView = badge

        val params = WindowManager.LayoutParams(
            sizePx,
            sizePx,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = screenWidth - sizePx - dp(12)
            y = dp(180)
        }

        attachBubbleTouchListener(root, params)
        windowManager.addView(root, params)
        bubbleContainer = root
        bubbleParams = params
    }

    private fun attachBubbleTouchListener(view: View, params: WindowManager.LayoutParams) {
        var initialX = 0
        var initialY = 0
        var initialTouchX = 0f
        var initialTouchY = 0f
        var moved = false

        view.setOnTouchListener { _, event ->
            val screenW = resources.displayMetrics.widthPixels
            val screenH = resources.displayMetrics.heightPixels
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    moved = false
                    true
                }

                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - initialTouchX).toInt()
                    val dy = (event.rawY - initialTouchY).toInt()
                    if (!moved && (abs(dx) > dp(6) || abs(dy) > dp(6))) {
                        moved = true
                        removePreviewSafely()
                        if (!popupExpanded) showDismissZone()
                    }
                    if (moved) {
                        params.x = (initialX + dx).coerceIn(0, screenW - params.width)
                        params.y = (initialY + dy).coerceIn(dp(24), screenH - params.height - dp(24))
                        try {
                            windowManager.updateViewLayout(view, params)
                        } catch (_: Throwable) {
                        }
                    }
                    true
                }

                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    removeDismissZoneSafely()
                    if (!moved) {
                        if (popupExpanded) {
                            removePopupSafely()
                        } else {
                            showPopup()
                        }
                    } else {
                        // Dismiss if dropped near bottom-center dismiss zone
                        val centerX = params.x + params.width / 2
                        val centerY = params.y + params.height / 2
                        if (centerY > screenH - dp(150) &&
                            abs(centerX - screenW / 2) < dp(90)
                        ) {
                            stopSelf()
                            return@setOnTouchListener true
                        }
                        // Snap horizontally to nearest screen edge
                        params.x = if (centerX < screenW / 2) {
                            dp(10)
                        } else {
                            screenW - params.width - dp(10)
                        }
                        try {
                            windowManager.updateViewLayout(view, params)
                        } catch (_: Throwable) {
                        }
                    }
                    true
                }

                else -> false
            }
        }
    }

    private fun updateBadge() {
        val badge = badgeView ?: return
        if (unreadCount <= 0) {
            badge.visibility = View.GONE
        } else {
            badge.visibility = View.VISIBLE
            badge.text = if (unreadCount > 99) "99+" else unreadCount.toString()
        }
    }

    private fun showPreviewPill(sender: String, body: String) {
        mainHandler.removeCallbacks(hidePreviewRunnable)
        val bParams = bubbleParams ?: return
        val screenW = resources.displayMetrics.widthPixels

        if (previewView == null) {
            val card = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12), dp(8), dp(12), dp(8))
                background = GradientDrawable().apply {
                    shape = GradientDrawable.RECTANGLE
                    cornerRadius = dp(14).toFloat()
                    setColor(Color.WHITE)
                    setStroke(dp(1), Color.parseColor("#CBD5E1"))
                }
                elevation = dp(8).toFloat()
                setOnClickListener {
                    removePreviewSafely()
                    showPopup()
                }
            }

            val senderTv = TextView(this).apply {
                textSize = 12.5f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.parseColor("#0066B3"))
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            }
            val bodyTv = TextView(this).apply {
                textSize = 12.5f
                setTextColor(Color.parseColor("#0F172A"))
                maxLines = 2
                ellipsize = TextUtils.TruncateAt.END
            }
            card.addView(senderTv)
            card.addView(bodyTv)
            previewSenderView = senderTv
            previewBodyView = bodyTv

            val widthPx = minOf(dp(220), screenW - dp(96))
            val isRightSide = bParams.x > screenW / 2
            val pParams = WindowManager.LayoutParams(
                widthPx,
                WindowManager.LayoutParams.WRAP_CONTENT,
                overlayWindowType(),
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT,
            ).apply {
                gravity = Gravity.TOP or Gravity.START
                x = if (isRightSide) maxOf(dp(10), bParams.x - widthPx - dp(8)) else bParams.x + bParams.width + dp(8)
                y = bParams.y + dp(4)
            }
            windowManager.addView(card, pParams)
            previewView = card
            previewParams = pParams
        } else {
            val pParams = previewParams
            if (pParams != null) {
                val isRightSide = bParams.x > screenW / 2
                pParams.x = if (isRightSide) maxOf(dp(10), bParams.x - pParams.width - dp(8)) else bParams.x + bParams.width + dp(8)
                pParams.y = bParams.y + dp(4)
                try {
                    windowManager.updateViewLayout(previewView, pParams)
                } catch (_: Throwable) {
                }
            }
        }

        previewSenderView?.text = sender
        previewBodyView?.text = body
        mainHandler.postDelayed(hidePreviewRunnable, 5500L)
    }

    private fun showDismissZone() {
        if (dismissZoneView != null) return
        val zone = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#CCBE2638"))
                setStroke(dp(2), Color.WHITE)
            }
            elevation = dp(8).toFloat()
        }
        val label = TextView(this).apply {
            text = "✕"
            textSize = 20f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        }
        zone.addView(
            label,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        val params = WindowManager.LayoutParams(
            dp(54),
            dp(54),
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = dp(48)
        }
        windowManager.addView(zone, params)
        dismissZoneView = zone
        dismissZoneParams = params
    }

    private fun showPopup() {
        removePreviewSafely()
        unreadCount = 0
        updateBadge()
        if (popupContainer != null) {
            popupExpanded = true
            popupTitleView?.text = activeConversationTitle
            refreshPopupMessages()
            return
        }

        val screenW = resources.displayMetrics.widthPixels
        val cardWidth = minOf(dp(340), screenW - dp(24))

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(18).toFloat()
                setColor(Color.WHITE)
                setStroke(dp(1), Color.parseColor("#CBD5E1"))
            }
            elevation = dp(12).toFloat()
            clipToOutline = true
        }

        // Header bar (FPT Primary Blue)
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#0066B3"))
            setPadding(dp(14), dp(10), dp(10), dp(10))
        }
        val titleTv = TextView(this).apply {
            text = activeConversationTitle
            textSize = 14.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        popupTitleView = titleTv

        val openAppBtn = TextView(this).apply {
            text = "Mở app"
            textSize = 12f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(10), dp(6), dp(10), dp(6))
            background = GradientDrawable().apply {
                cornerRadius = dp(8).toFloat()
                setColor(Color.parseColor("#33FFFFFF"))
            }
            setOnClickListener { openConversationInApp() }
        }
        val closeBtn = TextView(this).apply {
            text = "✕"
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(12), dp(4), dp(6), dp(4))
            setOnClickListener { removePopupSafely() }
        }

        header.addView(titleTv)
        header.addView(openAppBtn)
        header.addView(closeBtn)
        card.addView(header)

        // Messages scroll area
        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(210),
            )
            setBackgroundColor(Color.parseColor("#F7F9FC"))
        }
        val messagesCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
        }
        scroll.addView(messagesCol)
        popupScrollView = scroll
        popupMessagesContainer = messagesCol
        card.addView(scroll)

        // Inline status line (hidden unless sending / error)
        val statusTv = TextView(this).apply {
            textSize = 11.5f
            setTextColor(Color.parseColor("#475569"))
            setPadding(dp(12), dp(4), dp(12), dp(2))
            visibility = View.GONE
        }
        popupStatusView = statusTv
        card.addView(statusTv)

        // Reply composer row
        val composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(8), dp(10), dp(10))
            setBackgroundColor(Color.WHITE)
        }
        val input = EditText(this).apply {
            hint = "Nhập tin nhắn nhanh…"
            textSize = 13.5f
            setTextColor(Color.parseColor("#0F172A"))
            setHintTextColor(Color.parseColor("#94A3B8"))
            maxLines = 3
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                cornerRadius = dp(12).toFloat()
                setColor(Color.parseColor("#F1F5F9"))
                setStroke(dp(1), Color.parseColor("#CBD5E1"))
            }
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f,
            )
        }
        popupInputView = input

        val sendBtn = TextView(this).apply {
            text = "Gửi"
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(10), dp(14), dp(10))
            background = GradientDrawable().apply {
                cornerRadius = dp(12).toFloat()
                setColor(Color.parseColor("#0066B3"))
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            lp.marginStart = dp(8)
            layoutParams = lp
            setOnClickListener { sendQuickReply() }
        }
        popupSendBtn = sendBtn

        composer.addView(input)
        composer.addView(sendBtn)
        card.addView(composer)

        // Focusable overlay params so Android soft keyboard can type directly outside the app
        val pParams = WindowManager.LayoutParams(
            cardWidth,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = dp(92)
            softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
        }

        card.setOnTouchListener { _, ev ->
            if (ev.action == MotionEvent.ACTION_OUTSIDE) {
                removePopupSafely()
                true
            } else {
                false
            }
        }

        windowManager.addView(card, pParams)
        popupContainer = card
        popupParams = pParams
        popupExpanded = true
        refreshPopupMessages()
    }

    private fun refreshPopupMessages() {
        val container = popupMessagesContainer ?: return
        container.removeAllViews()

        val history = AipmsNotificationPrefs.getChatBubbleHistory(this, activeConversationId)
        if (history.length() == 0 && activeLastMessage.isNotBlank()) {
            addBubbleRow(container, activeSenderName, activeLastMessage, isOwn = false)
        } else {
            for (i in 0 until history.length()) {
                val item = history.optJSONObject(i) ?: continue
                addBubbleRow(
                    container = container,
                    sender = item.optString("senderName", ""),
                    body = item.optString("body", ""),
                    isOwn = item.optBoolean("isOwn", false),
                )
            }
        }

        popupScrollView?.post {
            popupScrollView?.fullScroll(View.FOCUS_DOWN)
        }
    }

    private fun addBubbleRow(
        container: LinearLayout,
        sender: String,
        body: String,
        isOwn: Boolean,
    ) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = if (isOwn) Gravity.END else Gravity.START
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            lp.bottomMargin = dp(8)
            layoutParams = lp
        }

        if (!isOwn && sender.isNotBlank()) {
            val nameTv = TextView(this).apply {
                text = sender
                textSize = 11f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.parseColor("#64748B"))
                setPadding(dp(4), 0, dp(4), dp(2))
            }
            row.addView(nameTv)
        }

        val bubble = TextView(this).apply {
            text = body
            textSize = 13.5f
            setTextColor(if (isOwn) Color.parseColor("#0F172A") else Color.parseColor("#0F172A"))
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(
                    if (isOwn) Color.parseColor("#E3F2FD") else Color.WHITE,
                )
                setStroke(
                    dp(1),
                    if (isOwn) Color.parseColor("#93C5FD") else Color.parseColor("#E2E8F0"),
                )
            }
        }
        row.addView(bubble)
        container.addView(row)
    }

    private fun sendQuickReply() {
        if (sendingReply) return
        val input = popupInputView ?: return
        val text = input.text?.toString()?.trim().orEmpty()
        if (text.isEmpty()) return
        val convId = activeConversationId
        if (convId.isEmpty() || convId == "0") {
            // Demo/preview bubble without real conversation ID: append locally.
            AipmsNotificationPrefs.appendChatBubbleMessage(
                context = this,
                conversationId = convId,
                senderName = AipmsNotificationPrefs.getUserName(this),
                body = text,
                isOwn = true,
            )
            input.setText("")
            refreshPopupMessages()
            return
        }

        sendingReply = true
        popupSendBtn?.isEnabled = false
        popupStatusView?.apply {
            this.text = "Đang gửi…"
            setTextColor(Color.parseColor("#0066B3"))
            visibility = View.VISIBLE
        }

        val appCtx = applicationContext
        networkExecutor.execute {
            val ok = NotificationReplyReceiver.sendChatMessageDirect(appCtx, convId, text)
            mainHandler.post {
                sendingReply = false
                popupSendBtn?.isEnabled = true
                if (ok) {
                    AipmsNotificationPrefs.appendChatBubbleMessage(
                        context = appCtx,
                        conversationId = convId,
                        senderName = AipmsNotificationPrefs.getUserName(appCtx),
                        body = text,
                        isOwn = true,
                    )
                    popupInputView?.setText("")
                    popupStatusView?.visibility = View.GONE
                    refreshPopupMessages()
                } else {
                    popupStatusView?.apply {
                        this.text = "Chưa gửi được lúc này. Bấm \"Mở app\" để thử lại."
                        setTextColor(Color.parseColor("#BE2638"))
                        visibility = View.VISIBLE
                    }
                }
            }
        }
    }

    private fun openConversationInApp() {
        val convLongId = activeConversationId.toLongOrNull() ?: 0L
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(AipmsNotificationHelper.EXTRA_ENTITY_TYPE, if (convLongId > 0L) "CHAT" else "CHAT_INBOX")
            putExtra(AipmsNotificationHelper.EXTRA_ENTITY_ID, convLongId)
            putExtra(AipmsNotificationHelper.EXTRA_CONVERSATION_ID, activeConversationId)
            putExtra(AipmsNotificationHelper.EXTRA_TITLE, activeConversationTitle)
        }
        removePopupSafely()
        startActivity(launchIntent)
    }

    private fun removePreviewSafely() {
        mainHandler.removeCallbacks(hidePreviewRunnable)
        previewView?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Throwable) {
            }
        }
        previewView = null
        previewParams = null
        previewSenderView = null
        previewBodyView = null
    }

    private fun removeDismissZoneSafely() {
        dismissZoneView?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Throwable) {
            }
        }
        dismissZoneView = null
        dismissZoneParams = null
    }

    private fun removePopupSafely() {
        popupContainer?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Throwable) {
            }
        }
        popupContainer = null
        popupParams = null
        popupTitleView = null
        popupMessagesContainer = null
        popupScrollView = null
        popupStatusView = null
        popupInputView = null
        popupSendBtn = null
        popupExpanded = false
    }

    override fun onDestroy() {
        removePreviewSafely()
        removeDismissZoneSafely()
        removePopupSafely()
        bubbleContainer?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Throwable) {
            }
        }
        bubbleContainer = null
        bubbleParams = null
        networkExecutor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val ACTION_SHOW = "vn.edu.aipms.CHAT_HEAD_SHOW"
        private const val ACTION_DISMISS = "vn.edu.aipms.CHAT_HEAD_DISMISS"
        private const val ACTION_LOCAL_REPLY = "vn.edu.aipms.CHAT_HEAD_LOCAL_REPLY"

        private const val EXTRA_CONV_ID = "conv_id"
        private const val EXTRA_CONV_TITLE = "conv_title"
        private const val EXTRA_SENDER_NAME = "sender_name"
        private const val EXTRA_MESSAGE_BODY = "message_body"
        private const val EXTRA_INCREMENT_UNREAD = "increment_unread"
        private const val EXTRA_AUTO_EXPAND = "auto_expand"

        fun showIncomingMessage(
            context: Context,
            conversationId: String,
            conversationTitle: String,
            senderName: String,
            messageBody: String,
            incrementUnread: Boolean = true,
            autoExpand: Boolean = false,
        ) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(context)) {
                return
            }
            val intent = Intent(context, ChatHeadOverlayService::class.java).apply {
                action = ACTION_SHOW
                putExtra(EXTRA_CONV_ID, conversationId)
                putExtra(EXTRA_CONV_TITLE, conversationTitle)
                putExtra(EXTRA_SENDER_NAME, senderName)
                putExtra(EXTRA_MESSAGE_BODY, messageBody)
                putExtra(EXTRA_INCREMENT_UNREAD, incrementUnread)
                putExtra(EXTRA_AUTO_EXPAND, autoExpand)
            }
            try {
                context.startService(intent)
            } catch (_: Throwable) {
            }
        }

        fun notifyLocalReplySent(context: Context, conversationId: String, body: String) {
            val intent = Intent(context, ChatHeadOverlayService::class.java).apply {
                action = ACTION_LOCAL_REPLY
                putExtra(EXTRA_CONV_ID, conversationId)
                putExtra(EXTRA_MESSAGE_BODY, body)
            }
            try {
                context.startService(intent)
            } catch (_: Throwable) {
            }
        }

        fun dismiss(context: Context) {
            try {
                context.stopService(Intent(context, ChatHeadOverlayService::class.java))
            } catch (_: Throwable) {
            }
        }
    }
}
