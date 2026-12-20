package vn.edu.aipms.ai_pms_mobile

import android.app.Activity
import android.app.Dialog
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

// Keep the descriptor private. WebView only sees the rendered page, never a token or a file URL.
internal fun showPdf(activity: Activity, bytes: ByteArray, initial: Int, result: MethodChannel.Result) {
    val worker = Executors.newSingleThreadExecutor()
    worker.execute {
        val renderer = try {
            val file = File.createTempFile("preview", ".pdf", activity.cacheDir)
            try {
                file.writeBytes(bytes)
                val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                try { PdfRenderer(fd) } catch (e: Exception) { fd.close(); throw e }
            } finally { file.delete() }
        } catch (e: Exception) {
            activity.runOnUiThread { result.error("pdf", "Cannot read PDF", null) }
            worker.shutdown()
            return@execute
        }
        activity.runOnUiThread {
            if (activity.isFinishing || activity.isDestroyed || renderer.pageCount < 1) {
                renderer.close()
                worker.shutdown()
                result.error("pdf", "Preview unavailable", null)
                return@runOnUiThread
            }
            val dialog = Dialog(activity, android.R.style.Theme_Material_NoActionBar)
            val layout = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
            val bar = LinearLayout(activity)
            val browser = WebView(activity).apply {
                settings.allowFileAccess = false
                settings.allowContentAccess = false
                settings.blockNetworkLoads = true
                settings.builtInZoomControls = true
                settings.displayZoomControls = false
                setBackgroundColor(Color.DKGRAY)
            }
            val prev = Button(activity).apply { text = "‹" }
            val next = Button(activity).apply { text = "›" }
            val count = TextView(activity).apply { setTextColor(Color.WHITE); gravity = android.view.Gravity.CENTER }
            val close = Button(activity).apply { text = "×"; setOnClickListener { dialog.dismiss() } }
            val touchSize = (52 * activity.resources.displayMetrics.density).toInt()
            val vietnamese = activity.resources.configuration.locales[0].language == "vi"
            prev.contentDescription = if (vietnamese) "Trang trước" else "Previous page"
            next.contentDescription = if (vietnamese) "Trang sau" else "Next page"
            close.contentDescription = activity.getString(android.R.string.cancel)
            for (control in listOf(prev, next, close)) {
                control.textSize = 24f
                control.setPadding(0, 0, 0, 0)
                control.layoutParams = LinearLayout.LayoutParams(touchSize, touchSize)
            }
            bar.addView(prev)
            bar.addView(count, LinearLayout.LayoutParams(0, MATCH_PARENT, 1f))
            bar.addView(next)
            bar.addView(close)
            layout.addView(bar)
            layout.addView(browser, MATCH_PARENT, MATCH_PARENT)
            var page = initial.coerceIn(1, renderer.pageCount)
            var closed = false
            fun render() {
                val target = page
                prev.isEnabled = page > 1
                next.isEnabled = page < renderer.pageCount
                count.text = "$page / ${renderer.pageCount}"
                worker.execute {
                    val image = runCatching {
                        renderer.openPage(target - 1).use { p ->
                            val scale = minOf(1800f / p.width, 2600f / p.height)
                            val bitmap = Bitmap.createBitmap(maxOf(1, (p.width * scale).toInt()),
                                maxOf(1, (p.height * scale).toInt()), Bitmap.Config.ARGB_8888)
                            try {
                                bitmap.eraseColor(Color.WHITE)
                                p.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                ByteArrayOutputStream().also {
                                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                                }.toByteArray()
                            } finally { bitmap.recycle() }
                        }
                    }.getOrNull()
                    activity.runOnUiThread update@{
                        if (closed || page != target) return@update
                        if (image == null) {
                            count.text = "!"
                            browser.loadUrl("about:blank")
                            return@update
                        }
                        browser.webViewClient = object : WebViewClient() {
                            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) =
                                WebResourceResponse("image/png", null, ByteArrayInputStream(image))
                        }
                        browser.loadDataWithBaseURL("https://preview.invalid/",
                            "<meta name=viewport content='width=device-width'><body style='margin:0'><img width='100%' src='page-$target.png'>",
                            "text/html", "UTF-8", null)
                    }
                }
            }
            prev.setOnClickListener { page--; render() }
            next.setOnClickListener { page++; render() }
            dialog.setContentView(layout)
            dialog.setOnDismissListener {
                closed = true
                browser.destroy()
                worker.execute { renderer.close() }
                worker.shutdown()
            }
            dialog.show()
            render()
            result.success(null)
        }
    }
}
