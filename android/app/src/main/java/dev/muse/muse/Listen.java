package dev.muse.muse;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.Map;

/**
 * The microphone for «Что играет»: 16 kHz mono, sent to Dart in pieces of a
 * tenth of a second. Nothing is written anywhere; the sound print is made
 * in Dart and only the print leaves the phone.
 */
public final class Listen {
    static final int REQUEST = 7311;
    private static MethodChannel channel;
    private static Activity activity;
    private static MethodChannel.Result asking;
    private static volatile AudioRecord record;
    private static volatile Thread reader;
    private static final Handler main = new Handler(Looper.getMainLooper());

    private Listen() {}

    static void register(Activity a, BinaryMessenger messenger) {
        activity = a;
        channel = new MethodChannel(messenger, "muse/listen");
        channel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "allowed":
                    result.success(allowed());
                    return;
                case "ask":
                    if (allowed()) {
                        result.success("yes");
                        return;
                    }
                    if (asking != null) asking.success("no");
                    asking = result;
                    activity.requestPermissions(new String[] {Manifest.permission.RECORD_AUDIO}, REQUEST);
                    return;
                case "settings":
                    activity.startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", activity.getPackageName(), null)));
                    result.success(null);
                    return;
                case "start":
                    result.success(start());
                    return;
                case "stop":
                    stop();
                    result.success(null);
                    return;
                default:
                    result.notImplemented();
            }
        });
    }

    private static boolean allowed() {
        return activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    /** From MainActivity: "yes", "no", or "never" when Android stops asking. */
    static boolean answered(int code, int[] results) {
        if (code != REQUEST) return false;
        MethodChannel.Result r = asking;
        asking = null;
        if (r == null) return true;
        if (results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) r.success("yes");
        else if (!activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)) r.success("never");
        else r.success("no");
        return true;
    }

    private static String start() {
        stop();
        if (!allowed()) return "denied";
        int rate = 16000;
        int min = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
        int size = Math.max(min, rate * 2);
        // Raw sound when the phone offers it: noise suppression is made for
        // voices and eats music.
        AudioManager am = (AudioManager) activity.getSystemService(Activity.AUDIO_SERVICE);
        boolean raw = "true".equals(am.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED));
        AudioRecord r = null;
        for (int source : raw
                ? new int[] {MediaRecorder.AudioSource.UNPROCESSED, MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC}
                : new int[] {MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC}) {
            try {
                r = new AudioRecord(source, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, size);
                if (r.getState() == AudioRecord.STATE_INITIALIZED) break;
                r.release();
                r = null;
            } catch (RuntimeException e) {
                r = null;
            }
        }
        if (r == null) return "busy";
        try {
            r.startRecording();
        } catch (RuntimeException e) {
            r.release();
            return "busy";
        }
        if (r.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
            r.release();
            return "busy";
        }
        record = r;
        final AudioRecord mine = r;
        reader = new Thread(() -> {
            short[] piece = new short[1600];
            while (record == mine) {
                int got = 0;
                while (got < piece.length && record == mine) {
                    int n = mine.read(piece, got, piece.length - got);
                    if (n <= 0) break;
                    got += n;
                }
                if (got <= 0) break;
                byte[] bytes = new byte[got * 2];
                long sum = 0;
                for (int i = 0; i < got; i++) {
                    short s = piece[i];
                    bytes[2 * i] = (byte) s;
                    bytes[2 * i + 1] = (byte) (s >> 8);
                    sum += (long) s * s;
                }
                final double level = Math.min(1, Math.sqrt(sum / (double) got) / 6000.0);
                main.post(() -> {
                    if (record != mine || channel == null) return;
                    Map<String, Object> m = new HashMap<>();
                    m.put("pcm", bytes);
                    m.put("level", level);
                    channel.invokeMethod("heard", m);
                });
            }
            // Released here, not in stop(): never under a read in progress.
            try { mine.stop(); } catch (RuntimeException ignored) {}
            mine.release();
        }, "muse-listen");
        reader.start();
        return "ok";
    }

    static void stop() {
        AudioRecord r = record;
        record = null;
        if (r != null) {
            try { r.stop(); } catch (RuntimeException ignored) {}
        }
    }
}
