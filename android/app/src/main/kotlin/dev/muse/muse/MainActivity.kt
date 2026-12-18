package dev.muse.muse

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import java.io.File
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity lets the playback service keep running (and show the
// lock-screen controls) when the app is in the background.
class MainActivity : AudioServiceActivity() {
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!WavePhoto.result(this, requestCode, resultCode, data) &&
            !AudioImport.result(this, requestCode, resultCode, data) &&
            !PlaylistFile.result(this, requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Comes from src/personal or src/store, chosen in build.gradle.kts.
        registerServices(this, flutterEngine.dartExecutor.binaryMessenger)
        Output.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        Listen.register(this, flutterEngine.dartExecutor.binaryMessenger)
        shortcut = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "muse/shortcut").also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "pending") return@setMethodCallHandler result.notImplemented()
                result.success(recognize)
                recognize = false
            }
        }
        opener = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "muse/open").also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "pending") return@setMethodCallHandler result.notImplemented()
                result.success(opened)
                opened = null
            }
        }
        val share = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "muse/share")
        share
            .setMethodCallHandler { call, result ->
                if (call.method == "importAudio") {
                    // Copies into the folder Dart names, reporting each file as it lands.
                    val args = call.arguments as? Map<*, *>
                    val dir = args?.get("dir") as? String ?: call.arguments as? String
                        ?: File(filesDir, "import").path
                    val video = args?.get("video") == true
                    AudioImport.pick(this, dir, video, { done, total, percent ->
                        share.invokeMethod("importProgress", listOf(done, total, percent))
                    }) { result.success(it) }
                    return@setMethodCallHandler
                }
                if (call.method == "playlistFile") {
                    PlaylistFile.pick(this) { result.success(it) }
                    return@setMethodCallHandler
                }
                if (call.method == "playlistSave" || call.method == "playlistShare") {
                    val args = call.arguments as Map<*, *>
                    val name = args["name"] as String
                    val text = args["text"] as String
                    if (call.method == "playlistSave") PlaylistFile.save(this, name, text) { result.success(it) }
                    else PlaylistFile.share(this, name, text) { result.success(it) }
                    return@setMethodCallHandler
                }
                if (call.method == "wavePhoto") {
                    WavePhoto.pick(this) { result.success(it) }
                    return@setMethodCallHandler
                }
                if (call.method == "appIcon" || call.method == "appIconCurrent") {
                    val names = listOf("classic", "inverse", "neon", "ocean", "matrix", "sunset", "gold", "paper")
                    fun alias(n: String) = android.content.ComponentName(
                        packageName, "dev.muse.muse.Icon" + n.replaceFirstChar { it.uppercase() })
                    val pm = packageManager
                    fun on(n: String): Boolean {
                        val s = pm.getComponentEnabledSetting(alias(n))
                        return if (s == android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) n == "classic"
                        else s == android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    }
                    if (call.method == "appIconCurrent") {
                        return@setMethodCallHandler result.success(names.firstOrNull { on(it) } ?: "classic")
                    }
                    val want = call.arguments as? String
                    if (want == null || want !in names) return@setMethodCallHandler result.error("icon", "unknown", null)
                    // Enable the new one first so the app is never without a launcher entry.
                    pm.setComponentEnabledSetting(alias(want),
                        android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                        android.content.pm.PackageManager.DONT_KILL_APP)
                    for (n in names) if (n != want) pm.setComponentEnabledSetting(alias(n),
                        android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        android.content.pm.PackageManager.DONT_KILL_APP)
                    return@setMethodCallHandler result.success(want)
                }
                if (call.method == "rhythm") return@setMethodCallHandler result.success(Rhythm.read())
                if (call.method == "ambientOn" || call.method == "ambientOff") {
                    val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.method == "ambientOn") window.addFlags(flag) else window.clearFlags(flag)
                    return@setMethodCallHandler result.success(null)
                }
                if (call.method == "artistLink") {
                    val url = call.arguments as String
                    if (url.startsWith("https://open.spotify.com/") || url.startsWith("https://music.youtube.com/"))
                        startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
                    return@setMethodCallHandler result.success(null)
                }
                if (call.method == "comaruChannel") {
                    val channel = android.net.Uri.parse("https://t.me/comarulovecode")
                    startActivity(Intent(Intent.ACTION_VIEW, channel))
                    return@setMethodCallHandler result.success(null)
                }
                if (call.method == "rxPlaya" || call.method == "linerRepo") {
                    val repo = android.net.Uri.parse(
                        if (call.method == "linerRepo") "https://github.com/tryliner/desktop"
                        else "https://github.com/rx-playa-team/rx-playa"
                    )
                    startActivity(Intent(Intent.ACTION_VIEW, repo))
                    return@setMethodCallHandler result.success(null)
                }
                if (call.method != "text") return@setMethodCallHandler result.notImplemented()
                val send = Intent(Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                startActivity(Intent.createChooser(send, null))
                result.success(null)
            }
    }

    private var shortcut: MethodChannel? = null
    private var opener: MethodChannel? = null

    /** A playlist file another app opened in Muse, read and waiting for Dart. */
    private var opened: Any? = null

    private fun takeFile(intent: Intent?) {
        val uri = PlaylistFile.incoming(intent) ?: return
        PlaylistFile.read(this, uri) {
            opened = it
            opener?.invokeMethod("ready", null)
        }
    }
    private var recognize = false

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == RECOGNIZE) shortcut?.invokeMethod("recognize", null)
        takeFile(intent)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (!Listen.answered(requestCode, grantResults)) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun onDestroy() {
        Listen.stop()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        recognize = savedInstanceState == null && intent?.action == RECOGNIZE
        if (savedInstanceState == null) takeFile(intent)
        // Android 13+: the media notification needs this permission.
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
    }

    companion object {
        const val RECOGNIZE = "dev.muse.muse.RECOGNIZE"
    }
}
