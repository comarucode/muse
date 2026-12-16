package dev.muse.muse

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity lets the playback service keep running (and show the
// lock-screen controls) when the app is in the background.
class MainActivity : AudioServiceActivity() {
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!WavePhoto.result(this, requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Comes from src/personal or src/store, chosen in build.gradle.kts.
        registerServices(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "muse/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "wavePhoto") {
                    WavePhoto.pick(this) { result.success(it) }
                    return@setMethodCallHandler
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

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 13+: the media notification needs this permission.
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
    }
}
