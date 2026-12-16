package dev.muse.muse

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** The regular build: no third-party sign-ins, only the app's own storage. */
fun registerServices(activity: Activity, messenger: BinaryMessenger) {
    MethodChannel(messenger, "muse/accounts").setMethodCallHandler { call, result ->
        if (call.method == "filesDir") {
            result.success(activity.filesDir.absolutePath)
        } else {
            result.notImplemented()
        }
    }
}
