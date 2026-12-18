package dev.muse.muse;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/**
 * Picks a playlist file another player saved (a Dotify .dotifyplaylist, which is
 * JSON) and hands its text to Dart. Android knows no type for such files, so the
 * picker shows everything; Dart decides whether the text is a playlist.
 */
public final class PlaylistFile {
    public interface Reply { void b(Object value); }

    private static final int REQUEST = 0x4d50;
    private static final int LIMIT = 16 * 1024 * 1024;
    private static Reply pending;

    public static void pick(Activity host, Reply reply) {
        if (pending != null) { reply.b(null); return; }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        pending = reply;
        try { host.startActivityForResult(intent, REQUEST); }
        catch (RuntimeException e) { pending = null; reply.b("error"); }
    }

    /** Null when the user backed out, "big" or "error" when it could not be read. */
    public static boolean result(Activity host, int code, int status, Intent data) {
        if (code != REQUEST) return false;
        final Reply reply = pending;
        pending = null;
        if (reply == null) return true;
        final Uri uri = data == null ? null : data.getData();
        if (status != Activity.RESULT_OK || uri == null) { reply.b(null); return true; }
        if (!"content".equals(uri.getScheme())) { reply.b("error"); return true; }
        new Thread(() -> {
            Object answer;
            try (InputStream in = host.getContentResolver().openInputStream(uri)) {
                if (in == null) throw new IOException();
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] buf = new byte[32768];
                int n;
                boolean big = false;
                while ((n = in.read(buf)) != -1) {
                    if (out.size() + n > LIMIT) { big = true; break; }
                    out.write(buf, 0, n);
                }
                if (big) {
                    answer = "big";
                } else {
                    java.util.HashMap<String, Object> text = new java.util.HashMap<>();
                    text.put("text", new String(out.toByteArray(), StandardCharsets.UTF_8));
                    answer = text;
                }
            } catch (Exception e) {
                answer = "error";
            }
            final Object result = answer;
            new Handler(Looper.getMainLooper()).post(() -> reply.b(result));
        }, "MusePlaylistFile").start();
        return true;
    }
}
