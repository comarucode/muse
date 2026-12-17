package dev.muse.muse

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/*
 * Sign-in to the user's own Yandex Music / Spotify / VK accounts (personal
 * build only). The password is typed into the provider's own page; the app
 * keeps just the resulting token. Same approach as RxPlaya.
 */

private const val YANDEX_LOGIN =
    "https://oauth.yandex.ru/authorize?response_type=token&client_id=23cabbbdc6cd418abb4b39c32c41195d"
// VK ID will not give a third-party app the audio permission; the implicit
// web flow of a client that holds it does, as the open-source players use.
private const val VK_LOGIN =
    "https://oauth.vk.com/authorize?client_id=2685278&scope=audio,offline" +
        "&redirect_uri=https%3A%2F%2Foauth.vk.com%2Fblank.html&display=mobile" +
        "&response_type=token&revoke=1"
private const val SPOTIFY_LOGIN =
    "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"
private const val DESKTOP_UA =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) " +
        "Chrome/141.0.0.0 Safari/537.36"

/** The device's Chrome user agent without the WebView markers. */
private fun browserUa(context: Context) =
    WebSettings.getDefaultUserAgent(context).replace("; wv", "").replace(Regex("Version/\\S+ "), "")

/**
 * Watches the Spotify web player's own API calls and picks up the access token
 * it uses.
 */
private class SpotifySniffer(private val done: (Map<String, String>) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private var bearer: String? = null
    private var client: String? = null
    private var sent = false

    @Synchronized
    fun see(request: WebResourceRequest) {
        val host = request.url.host ?: return
        if (host != "spotify.com" && !host.endsWith(".spotify.com")) return
        for ((name, value) in request.requestHeaders) {
            if (name.equals("authorization", true) && value.startsWith("Bearer ") && value.length > 40) {
                val first = bearer == null
                bearer = value.removePrefix("Bearer ")
                // Give the client token a moment to show up as well.
                if (first) main.postDelayed({ send() }, 2500)
            }
            if (name.equals("client-token", true)) client = value
        }
        if (bearer != null && client != null) main.post { send() }
    }

    private fun send() {
        val b = bearer ?: return
        if (sent) return
        sent = true
        done(mapOf("bearer" to b, "client" to (client ?: "")))
    }
}

class LoginActivity : Activity() {
    private var web: WebView? = null

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val provider = intent.getStringExtra("provider")
        val spotify = provider == "spotify"
        val vk = provider == "vk"
        val view = WebView(this)
        web = view
        view.settings.javaScriptEnabled = true
        view.settings.domStorageEnabled = true
        view.settings.allowFileAccess = false
        view.settings.userAgentString = browserUa(this)
        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)

        var onPlayer = false
        val sniffer = SpotifySniffer { finishWith(it) }
        view.webViewClient = object : WebViewClient() {
            private fun inspect(url: String?) {
                if (url == null) return
                val uri = Uri.parse(url)
                if (uri.scheme != "https") return
                if (spotify) {
                    if (!onPlayer && uri.host == "open.spotify.com" &&
                        CookieManager.getInstance().getCookie(url)?.contains("sp_dc=") == true
                    ) {
                        // Signed in. The desktop web player is the one that
                        // makes the API calls we read the token from.
                        onPlayer = true
                        view.settings.userAgentString = DESKTOP_UA
                        view.loadUrl("https://open.spotify.com/")
                    }
                } else if (vk) {
                    if (uri.host != "oauth.vk.com" || uri.path != "/blank.html") return
                    val fragment = uri.encodedFragment ?: return
                    val params = fragment.split('&').associate {
                        it.substringBefore('=') to Uri.decode(it.substringAfter('=', ""))
                    }
                    val token = params["access_token"]
                    if (!token.isNullOrBlank()) {
                        finishWith(mapOf("token" to token, "user" to (params["user_id"] ?: "")))
                    } else if (params.containsKey("error")) {
                        finishWith(mapOf("error" to (params["error_description"] ?: params["error"] ?: "")))
                    }
                } else {
                    if (uri.host !in setOf("oauth.yandex.ru", "oauth.yandex.com", "music.yandex.ru")) return
                    val token = (uri.encodedFragment ?: "").split('&')
                        .firstOrNull { it.startsWith("access_token=") }
                        ?.substringAfter('=')
                    if (!token.isNullOrBlank()) finishWith(mapOf("token" to Uri.decode(token)))
                }
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                inspect(request.url.toString())
                return request.url.scheme != "https"
            }

            override fun doUpdateVisitedHistory(view: WebView, url: String?, isReload: Boolean) = inspect(url)

            override fun onPageFinished(view: WebView, url: String?) = inspect(url)

            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                if (spotify) sniffer.see(request)
                return null
            }
        }
        setContentView(view)
        view.fitsSystemWindows = true
        view.loadUrl(if (spotify) SPOTIFY_LOGIN else if (vk) VK_LOGIN else YANDEX_LOGIN)
    }

    private fun finishWith(result: Map<String, String>) {
        CookieManager.getInstance().flush()
        callback?.invoke(result)
        callback = null
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        val view = web
        if (view != null && view.canGoBack()) view.goBack() else finish()
    }

    override fun onDestroy() {
        if (isFinishing) {
            callback?.invoke(null)
            callback = null
        }
        web?.destroy()
        web = null
        super.onDestroy()
    }

    companion object {
        var callback: ((Map<String, String>?) -> Unit)? = null
    }
}

class AccountsChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "muse/accounts").setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(activity.filesDir.absolutePath)
                "login" -> {
                    LoginActivity.callback?.invoke(null)
                    LoginActivity.callback = { result.success(it) }
                    activity.startActivity(
                        Intent(activity, LoginActivity::class.java).putExtra("provider", call.arguments as String),
                    )
                }
                "spotifyToken" -> refreshSpotify { result.success(it) }
                "logout" -> {
                    clearCookies(call.arguments as String)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Loads the web player out of sight to obtain a fresh access token. */
    @SuppressLint("SetJavaScriptEnabled")
    private fun refreshSpotify(done: (Map<String, String>?) -> Unit) {
        val view = WebView(activity.applicationContext)
        var finished = false
        fun end(value: Map<String, String>?) {
            if (finished) return
            finished = true
            done(value)
            view.destroy()
        }
        view.settings.javaScriptEnabled = true
        view.settings.domStorageEnabled = true
        view.settings.userAgentString = DESKTOP_UA
        val sniffer = SpotifySniffer { end(it) }
        view.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                sniffer.see(request)
                return null
            }
        }
        view.layout(0, 0, 1280, 800)
        view.loadUrl("https://open.spotify.com/")
        main.postDelayed({ end(null) }, 25_000)
    }

    /** Removes only the provider's own cookies. */
    private fun clearCookies(provider: String) {
        val cookies = CookieManager.getInstance()
        val domains = if (provider == "spotify") {
            listOf("spotify.com", "accounts.spotify.com", "open.spotify.com")
        } else if (provider == "vk") {
            listOf("vk.com", "oauth.vk.com", "login.vk.com", "id.vk.com", "m.vk.com")
        } else {
            listOf("yandex.ru", "oauth.yandex.ru", "passport.yandex.ru", "music.yandex.ru")
        }
        for (domain in domains) {
            val url = "https://$domain"
            cookies.getCookie(url)?.split(';')?.map { it.substringBefore('=').trim() }?.forEach { name ->
                val gone = "$name=; Max-Age=0; Path=/; Secure"
                cookies.setCookie(url, gone)
                cookies.setCookie(url, "$gone; Domain=.${domain.split('.').takeLast(2).joinToString(".")}")
            }
        }
        cookies.flush()
    }
}
