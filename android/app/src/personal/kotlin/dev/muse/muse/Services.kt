package dev.muse.muse

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger

/** Native side of the personal build: YouTube, Yandex and Spotify. */
fun registerServices(activity: Activity, messenger: BinaryMessenger) {
    val tokens = PoTokenChannel(activity.applicationContext, messenger)
    YouTubeStreamChannel(tokens, messenger)
    AccountsChannel(activity, messenger)
}
