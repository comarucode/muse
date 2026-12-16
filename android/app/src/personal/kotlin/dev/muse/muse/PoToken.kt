package dev.muse.muse

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.WebView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong

/**
 * EXPERIMENTAL, personal use only.
 *
 * Mints YouTube "PoTokens" by running Google's BotGuard challenge in a hidden
 * WebView, the way NewPipe and rx-playa do. YouTube uses the token to tell apps
 * from bots; producing it from an app is against YouTube's terms of service.
 * Do not ship this in anything that is sold.
 */
class PoTokenChannel(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private var minter: PoMinter? = null
    private val waiting = ArrayList<(Throwable?) -> Unit>()
    private var creating = false

    init {
        MethodChannel(messenger, "muse/potoken").setMethodCallHandler { call, result ->
            if (call.method != "mint") return@setMethodCallHandler result.notImplemented()
            val ids = (call.arguments as? List<*>)?.map { it.toString() } ?: emptyList()
            withMinter { err ->
                val m = minter
                if (err != null || m == null) {
                    result.error("potoken", err?.message ?: "no minter", null)
                } else {
                    m.mintAll(ids) { tokens, e ->
                        if (e != null) {
                            // A dead page is replaced on the next call.
                            minter = null
                            result.error("potoken", e.message, null)
                        } else {
                            result.success(tokens)
                        }
                    }
                }
            }
        }
    }

    /** Mints tokens from Kotlin (main thread). */
    fun mint(ids: List<String>, done: (List<String>?, Throwable?) -> Unit) {
        withMinter { err ->
            val m = minter
            if (err != null || m == null) {
                done(null, err ?: RuntimeException("no minter"))
            } else {
                m.mintAll(ids) { tokens, e ->
                    if (e != null) minter = null
                    done(tokens, e)
                }
            }
        }
    }

    private fun withMinter(then: (Throwable?) -> Unit) {
        val current = minter
        if (current != null && !current.dead && !current.expired) return then(null)
        waiting.add(then)
        if (creating) return
        creating = true
        minter?.close()
        minter = PoMinter(context, main) { m, err ->
            creating = false
            minter = if (err == null) m else null
            val all = ArrayList(waiting)
            waiting.clear()
            all.forEach { it(err) }
        }
    }
}

class PoMinter(
    context: Context,
    private val main: Handler,
    private val onReady: (PoMinter, Throwable?) -> Unit,
) {
    private val webView = WebView(context)
    private val pending = ConcurrentHashMap<String, (String?, Throwable?) -> Unit>()
    private val counter = AtomicLong()
    private var expiresAt = Long.MAX_VALUE
    private var finished = false

    @Volatile var dead = false
        private set
    val expired get() = System.currentTimeMillis() > expiresAt

    init {
        val s = webView.settings
        @Suppress("SetJavaScriptEnabled")
        s.javaScriptEnabled = true
        s.userAgentString = UA
        s.blockNetworkLoads = true
        webView.addJavascriptInterface(this, "PoTokenWebView")
        val html = PO_TOKEN_HTML.replaceFirst(
            "</script>", "\nPoTokenWebView.downloadAndRunBotguard()</script>",
        )
        webView.loadDataWithBaseURL("https://www.youtube.com", html, "text/html", "utf-8", null)
        // Safety net: the whole start-up must finish in 40 s.
        main.postDelayed({ fail(RuntimeException("PoToken init timed out")) }, 40_000)
    }

    private fun fail(e: Throwable) {
        dead = true
        if (!finished) {
            finished = true
            onReady(this, e)
        }
        pending.values.forEach { it(null, e) }
        pending.clear()
        close()
    }

    fun close() {
        main.post {
            runCatching {
                webView.loadUrl("about:blank")
                webView.removeAllViews()
                webView.destroy()
            }
        }
    }

    private fun js(code: String) = main.post { runCatching { webView.evaluateJavascript(code, null) } }

    // ----------------------------------------------------------- start-up

    @JavascriptInterface
    fun downloadAndRunBotguard() {
        Thread {
            try {
                val body = post("https://www.youtube.com/api/jnn/v1/Create", "[ \"$REQUEST_KEY\" ]")
                val challenge = parseChallenge(body)
                js(
                    """try {
                        data = $challenge
                        runBotGuard(data).then(function (result) {
                            this.webPoSignalOutput = result.webPoSignalOutput
                            PoTokenWebView.onRunBotguardResult(result.botguardResponse)
                        }, function (error) {
                            PoTokenWebView.onJsError(error + "\n" + error.stack)
                        })
                    } catch (error) {
                        PoTokenWebView.onJsError(error + "\n" + error.stack)
                    }""",
                )
            } catch (e: Throwable) {
                fail(e)
            }
        }.start()
    }

    @JavascriptInterface
    fun onRunBotguardResult(botguardResponse: String) {
        Thread {
            try {
                val body = post(
                    "https://www.youtube.com/api/jnn/v1/GenerateIT",
                    "[ \"$REQUEST_KEY\", \"$botguardResponse\" ]",
                )
                val arr = JSONArray(body)
                val token = u8(b64(arr.getString(0)))
                val seconds = arr.getLong(1)
                expiresAt = System.currentTimeMillis() + (seconds - 600) * 1000
                js(
                    """try {
                        this.integrityToken = $token
                        createPoTokenMinter(webPoSignalOutput, integrityToken).then(function() {
                            PoTokenWebView.onMinterCreated()
                        }).catch(function(error) {
                            PoTokenWebView.onJsError(error + "\n" + (error.stack || ''))
                        })
                    } catch (error) {
                        PoTokenWebView.onJsError(error + "\n" + error.stack)
                    }""",
                )
            } catch (e: Throwable) {
                fail(e)
            }
        }.start()
    }

    @JavascriptInterface
    fun onMinterCreated() {
        main.post {
            if (!finished) {
                finished = true
                onReady(this, null)
            }
        }
    }

    @JavascriptInterface
    fun onJsError(error: String) = fail(RuntimeException(error))

    // ------------------------------------------------------------ minting

    fun mintAll(ids: List<String>, done: (List<String>?, Throwable?) -> Unit) {
        val out = arrayOfNulls<String>(ids.size)
        var left = ids.size
        var failed = false
        if (ids.isEmpty()) return done(emptyList(), null)
        ids.forEachIndexed { i, id ->
            val key = "${counter.incrementAndGet()}"
            pending[key] = { token, err ->
                main.post {
                    if (failed) return@post
                    if (err != null || token == null) {
                        failed = true
                        done(null, err ?: RuntimeException("no token"))
                    } else {
                        out[i] = token
                        if (--left == 0) done(out.map { it!! }, null)
                    }
                }
            }
            js(
                """(function() {
                    var k = "$key"
                    try {
                        obtainPoToken(${u8(id.toByteArray())}).then(function(t) {
                            PoTokenWebView.onToken(k, t.join(","))
                        }).catch(function(e) {
                            PoTokenWebView.onTokenError(k, e + "\n" + (e.stack || ''))
                        })
                    } catch (e) {
                        PoTokenWebView.onTokenError(k, e + "\n" + e.stack)
                    }
                })()""",
            )
        }
    }

    @JavascriptInterface
    fun onToken(key: String, bytes: String) {
        val raw = bytes.split(",").map { it.toInt().toByte() }.toByteArray()
        val token = Base64.encodeToString(raw, Base64.NO_WRAP).replace('+', '-').replace('/', '_')
        pending.remove(key)?.invoke(token, null)
    }

    @JavascriptInterface
    fun onTokenError(key: String, error: String) {
        pending.remove(key)?.invoke(null, RuntimeException(error))
    }

    // -------------------------------------------------------------- utils

    private fun post(url: String, data: String): String {
        val c = URL(url).openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.doOutput = true
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        c.setRequestProperty("User-Agent", UA)
        c.setRequestProperty("Accept", "application/json")
        c.setRequestProperty("Content-Type", "application/json+protobuf")
        c.setRequestProperty("x-goog-api-key", API_KEY)
        c.setRequestProperty("x-user-agent", "grpc-web-javascript/0.1")
        c.outputStream.use { it.write(data.toByteArray()) }
        if (c.responseCode != 200) throw RuntimeException("botguard ${c.responseCode}")
        return c.inputStream.bufferedReader().use { it.readText() }.also {
            if (it.isEmpty()) throw RuntimeException("empty botguard response")
        }
    }

    private fun b64(s: String): ByteArray =
        Base64.decode(s.replace('-', '+').replace('_', '/').replace('.', '='), Base64.DEFAULT)

    private fun u8(bytes: ByteArray) =
        "new Uint8Array([" + bytes.joinToString(",") { (it.toInt() and 0xff).toString() } + "])"

    /** Turns the raw Create response into the object `runBotGuard` expects. */
    private fun parseChallenge(raw: String): String {
        val scrambled = JSONArray(raw)
        val data = if (scrambled.length() > 1 && scrambled.opt(1) is String) {
            val bytes = b64(scrambled.getString(1))
            JSONArray(String(ByteArray(bytes.size) { (bytes[it] + 97).toByte() }))
        } else {
            scrambled.getJSONArray(0)
        }
        fun firstString(a: JSONArray?): Any {
            if (a == null) return JSONObject.NULL
            for (i in 0 until a.length()) if (a.opt(i) is String) return a.getString(i)
            return JSONObject.NULL
        }
        return JSONObject()
            .put("messageId", data.getString(0))
            .put(
                "interpreterJavascript",
                JSONObject()
                    .put("privateDoNotAccessOrElseSafeScriptWrappedValue", firstString(data.optJSONArray(1)))
                    .put("privateDoNotAccessOrElseTrustedResourceUrlWrappedValue", firstString(data.optJSONArray(2))),
            )
            .put("interpreterHash", data.getString(3))
            .put("program", data.getString(4))
            .put("globalName", data.getString(5))
            .put("clientExperimentsStateBlob", data.getString(7))
            .toString()
    }

    private companion object {
        const val API_KEY = "AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw"
        const val REQUEST_KEY = "O43z0dpjhgX20SCx4KAo"
        const val UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.3"
    }
}
