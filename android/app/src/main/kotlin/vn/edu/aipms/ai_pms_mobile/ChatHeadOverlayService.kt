package vn.edu.aipms.ai_pms_mobile

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.text.InputFilter
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Single unified Messenger-style floating Chat Head Bubble & full-featured Floating Chat Window
 * (works both inside and outside AI-PMS over Android Home Screen / other apps).
 *
 * Supports:
 * - Switching between All / Group / Direct conversations (`GET /api/v1/chat/conversations`)
 * - Searching & picking any person to message directly (`GET /api/v1/chat/recipients` + `POST /conversations/direct`)
 * - Loading real message history (`GET /conversations/{id}/messages`) & marking read (`PUT /read`)
 * - Sending messages, replying (`replyToMessageId`), reacting with emoji (`PUT/DELETE /reactions`),
 *   editing (`PATCH`), recalling (`POST /recall`), and jumping into full app (`Mở app`).
 */
class ChatHeadOverlayService : Service() {

    private enum class PopupMode { CONVERSATIONS, RECIPIENTS, THREAD }

    private data class ConvItem(
        val id: String,
        val kind: String,
        val title: String,
        val unreadCount: Int,
        val lastPreview: String,
    )

    private data class PersonItem(
        val userId: String,
        val fullName: String,
        val subtitle: String,
    )

    private data class MsgItem(
        val id: String,
        val senderId: String,
        val senderName: String,
        val body: String,
        val isOwn: Boolean,
        val canEdit: Boolean,
        val canRecall: Boolean,
        val recalled: Boolean,
        val edited: Boolean,
        val replyBody: String?,
        val attachmentsSummary: String?,
        val reactionsSummary: String?,
        val myReactions: Set<String>,
        val concurrencyToken: String,
    )

    private lateinit var windowManager: WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val networkExecutor = Executors.newSingleThreadExecutor()

    // Floating circular chat head
    private var bubbleContainer: FrameLayout? = null
    private var bubbleParams: WindowManager.LayoutParams? = null
    private var badgeView: TextView? = null

    // Temporary incoming message toast next to bubble
    private var previewView: LinearLayout? = null
    private var previewParams: WindowManager.LayoutParams? = null
    private var previewSenderView: TextView? = null
    private var previewBodyView: TextView? = null

    // Bottom dismiss target while dragging
    private var dismissZoneView: FrameLayout? = null
    private var dismissZoneParams: WindowManager.LayoutParams? = null

    // Expanded floating chat popup
    private var popupContainer: LinearLayout? = null
    private var popupParams: WindowManager.LayoutParams? = null
    private var headerBackBtn: TextView? = null
    private var headerTitleView: TextView? = null
    private var headerRefreshBtn: TextView? = null
    private var headerOpenAppBtn: TextView? = null
    private var modeTabsBar: LinearLayout? = null
    private var filterBar: LinearLayout? = null
    private var searchBarRow: LinearLayout? = null
    private var searchInputView: EditText? = null
    private var contentScrollView: ScrollView? = null
    private var contentContainer: LinearLayout? = null
    private var statusBannerView: TextView? = null
    private var replyEditBanner: LinearLayout? = null
    private var replyEditBannerText: TextView? = null
    private var composerRow: LinearLayout? = null
    private var composerInput: EditText? = null
    private var composerSendBtn: TextView? = null

    private var popupMode: PopupMode = PopupMode.CONVERSATIONS
    private var convFilter: String = "ALL" // ALL | GROUP | DIRECT
    private var activeConversationId: String = ""
    private var activeConversationTitle: String = "Tin nhắn AI-PMS"
    private var activeSenderName: String = ""
    private var activeLastMessage: String = ""
    private var unreadCount: Int = 0
    private var popupExpanded: Boolean = false
    private var busy: Boolean = false

    private var conversations: List<ConvItem> = emptyList()
    private var recipients: List<PersonItem> = emptyList()
    private var messages: List<MsgItem> = emptyList()
    private var canSendInActiveThread: Boolean = true
    private var selectedMsgForActions: MsgItem? = null
    private var pendingRecallMsgId: String? = null
    private var replyToMsg: MsgItem? = null
    private var editingMsg: MsgItem? = null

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
                if (convId.isNotEmpty() && convId == activeConversationId && popupExpanded && popupMode == PopupMode.THREAD) {
                    loadThreadMessages(convId)
                }
                return START_NOT_STICKY
            }

            else -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                val convId = intent.getStringExtra(EXTRA_CONV_ID).orEmpty().trim()
                val convTitle = intent.getStringExtra(EXTRA_CONV_TITLE).orEmpty()
                    .ifBlank { "Tin nhắn AI-PMS" }
                val sender = intent.getStringExtra(EXTRA_SENDER_NAME).orEmpty()
                    .ifBlank { convTitle }
                val body = intent.getStringExtra(EXTRA_MESSAGE_BODY).orEmpty()
                val incrementUnread = intent.getBooleanExtra(EXTRA_INCREMENT_UNREAD, true)
                val autoExpand = intent.getBooleanExtra(EXTRA_AUTO_EXPAND, false)

                val hasRealConv = convId.isNotEmpty() && convId != "0"
                val sameConv = convId == activeConversationId
                if (hasRealConv) {
                    activeConversationId = convId
                    activeConversationTitle = convTitle
                } else if (activeConversationId.isEmpty()) {
                    activeConversationTitle = convTitle
                }
                activeSenderName = sender
                if (body.isNotBlank()) activeLastMessage = body
                unreadCount = if (popupExpanded && sameConv && popupMode == PopupMode.THREAD) {
                    0
                } else if (incrementUnread) {
                    unreadCount + 1
                } else {
                    unreadCount
                }

                ensureBubbleView()
                updateBadge()

                if (autoExpand) {
                    popupMode = if (hasRealConv) PopupMode.THREAD else PopupMode.CONVERSATIONS
                    showPopup()
                } else if (popupExpanded) {
                    if (popupMode == PopupMode.THREAD && hasRealConv && sameConv) {
                        loadThreadMessages(convId)
                    } else if (popupMode == PopupMode.CONVERSATIONS) {
                        loadConversations()
                    }
                } else if (body.isNotBlank()) {
                    showPreviewPill(sender, body)
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun ensureBubbleView() {
        if (bubbleContainer != null) return

        val screenWidth = resources.displayMetrics.widthPixels
        val sizePx = dp(64)

        val root = FrameLayout(this)

        // Razor-sharp circular white bubble with FPT Primary Blue ring & transparent Tri-Ribbon "A" logo
        val circle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
                setStroke(dp(3), Color.parseColor("#0066B3"))
            }
            clipToOutline = true
            elevation = dp(8).toFloat()
            val pad = dp(11)
            setPadding(pad, pad, pad, pad)
        }

        val iconView = ImageView(this).apply {
            setImageResource(R.drawable.launch_logo)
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

        val circleLp = FrameLayout.LayoutParams(dp(58), dp(58), Gravity.BOTTOM or Gravity.START)
        root.addView(circle, circleLp)

        // Unread count badge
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
        try {
            windowManager.addView(root, params)
            bubbleContainer = root
            bubbleParams = params
        } catch (_: Throwable) {
            stopSelf()
        }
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
                            popupMode = if (activeConversationId.isNotEmpty() && activeConversationId != "0") {
                                PopupMode.THREAD
                            } else {
                                PopupMode.CONVERSATIONS
                            }
                            showPopup()
                        }
                    } else {
                        val centerX = params.x + params.width / 2
                        val centerY = params.y + params.height / 2
                        if (centerY > screenH - dp(150) &&
                            abs(centerX - screenW / 2) < dp(90)
                        ) {
                            stopSelf()
                            return@setOnTouchListener true
                        }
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
                    popupMode = if (activeConversationId.isNotEmpty() && activeConversationId != "0") {
                        PopupMode.THREAD
                    } else {
                        PopupMode.CONVERSATIONS
                    }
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

            val widthPx = minOf(dp(225), screenW - dp(96))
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
            try {
                windowManager.addView(card, pParams)
                previewView = card
                previewParams = pParams
            } catch (_: Throwable) {
                return
            }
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
        try {
            windowManager.addView(zone, params)
            dismissZoneView = zone
            dismissZoneParams = params
        } catch (_: Throwable) {
        }
    }

    private fun showPopup() {
        removePreviewSafely()
        unreadCount = 0
        updateBadge()
        if (popupContainer != null) {
            popupExpanded = true
            renderCurrentMode(fetch = true)
            return
        }

        val screenW = resources.displayMetrics.widthPixels
        val screenH = resources.displayMetrics.heightPixels
        val cardWidth = minOf(dp(360), screenW - dp(20))
        val scrollHeight = minOf(dp(300), (screenH * 0.42f).toInt())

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

        // Top Header Bar
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#0066B3"))
            setPadding(dp(10), dp(10), dp(8), dp(10))
        }
        val backBtn = TextView(this).apply {
            text = "←"
            textSize = 18f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(6), dp(4), dp(10), dp(4))
            visibility = View.GONE
            setOnClickListener {
                clearReplyAndEdit()
                selectedMsgForActions = null
                pendingRecallMsgId = null
                popupMode = PopupMode.CONVERSATIONS
                renderCurrentMode(fetch = true)
            }
        }
        headerBackBtn = backBtn

        val titleTv = TextView(this).apply {
            text = "Tin nhắn AI-PMS"
            textSize = 14.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        headerTitleView = titleTv

        val refreshBtn = TextView(this).apply {
            text = "↻"
            textSize = 17f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(8), dp(4), dp(8), dp(4))
            setOnClickListener { renderCurrentMode(fetch = true) }
        }
        headerRefreshBtn = refreshBtn

        val openAppBtn = TextView(this).apply {
            text = "Mở app"
            textSize = 12f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(9), dp(5), dp(9), dp(5))
            background = GradientDrawable().apply {
                cornerRadius = dp(8).toFloat()
                setColor(Color.parseColor("#33FFFFFF"))
            }
            setOnClickListener { openConversationInApp() }
        }
        headerOpenAppBtn = openAppBtn

        val closeBtn = TextView(this).apply {
            text = "✕"
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(10), dp(4), dp(6), dp(4))
            setOnClickListener { removePopupSafely() }
        }

        header.addView(backBtn)
        header.addView(titleTv)
        header.addView(refreshBtn)
        header.addView(openAppBtn)
        header.addView(closeBtn)
        card.addView(header)

        // Mode switcher bar: Hội thoại | Chọn người nhắn
        val tabs = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.WHITE)
            setPadding(dp(10), dp(8), dp(10), dp(6))
        }
        modeTabsBar = tabs
        card.addView(tabs)

        // Conversation filter bar: Tất cả | Nhóm | Cá nhân
        val filters = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#F7F9FC"))
            setPadding(dp(10), dp(4), dp(10), dp(6))
        }
        filterBar = filters
        card.addView(filters)

        // Recipient search bar (visible in RECIPIENTS mode)
        val searchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#F7F9FC"))
            setPadding(dp(10), dp(4), dp(10), dp(6))
            visibility = View.GONE
        }
        val searchInput = EditText(this).apply {
            hint = "Tìm tên hoặc email thành viên…"
            textSize = 13f
            setTextColor(Color.parseColor("#0F172A"))
            setHintTextColor(Color.parseColor("#94A3B8"))
            maxLines = 1
            setPadding(dp(10), dp(7), dp(10), dp(7))
            background = GradientDrawable().apply {
                cornerRadius = dp(10).toFloat()
                setColor(Color.WHITE)
                setStroke(dp(1), Color.parseColor("#CBD5E1"))
            }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        searchInputView = searchInput
        val searchBtn = TextView(this).apply {
            text = "Tìm"
            textSize = 12.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                cornerRadius = dp(10).toFloat()
                setColor(Color.parseColor("#0066B3"))
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            lp.marginStart = dp(6)
            layoutParams = lp
            setOnClickListener { loadRecipients(searchInput.text?.toString()?.trim().orEmpty()) }
        }
        searchRow.addView(searchInput)
        searchRow.addView(searchBtn)
        searchBarRow = searchRow
        card.addView(searchRow)

        // Inline status banner
        val statusTv = TextView(this).apply {
            textSize = 12f
            setTextColor(Color.parseColor("#0066B3"))
            setBackgroundColor(Color.parseColor("#EFF6FF"))
            setPadding(dp(12), dp(5), dp(12), dp(5))
            visibility = View.GONE
        }
        statusBannerView = statusTv
        card.addView(statusTv)

        // Main scrollable content area
        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                scrollHeight,
            )
            setBackgroundColor(Color.parseColor("#F7F9FC"))
        }
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), dp(10), dp(10), dp(10))
        }
        scroll.addView(container)
        contentScrollView = scroll
        contentContainer = container
        card.addView(scroll)

        // Reply / Edit context bar above composer
        val ctxBanner = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#E3F2FD"))
            setPadding(dp(12), dp(6), dp(8), dp(6))
            visibility = View.GONE
        }
        val ctxText = TextView(this).apply {
            textSize = 12f
            setTextColor(Color.parseColor("#0F172A"))
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        replyEditBannerText = ctxText
        val ctxClose = TextView(this).apply {
            text = "✕"
            textSize = 14f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.parseColor("#475569"))
            setPadding(dp(8), dp(2), dp(4), dp(2))
            setOnClickListener {
                clearReplyAndEdit()
                updateReplyEditBanner()
            }
        }
        ctxBanner.addView(ctxText)
        ctxBanner.addView(ctxClose)
        replyEditBanner = ctxBanner
        card.addView(ctxBanner)

        // Message Composer Row (visible in THREAD mode)
        val composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(8), dp(10), dp(10))
            setBackgroundColor(Color.WHITE)
            visibility = View.GONE
        }
        val input = EditText(this).apply {
            hint = "Nhập tin nhắn…"
            textSize = 13.5f
            setTextColor(Color.parseColor("#0F172A"))
            setHintTextColor(Color.parseColor("#94A3B8"))
            maxLines = 3
            setFilters(arrayOf<InputFilter>(InputFilter.LengthFilter(4000)))
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                cornerRadius = dp(12).toFloat()
                setColor(Color.parseColor("#F1F5F9"))
                setStroke(dp(1), Color.parseColor("#CBD5E1"))
            }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        composerInput = input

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
            setOnClickListener { submitComposer() }
        }
        composerSendBtn = sendBtn
        composer.addView(input)
        composer.addView(sendBtn)
        composerRow = composer
        card.addView(composer)

        val pParams = WindowManager.LayoutParams(
            cardWidth,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = dp(64)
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

        try {
            windowManager.addView(card, pParams)
            popupContainer = card
            popupParams = pParams
            popupExpanded = true
            renderCurrentMode(fetch = true)
        } catch (_: Throwable) {
            popupExpanded = false
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val screenW = resources.displayMetrics.widthPixels
        val screenH = resources.displayMetrics.heightPixels
        val bView = bubbleContainer
        val bParams = bubbleParams
        if (bView != null && bParams != null) {
            bParams.x = bParams.x.coerceIn(0, maxOf(0, screenW - bParams.width))
            bParams.y = bParams.y.coerceIn(dp(24), maxOf(dp(24), screenH - bParams.height - dp(24)))
            try {
                windowManager.updateViewLayout(bView, bParams)
            } catch (_: Throwable) {
            }
        }
        val pView = popupContainer
        val pParams = popupParams
        if (pView != null && pParams != null) {
            pParams.width = minOf(dp(360), maxOf(dp(260), screenW - dp(20)))
            try {
                windowManager.updateViewLayout(pView, pParams)
            } catch (_: Throwable) {
            }
        }
    }

    private fun renderCurrentMode(fetch: Boolean) {
        if (!popupExpanded) return

        val inThread = popupMode == PopupMode.THREAD
        headerBackBtn?.visibility = if (inThread) View.VISIBLE else View.GONE
        headerTitleView?.text = when (popupMode) {
            PopupMode.CONVERSATIONS -> "Tin nhắn AI-PMS"
            PopupMode.RECIPIENTS -> "Chọn người nhắn"
            PopupMode.THREAD -> activeConversationTitle
        }
        modeTabsBar?.visibility = if (inThread) View.GONE else View.VISIBLE
        filterBar?.visibility = if (popupMode == PopupMode.CONVERSATIONS) View.VISIBLE else View.GONE
        searchBarRow?.visibility = if (popupMode == PopupMode.RECIPIENTS) View.VISIBLE else View.GONE
        composerRow?.visibility = if (inThread) View.VISIBLE else View.GONE
        if (inThread) {
            composerInput?.isEnabled = canSendInActiveThread
            composerSendBtn?.isEnabled = canSendInActiveThread && !busy
            composerInput?.hint = if (canSendInActiveThread) {
                "Nhập tin nhắn…"
            } else {
                "Hội thoại chỉ xem — không thể gửi tin."
            }
        }
        if (!inThread) {
            replyEditBanner?.visibility = View.GONE
        } else {
            updateReplyEditBanner()
        }

        if (!inThread) {
            rebuildModeTabs()
            if (popupMode == PopupMode.CONVERSATIONS) rebuildConvFilters()
        }

        when (popupMode) {
            PopupMode.CONVERSATIONS -> {
                if (fetch) loadConversations() else renderConversationsList()
            }

            PopupMode.RECIPIENTS -> {
                if (fetch) {
                    loadRecipients(searchInputView?.text?.toString()?.trim().orEmpty())
                } else {
                    renderRecipientsList()
                }
            }

            PopupMode.THREAD -> {
                if (fetch && activeConversationId.isNotEmpty() && activeConversationId != "0") {
                    loadThreadMessages(activeConversationId)
                } else {
                    renderThreadMessages()
                }
            }
        }
    }

    private fun rebuildModeTabs() {
        val bar = modeTabsBar ?: return
        bar.removeAllViews()
        bar.addView(
            makeChip(
                label = "Hội thoại & Nhóm",
                selected = popupMode == PopupMode.CONVERSATIONS,
                weight = 1f,
            ) {
                popupMode = PopupMode.CONVERSATIONS
                renderCurrentMode(fetch = conversations.isEmpty())
            },
        )
        bar.addView(View(this).apply { layoutParams = LinearLayout.LayoutParams(dp(8), 1) })
        bar.addView(
            makeChip(
                label = "+ Nhắn người mới",
                selected = popupMode == PopupMode.RECIPIENTS,
                weight = 1f,
            ) {
                popupMode = PopupMode.RECIPIENTS
                renderCurrentMode(fetch = recipients.isEmpty())
            },
        )
    }

    private fun rebuildConvFilters() {
        val bar = filterBar ?: return
        bar.removeAllViews()
        val entries = listOf("ALL" to "Tất cả", "GROUP" to "Nhóm đồ án", "DIRECT" to "Cá nhân")
        for ((index, pair) in entries.withIndex()) {
            if (index > 0) {
                bar.addView(View(this).apply { layoutParams = LinearLayout.LayoutParams(dp(6), 1) })
            }
            bar.addView(
                makeChip(
                    label = pair.second,
                    selected = convFilter == pair.first,
                    weight = 0f,
                ) {
                    convFilter = pair.first
                    rebuildConvFilters()
                    renderConversationsList()
                },
            )
        }
    }

    private fun makeChip(
        label: String,
        selected: Boolean,
        weight: Float,
        onClick: () -> Unit,
    ): TextView = TextView(this).apply {
        text = label
        textSize = 12f
        typeface = if (selected) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        gravity = Gravity.CENTER
        setTextColor(if (selected) Color.WHITE else Color.parseColor("#334155"))
        setPadding(dp(11), dp(7), dp(11), dp(7))
        background = GradientDrawable().apply {
            cornerRadius = dp(99).toFloat()
            setColor(if (selected) Color.parseColor("#0066B3") else Color.WHITE)
            setStroke(dp(1), if (selected) Color.parseColor("#0066B3") else Color.parseColor("#CBD5E1"))
        }
        layoutParams = if (weight > 0f) {
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, weight)
        } else {
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
        }
        setOnClickListener { onClick() }
    }

    private fun setStatus(message: String?, isError: Boolean = false) {
        val tv = statusBannerView ?: return
        if (message.isNullOrBlank()) {
            tv.visibility = View.GONE
            return
        }
        tv.text = message
        tv.setTextColor(if (isError) Color.parseColor("#BE2638") else Color.parseColor("#0066B3"))
        tv.setBackgroundColor(if (isError) Color.parseColor("#FEF2F2") else Color.parseColor("#EFF6FF"))
        tv.visibility = View.VISIBLE
    }

    private fun clearReplyAndEdit() {
        replyToMsg = null
        editingMsg = null
        composerSendBtn?.text = "Gửi"
    }

    private fun updateReplyEditBanner() {
        val banner = replyEditBanner ?: return
        val tv = replyEditBannerText ?: return
        val edit = editingMsg
        val reply = replyToMsg
        when {
            edit != null -> {
                tv.text = "Đang sửa tin nhắn: ${edit.body}"
                composerSendBtn?.text = "Lưu"
                banner.visibility = View.VISIBLE
            }

            reply != null -> {
                tv.text = "Trả lời ${reply.senderName}: ${reply.body}"
                composerSendBtn?.text = "Gửi"
                banner.visibility = View.VISIBLE
            }

            else -> {
                composerSendBtn?.text = "Gửi"
                banner.visibility = View.GONE
            }
        }
    }

    // --- Network helpers ---
    private fun friendlyError(code: Int, fallback: String): String = when (code) {
        401 -> "Phiên đăng nhập đã hết hạn. Mở AI-PMS để đăng nhập lại."
        403 -> "Bạn không có quyền thực hiện thao tác này."
        400, 422 -> "Nội dung không hợp lệ hoặc vượt giới hạn ký tự."
        409 -> "Dữ liệu vừa thay đổi. Bấm ↻ để làm mới."
        429 -> "Bạn gửi quá nhanh. Vui lòng thử lại sau ít giây."
        -1 -> "Mất kết nối mạng. Vui lòng kiểm tra Wi-Fi hoặc 4G."
        else -> fallback
    }

    private fun apiRequest(
        method: String,
        path: String,
        jsonBody: String? = null,
    ): Pair<Int, String?> {
        val baseUrl = AipmsNotificationPrefs.getApiBaseUrl(this) ?: return Pair(-1, null)
        val token = AipmsNotificationPrefs.getAccessToken(this) ?: return Pair(-1, null)
        var conn: HttpURLConnection? = null
        return try {
            val url = URL("$baseUrl$path")
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = method
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("Authorization", "Bearer $token")
                setRequestProperty("Accept", "application/json")
                if (jsonBody != null) {
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                }
            }
            if (jsonBody != null) {
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(jsonBody)
                    writer.flush()
                }
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.let { s ->
                BufferedReader(InputStreamReader(s, Charsets.UTF_8)).use { it.readText() }
            }
            Pair(code, body)
        } catch (_: Throwable) {
            Pair(-1, null)
        } finally {
            conn?.disconnect()
        }
    }

    private fun loadConversations() {
        setStatus("Đang tải danh sách hội thoại…")
        networkExecutor.execute {
            val (code, raw) = apiRequest("GET", "/api/v1/chat/conversations?pageSize=30")
            val parsed = mutableListOf<ConvItem>()
            if (code == 200 && !raw.isNullOrBlank()) {
                try {
                    val items = JSONObject(raw).optJSONArray("items") ?: JSONArray()
                    for (i in 0 until items.length()) {
                        val obj = items.optJSONObject(i) ?: continue
                        val id = obj.optString("id", "").trim()
                        if (id.isEmpty()) continue
                        val kind = obj.optString("kind", "PROJECT").uppercase()
                        val title = obj.optString("title", "Trò chuyện")
                        val unread = obj.optInt("unreadCount", 0)
                        val last = obj.optJSONObject("lastMessage")
                        val preview = if (last != null) {
                            val who = last.optString("senderName", "")
                            val b = last.optString("body", "").ifBlank { "Tệp đính kèm" }
                            if (who.isNotBlank()) "$who: $b" else b
                        } else {
                            "Chưa có tin nhắn"
                        }
                        parsed.add(ConvItem(id, kind, title, unread, preview))
                    }
                } catch (_: Throwable) {
                }
            }
            mainHandler.post {
                if (!popupExpanded) return@post
                if (code == 200) {
                    conversations = parsed
                    setStatus(null)
                } else {
                    setStatus(friendlyError(code, "Không tải được hội thoại. Bấm ↻ để thử lại."), isError = true)
                }
                if (popupMode == PopupMode.CONVERSATIONS) renderConversationsList()
            }
        }
    }

    private fun loadRecipients(query: String) {
        setStatus("Đang tải danh sách thành viên…")
        val encoded = if (query.isNotEmpty()) {
            "&search=${URLEncoder.encode(query, "UTF-8")}"
        } else {
            ""
        }
        networkExecutor.execute {
            val (code, raw) = apiRequest("GET", "/api/v1/chat/recipients?pageSize=30$encoded")
            val parsed = mutableListOf<PersonItem>()
            if (code == 200 && !raw.isNullOrBlank()) {
                try {
                    val items = JSONObject(raw).optJSONArray("items") ?: JSONArray()
                    for (i in 0 until items.length()) {
                        val obj = items.optJSONObject(i) ?: continue
                        val uid = obj.optString("userId", obj.optString("id", "")).trim()
                        if (uid.isEmpty()) continue
                        val name = obj.optString("fullName", obj.optString("name", "Thành viên"))
                        val email = obj.optString("email", "")
                        val role = obj.optString("role", obj.optString("roleLabel", ""))
                        val sub = listOf(role, email).filter { it.isNotBlank() }.joinToString(" · ")
                        parsed.add(PersonItem(uid, name, sub))
                    }
                } catch (_: Throwable) {
                }
            }
            mainHandler.post {
                if (!popupExpanded) return@post
                if (code == 200) {
                    recipients = parsed
                    setStatus(null)
                } else {
                    setStatus(friendlyError(code, "Chưa tải được danh sách người nhận."), isError = true)
                }
                if (popupMode == PopupMode.RECIPIENTS) renderRecipientsList()
            }
        }
    }

    private fun openDirectWithPerson(person: PersonItem) {
        if (busy) return
        busy = true
        setStatus("Đang mở trò chuyện với ${person.fullName}…")
        val payload = JSONObject().put("recipientUserId", person.userId).toString()
        networkExecutor.execute {
            val (code, raw) = apiRequest("POST", "/api/v1/chat/conversations/direct", payload)
            var convId = ""
            var title = person.fullName
            if (code in 200..299 && !raw.isNullOrBlank()) {
                try {
                    val obj = JSONObject(raw)
                    convId = obj.optString("id", "").trim()
                    title = obj.optString("title", person.fullName).ifBlank { person.fullName }
                } catch (_: Throwable) {
                }
            }
            mainHandler.post {
                busy = false
                if (!popupExpanded) return@post
                if (convId.isNotEmpty()) {
                    activeConversationId = convId
                    activeConversationTitle = title
                    clearReplyAndEdit()
                    selectedMsgForActions = null
                    popupMode = PopupMode.THREAD
                    setStatus(null)
                    renderCurrentMode(fetch = true)
                } else {
                    setStatus(friendlyError(code, "Không thể mở cuộc trò chuyện với ${person.fullName}."), isError = true)
                }
            }
        }
    }

    private fun loadThreadMessages(convId: String) {
        setStatus("Đang tải tin nhắn…")
        val selfId = AipmsNotificationPrefs.getUserId(this).toString()
        networkExecutor.execute {
            val (code, raw) = apiRequest("GET", "/api/v1/chat/conversations/$convId/messages?pageSize=30")
            val parsed = mutableListOf<MsgItem>()
            var latestId = ""
            var parsedCanSend = true
            if (code == 200 && !raw.isNullOrBlank()) {
                try {
                    val rootObj = JSONObject(raw)
                    if (rootObj.has("canSend")) {
                        parsedCanSend = rootObj.optBoolean("canSend", true)
                    }
                    val items = rootObj.optJSONArray("items") ?: JSONArray()
                    for (i in 0 until items.length()) {
                        val obj = items.optJSONObject(i) ?: continue
                        val id = obj.optString("id", "").trim()
                        if (id.isEmpty()) continue
                        latestId = id
                        val senderId = obj.optString("senderId", "").trim()
                        val senderName = obj.optString("senderName", "Thành viên")
                        val recalled = !obj.isNull("recalledAt") && obj.optString("recalledAt", "").isNotBlank()
                        val edited = !obj.isNull("editedAt") && obj.optString("editedAt", "").isNotBlank()
                        val body = if (recalled) {
                            "Tin nhắn đã được thu hồi."
                        } else {
                            obj.optString("body", "")
                        }
                        val replyObj = obj.optJSONObject("reply")
                        val replyBody = replyObj?.optString("body", "")?.takeIf { it.isNotBlank() }

                        val attArr = obj.optJSONArray("attachments")
                        val attNames = mutableListOf<String>()
                        if (attArr != null) {
                            for (a in 0 until attArr.length()) {
                                val fn = attArr.optJSONObject(a)?.optString("fileName", "").orEmpty()
                                if (fn.isNotBlank()) attNames.add("📎 $fn")
                            }
                        }

                        val reactArr = obj.optJSONArray("reactions")
                        val reactParts = mutableListOf<String>()
                        val mineSet = mutableSetOf<String>()
                        if (reactArr != null) {
                            for (r in 0 until reactArr.length()) {
                                val ro = reactArr.optJSONObject(r) ?: continue
                                val emoji = ro.optString("emoji", "")
                                val cnt = ro.optInt("count", 1)
                                if (emoji.isNotBlank()) {
                                    reactParts.add("$emoji $cnt")
                                    if (ro.optBoolean("reactedByMe", false)) {
                                        mineSet.add(emoji)
                                    }
                                }
                            }
                        }

                        val isOwn = senderId == selfId
                        val canEdit = if (obj.has("canEdit")) obj.optBoolean("canEdit", false) else (isOwn && !recalled)
                        val canRecall = if (obj.has("canRecall")) obj.optBoolean("canRecall", false) else (isOwn && !recalled)
                        parsed.add(
                            MsgItem(
                                id = id,
                                senderId = senderId,
                                senderName = senderName,
                                body = body,
                                isOwn = isOwn,
                                canEdit = canEdit,
                                canRecall = canRecall,
                                recalled = recalled,
                                edited = edited,
                                replyBody = replyBody,
                                attachmentsSummary = attNames.takeIf { it.isNotEmpty() }?.joinToString("\n"),
                                reactionsSummary = reactParts.takeIf { it.isNotEmpty() }?.joinToString("  "),
                                myReactions = mineSet,
                                concurrencyToken = obj.optString("concurrencyToken", ""),
                            ),
                        )
                    }
                    // Mark latest message read in background
                    if (latestId.isNotEmpty()) {
                        apiRequest(
                            "PUT",
                            "/api/v1/chat/conversations/$convId/read",
                            JSONObject().put("messageId", latestId).toString(),
                        )
                    }
                } catch (_: Throwable) {
                }
            }
            mainHandler.post {
                if (!popupExpanded) return@post
                if (code == 200) {
                    messages = parsed
                    canSendInActiveThread = parsedCanSend
                    composerInput?.isEnabled = parsedCanSend
                    composerSendBtn?.isEnabled = parsedCanSend && !busy
                    composerInput?.hint = if (parsedCanSend) {
                        "Nhập tin nhắn…"
                    } else {
                        "Hội thoại chỉ xem — không thể gửi tin."
                    }
                    setStatus(null)
                } else {
                    setStatus(friendlyError(code, "Chưa tải được tin nhắn. Bấm ↻ để thử lại."), isError = true)
                }
                if (popupMode == PopupMode.THREAD) renderThreadMessages()
            }
        }
    }

    private fun submitComposer() {
        if (busy) return
        if (!canSendInActiveThread && editingMsg == null) {
            setStatus("Bạn không có quyền gửi tin nhắn trong hội thoại này.", isError = true)
            return
        }
        val input = composerInput ?: return
        val text = input.text?.toString()?.trim().orEmpty()
        if (text.isEmpty()) return
        if (text.length > 4000) {
            setStatus("Tin nhắn không vượt quá 4.000 ký tự.", isError = true)
            return
        }

        val convId = activeConversationId
        if (convId.isEmpty() || convId == "0") {
            setStatus("Hãy chọn một người hoặc nhóm để gửi tin nhắn.", isError = true)
            return
        }

        val editTarget = editingMsg
        val replyTarget = replyToMsg
        busy = true
        composerSendBtn?.isEnabled = false
        setStatus(if (editTarget != null) "Đang lưu chỉnh sửa…" else "Đang gửi…")

        networkExecutor.execute {
            val (code, _) = if (editTarget != null) {
                val payload = JSONObject()
                    .put("body", text)
                    .put("concurrencyToken", editTarget.concurrencyToken)
                    .toString()
                apiRequest("PATCH", "/api/v1/chat/conversations/$convId/messages/${editTarget.id}", payload)
            } else {
                val payload = JSONObject()
                    .put("body", text)
                    .put("clientMessageId", UUID.randomUUID().toString())
                if (replyTarget != null) {
                    payload.put("replyToMessageId", replyTarget.id)
                }
                apiRequest("POST", "/api/v1/chat/conversations/$convId/messages", payload.toString())
            }
            mainHandler.post {
                busy = false
                composerSendBtn?.isEnabled = true
                if (!popupExpanded) return@post
                if (code in 200..299) {
                    composerInput?.setText("")
                    clearReplyAndEdit()
                    selectedMsgForActions = null
                    updateReplyEditBanner()
                    loadThreadMessages(convId)
                } else {
                    setStatus(friendlyError(code, "Chưa gửi được tin nhắn lúc này. Hãy thử lại."), isError = true)
                }
            }
        }
    }

    private fun toggleReaction(msg: MsgItem, emoji: String) {
        if (busy || activeConversationId.isEmpty()) return
        busy = true
        val convId = activeConversationId
        val alreadyMine = msg.myReactions.contains(emoji)
        networkExecutor.execute {
            val (code, _) = if (alreadyMine) {
                val enc = URLEncoder.encode(emoji, "UTF-8")
                apiRequest("DELETE", "/api/v1/chat/conversations/$convId/messages/${msg.id}/reactions?emoji=$enc")
            } else {
                apiRequest(
                    "PUT",
                    "/api/v1/chat/conversations/$convId/messages/${msg.id}/reactions",
                    JSONObject().put("emoji", emoji).toString(),
                )
            }
            mainHandler.post {
                busy = false
                if (!popupExpanded) return@post
                selectedMsgForActions = null
                if (code in 200..299) {
                    loadThreadMessages(convId)
                } else {
                    setStatus(friendlyError(code, "Chưa thả biểu cảm được lúc này."), isError = true)
                }
            }
        }
    }

    private fun recallMessage(msg: MsgItem) {
        if (busy || activeConversationId.isEmpty()) return
        busy = true
        val convId = activeConversationId
        setStatus("Đang thu hồi tin nhắn…")
        networkExecutor.execute {
            val payload = JSONObject().put("concurrencyToken", msg.concurrencyToken).toString()
            val (code, _) = apiRequest(
                "POST",
                "/api/v1/chat/conversations/$convId/messages/${msg.id}/recall",
                payload,
            )
            mainHandler.post {
                busy = false
                if (!popupExpanded) return@post
                selectedMsgForActions = null
                pendingRecallMsgId = null
                if (code in 200..299) {
                    loadThreadMessages(convId)
                } else {
                    setStatus(friendlyError(code, "Không thể thu hồi tin nhắn này."), isError = true)
                }
            }
        }
    }

    // --- UI Renderers ---
    private fun renderConversationsList() {
        val container = contentContainer ?: return
        container.removeAllViews()

        val filtered = conversations.filter { c ->
            when (convFilter) {
                "GROUP" -> c.kind != "DIRECT"
                "DIRECT" -> c.kind == "DIRECT"
                else -> true
            }
        }

        if (filtered.isEmpty()) {
            container.addView(makeEmptyText("Chưa có hội thoại phù hợp.\nChọn \"+ Nhắn người mới\" để bắt đầu nhắn tin."))
            return
        }

        for (conv in filtered) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(12), dp(10), dp(12), dp(10))
                background = GradientDrawable().apply {
                    cornerRadius = dp(12).toFloat()
                    setColor(Color.WHITE)
                    setStroke(dp(1), if (conv.unreadCount > 0) Color.parseColor("#93C5FD") else Color.parseColor("#E2E8F0"))
                }
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                )
                lp.bottomMargin = dp(8)
                layoutParams = lp
                setOnClickListener {
                    activeConversationId = conv.id
                    activeConversationTitle = conv.title
                    clearReplyAndEdit()
                    selectedMsgForActions = null
                    popupMode = PopupMode.THREAD
                    renderCurrentMode(fetch = true)
                }
            }

            val isDirect = conv.kind == "DIRECT"
            val avatar = TextView(this).apply {
                text = if (isDirect) "👤" else "👥"
                textSize = 15f
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (isDirect) Color.parseColor("#EFF6FF") else Color.parseColor("#ECFDF5"))
                }
                layoutParams = LinearLayout.LayoutParams(dp(38), dp(38))
            }

            val info = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                lp.marginStart = dp(10)
                layoutParams = lp
            }
            val titleRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
            }
            val titleTv = TextView(this).apply {
                text = conv.title
                textSize = 13.5f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.parseColor("#0F172A"))
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            }
            val typePill = TextView(this).apply {
                text = if (isDirect) "Cá nhân" else "Nhóm"
                textSize = 10.5f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(if (isDirect) Color.parseColor("#0066B3") else Color.parseColor("#0B7B52"))
                setPadding(dp(6), dp(2), dp(6), dp(2))
                background = GradientDrawable().apply {
                    cornerRadius = dp(99).toFloat()
                    setColor(if (isDirect) Color.parseColor("#EFF6FF") else Color.parseColor("#ECFDF5"))
                }
            }
            titleRow.addView(titleTv)
            titleRow.addView(typePill)

            val prevTv = TextView(this).apply {
                text = conv.lastPreview
                textSize = 12f
                setTextColor(Color.parseColor("#64748B"))
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            }
            info.addView(titleRow)
            info.addView(prevTv)

            row.addView(avatar)
            row.addView(info)

            if (conv.unreadCount > 0) {
                val unreadBadge = TextView(this).apply {
                    text = if (conv.unreadCount > 99) "99+" else conv.unreadCount.toString()
                    textSize = 11f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(Color.WHITE)
                    gravity = Gravity.CENTER
                    setPadding(dp(6), dp(2), dp(6), dp(2))
                    background = GradientDrawable().apply {
                        cornerRadius = dp(99).toFloat()
                        setColor(Color.parseColor("#BE2638"))
                    }
                    val lp = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                    )
                    lp.marginStart = dp(6)
                    layoutParams = lp
                }
                row.addView(unreadBadge)
            }

            container.addView(row)
        }
    }

    private fun renderRecipientsList() {
        val container = contentContainer ?: return
        container.removeAllViews()

        if (recipients.isEmpty()) {
            container.addView(makeEmptyText("Không tìm thấy người nhận phù hợp."))
            return
        }

        for (person in recipients) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(12), dp(10), dp(12), dp(10))
                background = GradientDrawable().apply {
                    cornerRadius = dp(12).toFloat()
                    setColor(Color.WHITE)
                    setStroke(dp(1), Color.parseColor("#E2E8F0"))
                }
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                )
                lp.bottomMargin = dp(8)
                layoutParams = lp
                setOnClickListener { openDirectWithPerson(person) }
            }

            val initials = person.fullName.trim().split(Regex("\\s+"))
                .takeLast(2).mapNotNull { it.firstOrNull()?.uppercaseChar() }.joinToString("")
                .ifEmpty { "TV" }
            val avatar = TextView(this).apply {
                text = initials
                textSize = 12.5f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.parseColor("#0066B3"))
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor("#EFF6FF"))
                }
                layoutParams = LinearLayout.LayoutParams(dp(36), dp(36))
            }

            val info = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                lp.marginStart = dp(10)
                layoutParams = lp
            }
            info.addView(
                TextView(this).apply {
                    text = person.fullName
                    textSize = 13.5f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(Color.parseColor("#0F172A"))
                    maxLines = 1
                    ellipsize = TextUtils.TruncateAt.END
                },
            )
            if (person.subtitle.isNotBlank()) {
                info.addView(
                    TextView(this).apply {
                        text = person.subtitle
                        textSize = 11.5f
                        setTextColor(Color.parseColor("#64748B"))
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                    },
                )
            }

            val actionTv = TextView(this).apply {
                text = "Nhắn"
                textSize = 12f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.parseColor("#0066B3"))
                setPadding(dp(10), dp(5), dp(10), dp(5))
                background = GradientDrawable().apply {
                    cornerRadius = dp(8).toFloat()
                    setColor(Color.parseColor("#EFF6FF"))
                }
            }

            row.addView(avatar)
            row.addView(info)
            row.addView(actionTv)
            container.addView(row)
        }
    }

    private fun renderThreadMessages() {
        val container = contentContainer ?: return
        container.removeAllViews()

        if (messages.isEmpty()) {
            val hintText = if (activeLastMessage.isNotBlank() && activeConversationId == "0") {
                activeLastMessage
            } else {
                "Chưa có tin nhắn nào. Hãy nhập tin nhắn bên dưới hoặc chạm ← để chọn nhóm/người khác."
            }
            container.addView(makeEmptyText(hintText))
            return
        }

        for (msg in messages) {
            val wrapper = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = if (msg.isOwn) Gravity.END else Gravity.START
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                )
                lp.bottomMargin = dp(8)
                layoutParams = lp
            }

            if (!msg.isOwn) {
                wrapper.addView(
                    TextView(this).apply {
                        text = msg.senderName
                        textSize = 11f
                        typeface = Typeface.DEFAULT_BOLD
                        setTextColor(Color.parseColor("#64748B"))
                        setPadding(dp(4), 0, dp(4), dp(2))
                    },
                )
            }

            val bubbleBox = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(11), dp(8), dp(11), dp(8))
                background = GradientDrawable().apply {
                    cornerRadius = dp(14).toFloat()
                    setColor(if (msg.isOwn) Color.parseColor("#E3F2FD") else Color.WHITE)
                    setStroke(
                        dp(1),
                        if (selectedMsgForActions?.id == msg.id) {
                            Color.parseColor("#0066B3")
                        } else if (msg.isOwn) {
                            Color.parseColor("#93C5FD")
                        } else {
                            Color.parseColor("#E2E8F0")
                        },
                    )
                }
                if (!msg.recalled) {
                    setOnClickListener {
                        selectedMsgForActions = if (selectedMsgForActions?.id == msg.id) null else msg
                        pendingRecallMsgId = null
                        renderThreadMessages()
                    }
                }
            }

            if (!msg.replyBody.isNullOrBlank()) {
                bubbleBox.addView(
                    TextView(this).apply {
                        text = "↳ ${msg.replyBody}"
                        textSize = 11.5f
                        setTextColor(Color.parseColor("#475569"))
                        maxLines = 2
                        ellipsize = TextUtils.TruncateAt.END
                        setPadding(dp(6), dp(3), dp(6), dp(4))
                        background = GradientDrawable().apply {
                            cornerRadius = dp(8).toFloat()
                            setColor(Color.parseColor("#F1F5F9"))
                        }
                    },
                )
            }

            if (msg.body.isNotBlank()) {
                bubbleBox.addView(
                    TextView(this).apply {
                        text = if (msg.edited && !msg.recalled) "${msg.body}  (đã sửa)" else msg.body
                        textSize = 13.5f
                        setTextColor(
                            if (msg.recalled) Color.parseColor("#64748B") else Color.parseColor("#0F172A"),
                        )
                        if (msg.recalled) setTypeface(null, Typeface.ITALIC)
                    },
                )
            }

            if (!msg.attachmentsSummary.isNullOrBlank() && !msg.recalled) {
                bubbleBox.addView(
                    TextView(this).apply {
                        text = msg.attachmentsSummary
                        textSize = 12f
                        setTextColor(Color.parseColor("#0066B3"))
                        setPadding(0, dp(4), 0, 0)
                    },
                )
            }

            if (!msg.reactionsSummary.isNullOrBlank() && !msg.recalled) {
                bubbleBox.addView(
                    TextView(this).apply {
                        text = msg.reactionsSummary
                        textSize = 11.5f
                        setTextColor(Color.parseColor("#334155"))
                        setPadding(0, dp(4), 0, 0)
                    },
                )
            }

            wrapper.addView(bubbleBox)

            // Inline message action toolbar (Reply / Emoji / Edit / Recall) when tapped!
            if (selectedMsgForActions?.id == msg.id && !msg.recalled) {
                val actionScroll = HorizontalScrollView(this).apply {
                    isHorizontalScrollBarEnabled = false
                    val lp = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                    )
                    lp.topMargin = dp(4)
                    layoutParams = lp
                }
                val actionRow = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(6), dp(4), dp(6), dp(4))
                    background = GradientDrawable().apply {
                        cornerRadius = dp(10).toFloat()
                        setColor(Color.WHITE)
                        setStroke(dp(1), Color.parseColor("#CBD5E1"))
                    }
                }
                for (emoji in listOf("👍", "❤️", "😂", "😮", "😢", "🙏")) {
                    actionRow.addView(
                        TextView(this).apply {
                            text = emoji
                            textSize = 15f
                            setPadding(dp(6), dp(3), dp(6), dp(3))
                            setOnClickListener { toggleReaction(msg, emoji) }
                        },
                    )
                }
                if (canSendInActiveThread) {
                    actionRow.addView(
                        makeInlineActionBtn("Trả lời", "#0066B3") {
                            editingMsg = null
                            replyToMsg = msg
                            selectedMsgForActions = null
                            pendingRecallMsgId = null
                            updateReplyEditBanner()
                            renderThreadMessages()
                        },
                    )
                }
                if (msg.canEdit) {
                    actionRow.addView(
                        makeInlineActionBtn("Sửa", "#0B7B52") {
                            replyToMsg = null
                            editingMsg = msg
                            composerInput?.setText(msg.body)
                            composerInput?.setSelection(msg.body.length)
                            selectedMsgForActions = null
                            pendingRecallMsgId = null
                            updateReplyEditBanner()
                            renderThreadMessages()
                        },
                    )
                }
                if (msg.canRecall) {
                    val confirming = pendingRecallMsgId == msg.id
                    actionRow.addView(
                        makeInlineActionBtn(
                            if (confirming) "Xác nhận thu hồi?" else "Thu hồi",
                            "#BE2638",
                        ) {
                            if (pendingRecallMsgId == msg.id) {
                                pendingRecallMsgId = null
                                recallMessage(msg)
                            } else {
                                pendingRecallMsgId = msg.id
                                renderThreadMessages()
                            }
                        },
                    )
                }
                actionScroll.addView(actionRow)
                wrapper.addView(actionScroll)
            }

            container.addView(wrapper)
        }

        if (selectedMsgForActions == null) {
            contentScrollView?.post {
                contentScrollView?.fullScroll(View.FOCUS_DOWN)
            }
        }
    }

    private fun makeInlineActionBtn(label: String, colorHex: String, onClick: () -> Unit): TextView =
        TextView(this).apply {
            text = label
            textSize = 11.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.parseColor(colorHex))
            setPadding(dp(8), dp(4), dp(8), dp(4))
            setOnClickListener { onClick() }
        }

    private fun makeEmptyText(message: String): TextView = TextView(this).apply {
        text = message
        textSize = 13f
        gravity = Gravity.CENTER
        setTextColor(Color.parseColor("#64748B"))
        setPadding(dp(16), dp(36), dp(16), dp(36))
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
        headerBackBtn = null
        headerTitleView = null
        headerRefreshBtn = null
        headerOpenAppBtn = null
        modeTabsBar = null
        filterBar = null
        searchBarRow = null
        searchInputView = null
        contentScrollView = null
        contentContainer = null
        statusBannerView = null
        replyEditBanner = null
        replyEditBannerText = null
        composerRow = null
        composerInput = null
        composerSendBtn = null
        popupExpanded = false
        selectedMsgForActions = null
        pendingRecallMsgId = null
        clearReplyAndEdit()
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
