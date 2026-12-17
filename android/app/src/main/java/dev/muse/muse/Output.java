package dev.muse.muse;

import android.content.Context;
import android.content.Intent;
import android.media.AudioAttributes;
import android.media.AudioDeviceCallback;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.media.AudioRouting;
import android.media.AudioTrack;
import android.media.MediaRouter2;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Where the music comes out: the phone's speaker, wired or USB headphones,
 * Bluetooth. The player's AudioTrack reaches us through Rhythm, so the
 * listener's choice goes straight onto it with setPreferredDevice, and onto
 * every track the player makes after it.
 */
public final class Output {
    private static volatile AudioDeviceInfo chosen;
    private static volatile WeakReference<AudioTrack> last = new WeakReference<>(null);
    private static MethodChannel channel;
    private static AudioManager audio;
    private static final Handler main = new Handler(Looper.getMainLooper());
    private static final AudioRouting.OnRoutingChangedListener routed = r -> changed();

    private Output() {}

    /** Called by Rhythm the first time a player track writes. */
    static void attach(AudioTrack track) {
        if (last.get() == track) return;
        last = new WeakReference<>(track);
        try {
            AudioDeviceInfo want = chosen;
            if (want != null) track.setPreferredDevice(want);
            track.addOnRoutingChangedListener(routed, main);
        } catch (RuntimeException ignored) {}
        changed();
    }

    static void register(Context context, BinaryMessenger messenger) {
        audio = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
        channel = new MethodChannel(messenger, "muse/output");
        audio.registerAudioDeviceCallback(new AudioDeviceCallback() {
            @Override public void onAudioDevicesAdded(AudioDeviceInfo[] added) {
                // New headphones take over, as everywhere else on the phone.
                for (AudioDeviceInfo d : added) {
                    if (kind(d) != null && d.getType() != AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
                        choose(null);
                        return;
                    }
                }
                changed();
            }
            @Override public void onAudioDevicesRemoved(AudioDeviceInfo[] removed) {
                AudioDeviceInfo want = chosen;
                for (AudioDeviceInfo d : removed) {
                    if (want != null && d.getId() == want.getId()) {
                        choose(null);
                        return;
                    }
                }
                changed();
            }
        }, main);
        channel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "list":
                    result.success(list());
                    return;
                case "choose": {
                    Object id = call.arguments;
                    AudioDeviceInfo found = null;
                    if (id instanceof Number) {
                        for (AudioDeviceInfo d : audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                            if (d.getId() == ((Number) id).intValue()) found = d;
                        }
                        if (found == null) {
                            result.error("gone", "device is gone", null);
                            return;
                        }
                    }
                    choose(found);
                    result.success(list());
                    return;
                }
                case "system":
                    result.success(system(context));
                    return;
                case "bluetooth":
                    try {
                        context.startActivity(new Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                        result.success(true);
                    } catch (RuntimeException e) {
                        result.success(false);
                    }
                    return;
                default:
                    result.notImplemented();
            }
        });
    }

    private static void choose(AudioDeviceInfo device) {
        chosen = device;
        AudioTrack track = last.get();
        if (track != null) {
            try { track.setPreferredDevice(device); } catch (RuntimeException ignored) {}
        }
        changed();
    }

    /** The phone's own output switcher, where Android has one for apps. */
    private static boolean system(Context context) {
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                return MediaRouter2.getInstance(context).showSystemOutputSwitcher();
            }
            if (Build.VERSION.SDK_INT >= 30) {
                context.sendBroadcast(new Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG")
                    .setPackage("com.android.systemui")
                    .putExtra("package_name", context.getPackageName()));
                return true;
            }
        } catch (RuntimeException ignored) {}
        return false;
    }

    private static void changed() {
        main.post(() -> {
            if (channel != null) channel.invokeMethod("changed", list());
        });
    }

    /** speaker, wired, usb, bluetooth, hdmi; null for what music never uses. */
    static String kind(AudioDeviceInfo d) {
        if (!d.isSink()) return null;
        switch (d.getType()) {
            case AudioDeviceInfo.TYPE_BUILTIN_SPEAKER: return "speaker";
            case AudioDeviceInfo.TYPE_WIRED_HEADSET:
            case AudioDeviceInfo.TYPE_WIRED_HEADPHONES:
            case AudioDeviceInfo.TYPE_LINE_ANALOG: return "wired";
            case AudioDeviceInfo.TYPE_USB_HEADSET:
            case AudioDeviceInfo.TYPE_USB_DEVICE:
            case AudioDeviceInfo.TYPE_USB_ACCESSORY:
            case AudioDeviceInfo.TYPE_DOCK: return "usb";
            case AudioDeviceInfo.TYPE_BLUETOOTH_A2DP:
            case 26: // TYPE_BLE_HEADSET
            case 27: // TYPE_BLE_SPEAKER
                return "bluetooth";
            case AudioDeviceInfo.TYPE_HDMI:
            case AudioDeviceInfo.TYPE_HDMI_ARC:
            case 29: // TYPE_HDMI_EARC
                return "hdmi";
            default: return null;
        }
    }

    private static int rank(String kind) {
        switch (kind) {
            case "bluetooth": return 4;
            case "usb": return 3;
            case "wired": return 2;
            case "hdmi": return 1;
            default: return 0;
        }
    }

    private static Map<String, Object> list() {
        List<Map<String, Object>> devices = new ArrayList<>();
        Map<String, Object> out = new HashMap<>();
        out.put("devices", devices);
        if (audio == null) return out;
        Map<String, Integer> seen = new HashMap<>();
        Map<Integer, Integer> same = new HashMap<>();
        AudioDeviceInfo playing = null;
        AudioTrack track = last.get();
        if (track != null) {
            try { playing = track.getRoutedDevice(); } catch (RuntimeException ignored) {}
        }
        if (playing == null && Build.VERSION.SDK_INT >= 33) {
            try {
                List<AudioDeviceInfo> now = audio.getAudioDevicesForAttributes(
                    new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
                if (!now.isEmpty()) out.put("active", now.get(0).getId());
            } catch (RuntimeException ignored) {}
        }
        int best = -1;
        Object bestId = null;
        for (AudioDeviceInfo d : audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
            String kind = kind(d);
            if (kind == null) continue;
            String name = d.getProductName() == null ? "" : d.getProductName().toString().trim();
            String address = Build.VERSION.SDK_INT >= 28 ? d.getAddress() : "";
            // A Bluetooth pair shows up once per profile; one row each is enough.
            String key = kind + "|" + name + "|" + address;
            Integer kept = seen.get(key);
            if (kept != null) {
                same.put(d.getId(), kept);
                continue;
            }
            seen.put(key, d.getId());
            Map<String, Object> row = new HashMap<>();
            row.put("id", d.getId());
            row.put("type", d.getType());
            row.put("kind", kind);
            row.put("name", kind.equals("speaker") ? Build.MODEL : name);
            devices.add(row);
            if (rank(kind) > best) {
                best = rank(kind);
                bestId = d.getId();
            }
        }
        AudioDeviceInfo want = chosen;
        if (playing != null) out.put("active", playing.getId());
        else if (want != null) out.put("active", want.getId());
        else if (!out.containsKey("active")) out.put("active", bestId);
        Object active = out.get("active");
        if (active instanceof Integer && same.containsKey(active)) out.put("active", same.get(active));
        if (want != null) out.put("chosen", same.containsKey(want.getId()) ? same.get(want.getId()) : want.getId());
        out.put("playing", track != null && track.getPlayState() == AudioTrack.PLAYSTATE_PLAYING);
        return out;
    }
}
