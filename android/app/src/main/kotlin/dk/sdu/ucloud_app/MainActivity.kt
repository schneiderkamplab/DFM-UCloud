package dk.sdu.ucloud_app

import android.app.Dialog
import android.content.Intent
import android.net.Uri
import android.view.WindowManager
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.webkit.CookieManagerCompat
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class MainActivity : FlutterFragmentActivity() {
    private var pending: MethodChannel.Result? = null
    private var dialog: Dialog? = null
    private var web: WebView? = null
    private var profile: String? = null
    private var browserState: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ucloud/ssh")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                    require(uri.scheme == "ssh" && !uri.host.isNullOrEmpty())
                    val app = when (call.argument<String>("app")) {
                        "termius" -> "com.server.auditor.ssh.client"
                        "connectBot" -> "org.connectbot"
                        else -> error("Unknown SSH app")
                    }
                    val intent = Intent(Intent.ACTION_VIEW, uri).setPackage(app)
                    if (intent.resolveActivity(packageManager) != null) {
                        startActivity(intent)
                        result.success(true)
                    } else {
                        // Some releases can only be opened at their home screen.
                        startActivity(requireNotNull(packageManager.getLaunchIntentForPackage(app)))
                        result.success(false)
                    }
                } catch (_: Exception) {
                    result.error("unavailable", "Cannot open SSH app", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ucloud/login")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cancel" -> { finishLogin(null); result.success(null) }
                    "raise" -> result.success(null)
                    "start", "browser" -> {
                        if (pending != null) {
                            result.error("busy", "Already signing in", null)
                            return@setMethodCallHandler
                        }
                        pending = result
                        try {
                            if (call.method == "start") showLogin()
                            else {
                                val uri = Uri.parse(call.arguments as String)
                                require(uri.scheme == "https" && uri.host == "cloud.sdu.dk")
                                browserState = requireNotNull(uri.getQueryParameter("state"))
                                startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                            }
                        } catch (_: Exception) { finishLogin(null, true) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val state = browserState ?: return
        val uri = intent.data ?: return
        if (uri.scheme == "dk.sdu.ucloudapp" && uri.isHierarchical &&
            uri.path == "/oauth2redirect" && uri.getQueryParameter("state") == state) {
            finishLogin(uri.toString())
        }
    }

    private fun showLogin() {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE) ||
            !WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)) {
            finishLogin(null, true)
            return
        }
        val store = ProfileStore.getInstance()
        store.allProfileNames.filter { it.startsWith("ucloud-login-") }
            .forEach { runCatching { store.deleteProfile(it) } }
        val name = "ucloud-login-" + UUID.randomUUID()
        profile = name
        val view = WebView(this)
        web = view
        WebViewCompat.setProfile(view, name)
        val cookies = WebViewCompat.getProfile(view).cookieManager
        val page = Dialog(this, android.R.style.Theme_Material_Light_NoActionBar)
        dialog = page
        page.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val layout = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val toolbar = LinearLayout(this)
        val origin = TextView(this).apply { text = "cloud.sdu.dk" }
        toolbar.addView(Button(this).apply {
            text = "Cancel"
            setOnClickListener { finishLogin(null) }
        })
        toolbar.addView(origin, LinearLayout.LayoutParams(0, -2, 1f))
        toolbar.addView(Button(this).apply {
            text = "Back"
            setOnClickListener { if (view.canGoBack()) view.goBack() }
        })
        layout.addView(toolbar)
        layout.addView(view, LinearLayout.LayoutParams(-1, 0, 1f))
        page.setContentView(layout)
        page.setOnCancelListener { finishLogin(null) }
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(v: WebView, request: WebResourceRequest) =
                request.url.scheme != "https"
            override fun onPageStarted(v: WebView, url: String, icon: android.graphics.Bitmap?) {
                origin.text = Uri.parse(url).host
            }
        }
        page.show()
        view.loadUrl("https://cloud.sdu.dk/")
        view.postDelayed(object : Runnable {
            override fun run() {
                if (web !== view) return
                try {
                    val headers = CookieManagerCompat.getCookieInfo(cookies, "https://cloud.sdu.dk/auth/refresh")
                    for (header in headers) {
                        val parts = header.split(';').map { it.trim() }
                        val flags = parts.drop(1).map { it.lowercase() }
                        val domain = flags.find { it.startsWith("domain=") }?.substringAfter('=')?.trimStart('.')
                        if (!parts.first().startsWith("refreshToken=") || "secure" !in flags ||
                            "httponly" !in flags || (domain != null && domain != "cloud.sdu.dk")) continue
                        val value = parts.first().substringAfter('=')
                        if (value.isNotEmpty()) { finishLogin(value); return }
                    }
                    view.postDelayed(this, 500)
                } catch (_: Exception) { finishLogin(null, true) }
            }
        }, 500)
    }

    private fun finishLogin(value: String?, failed: Boolean = false) {
        val result = pending ?: return
        pending = null
        browserState = null
        dialog?.dismiss()
        dialog = null
        web?.let {
            web = null
            it.stopLoading()
            (it.parent as? android.view.ViewGroup)?.removeView(it)
            it.destroy()
        }
        profile?.let { runCatching { ProfileStore.getInstance().deleteProfile(it) } }
        profile = null
        if (failed) result.error("runtime", "WebView unavailable", null) else result.success(value)
    }

    override fun onDestroy() {
        finishLogin(null)
        super.onDestroy()
    }
}
