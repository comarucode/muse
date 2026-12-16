package dev.muse.muse

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.services.youtube.InnertubeClientRequestInfo
import org.schabi.newpipe.extractor.services.youtube.PoTokenProvider
import org.schabi.newpipe.extractor.services.youtube.PoTokenResult
import org.schabi.newpipe.extractor.services.youtube.YoutubeParsingHelper
import org.schabi.newpipe.extractor.services.youtube.YoutubeStreamHelper
import org.schabi.newpipe.extractor.services.youtube.extractors.YoutubeStreamExtractor
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * EXPERIMENTAL, personal use only (see PoToken.kt).
 *
 * Resolves a YouTube video id to a playable audio URL with NewPipeExtractor,
 * feeding it PoTokens minted by [PoTokenChannel]'s BotGuard page.
 */
class YouTubeStreamChannel(
    private val tokens: PoTokenChannel,
    messenger: BinaryMessenger,
) {
    private val main = Handler(Looper.getMainLooper())
    private val http = OkHttpClient()
    private var ready = false

    init {
        MethodChannel(messenger, "muse/youtube").setMethodCallHandler { call, result ->
            val fast = call.method == "quick"
            if (!fast && call.method != "stream") return@setMethodCallHandler result.notImplemented()
            val id = call.arguments as String
            Thread {
                try {
                    val video = DownloadDevice.video(id)
                    val url = if (fast) quick(video) else resolve(video)
                    main.post { result.success(url) }
                } catch (e: Throwable) {
                    main.post { result.error("youtube", "${e::class.simpleName}: ${e.message}", null) }
                }
            }.start()
        }
    }

    @Synchronized
    private fun init() {
        if (ready) return
        NewPipe.init(object : Downloader() {
            override fun execute(request: Request): Response {
                val body = request.dataToSend()?.toRequestBody()
                val b = okhttp3.Request.Builder().method(request.httpMethod(), body).url(request.url())
                var hasUa = false
                request.headers().forEach { (n, values) ->
                    if (n.equals("User-Agent", true)) hasUa = true
                    b.removeHeader(n)
                    values.forEach { b.addHeader(n, it) }
                }
                if (!hasUa) {
                    b.header(
                        "User-Agent",
                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                            "(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36",
                    )
                }
                http.newCall(b.build()).execute().use { r ->
                    val headers = HashMap<String, MutableList<String>>()
                    r.headers.names().forEach { headers[it] = r.headers.values(it).toMutableList() }
                    return Response(r.code, r.message, headers, r.body?.string() ?: "", r.request.url.toString())
                }
            }
        }, Localization("en", "US"), ContentCountry("US"))
        YoutubeStreamExtractor.setPoTokenProvider(object : PoTokenProvider {
            private fun mint(videoId: String): PoTokenResult {
                val visitor = YoutubeParsingHelper.getVisitorDataFromInnertube(
                    InnertubeClientRequestInfo.ofWebClient(),
                    Localization.DEFAULT,
                    ContentCountry.DEFAULT,
                    YoutubeParsingHelper.getOriginReferrerHeaders("https://www.youtube.com"),
                    YoutubeParsingHelper.YOUTUBEI_V1_URL,
                    null,
                    false,
                )
                val out = blockingMint(listOf(visitor, videoId))
                // [0] is bound to the session (appended to stream URLs),
                // [1] to the video (sent with the player request).
                return PoTokenResult(visitor, out[1], out[0])
            }

            override fun getWebClientPoToken(videoId: String) = mint(videoId)
            override fun getWebEmbedClientPoToken(videoId: String) = mint(videoId)
            override fun getAndroidClientPoToken(videoId: String): PoTokenResult? = null
            override fun getIosClientPoToken(videoId: String): PoTokenResult? = null
        })
        ready = true
    }

    private fun blockingMint(ids: List<String>): List<String> {
        val latch = CountDownLatch(1)
        var out: List<String>? = null
        var err: String? = null
        main.post {
            tokens.mint(ids) { t, e ->
                out = t
                err = e?.message
                latch.countDown()
            }
        }
        if (!latch.await(40, TimeUnit.SECONDS)) throw RuntimeException("PoToken timed out")
        return out ?: throw RuntimeException(err ?: "PoToken failed")
    }

    /**
     * The audio address from one player request (as the visionOS client, the
     * one that hands out direct links).
     * The full [resolve] also fetches the description, related videos and the
     * web player, which takes several seconds and is not needed to play.
     */
    private fun quick(videoId: String): String {
        init()
        val cpn = YoutubeParsingHelper.generateContentPlaybackNonce()
        val answer = YoutubeStreamHelper.getVisionOsPlayerResponse(
            ContentCountry("US"), Localization("en", "US"), videoId, cpn,
        )
        val status = answer.getObject("playabilityStatus").getString("status")
        if (status != "OK") throw RuntimeException("playability $status")
        // YouTube sometimes answers with a different video to unwanted clients.
        if (answer.getObject("videoDetails").getString("videoId") != videoId) {
            throw RuntimeException("answer is for another video")
        }
        val formats = answer.getObject("streamingData").getArray("adaptiveFormats")
        val best = (0 until formats.size)
            .map { formats.getObject(it) }
            .filter { (it.getString("mimeType", "").startsWith("audio/mp4") || it.getString("mimeType", "").startsWith("audio/webm")) && it.getString("url", "").isNotEmpty() }
            .maxByOrNull { DownloadDevice.score(it.getInt("averageBitrate")) }
            ?: throw RuntimeException("no direct audio address")
        return best.getString("url") + "&cpn=" + cpn
    }

    private fun resolve(videoId: String): String {
        init()
        val ex = ServiceList.YouTube.getStreamExtractor("https://www.youtube.com/watch?v=$videoId")
        ex.fetchPage()
        val audio = ex.audioStreams.filter { it.isUrl && it.content.isNotEmpty() }
        if (audio.isEmpty()) throw RuntimeException("no audio streams")
        // Rank all available audio streams using the selected quality profile.
        val pick = audio.maxByOrNull { DownloadDevice.score(it.averageBitrate) }!!
        return pick.content
    }
}
