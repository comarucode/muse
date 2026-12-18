package dev.muse.muse;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.Parcelable;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;

/**
 * Playlist files: a Muse .muse file (or a Dotify .dotifyplaylist, both JSON)
 * picked in the system picker, opened from another app, saved to the phone or
 * sent away. Dart writes and reads the text; this side only moves bytes.
 */
public final class PlaylistFile {
    public interface Reply { void b(Object value); }

    /** The type Muse gives its files, so the apps they travel through keep it. */
    public static final String MIME = "application/vnd.muse.playlist";

    private static final int PICK = 0x4d50, SAVE = 0x4d51;
    private static final int LIMIT = 16 * 1024 * 1024;
    private static final Handler main = new Handler(Looper.getMainLooper());
    private static Reply picking, saving;
    private static byte[] toSave;

    public static void pick(Activity host, Reply reply) {
        if (picking != null) { reply.b(null); return; }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        picking = reply;
        try { host.startActivityForResult(intent, PICK); }
        catch (RuntimeException e) { picking = null; reply.b("error"); }
    }

    /** Asks where to keep the file, then writes it there: true when saved. */
    public static void save(Activity host, String name, String text, Reply reply) {
        if (saving != null) { reply.b(null); return; }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType(MIME);
        intent.putExtra(Intent.EXTRA_TITLE, name);
        saving = reply;
        toSave = text.getBytes(StandardCharsets.UTF_8);
        try { host.startActivityForResult(intent, SAVE); }
        catch (RuntimeException e) { saving = null; toSave = null; reply.b("error"); }
    }

    /** Sends the file through the system share sheet. */
    public static void share(Activity host, String name, String text, Reply reply) {
        try {
            File dir = new File(host.getCacheDir(), SharedFiles.FOLDER);
            // Only the file being sent now stays: old ones are not needed.
            File[] old = dir.listFiles();
            if (old != null) for (File f : old) f.delete();
            if (!dir.isDirectory() && !dir.mkdirs()) throw new IOException("no folder");
            File file = new File(dir, SharedFiles.safe(name));
            try (OutputStream out = new FileOutputStream(file)) {
                out.write(text.getBytes(StandardCharsets.UTF_8));
            }
            Uri uri = SharedFiles.uri(file.getName());
            Intent send = new Intent(Intent.ACTION_SEND)
                .setType(MIME)
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            send.setClipData(android.content.ClipData.newRawUri(file.getName(), uri));
            Intent chooser = Intent.createChooser(send, null)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            host.startActivity(chooser);
            reply.b(true);
        } catch (Exception e) {
            reply.b("error");
        }
    }

    public static boolean result(Activity host, int code, int status, Intent data) {
        if (code == SAVE) {
            final Reply reply = saving;
            final byte[] bytes = toSave;
            saving = null;
            toSave = null;
            if (reply == null) return true;
            final Uri uri = data == null ? null : data.getData();
            if (status != Activity.RESULT_OK || uri == null || bytes == null) {
                reply.b(null);
                return true;
            }
            new Thread(() -> {
                Object answer = true;
                try (OutputStream out = host.getContentResolver().openOutputStream(uri, "wt")) {
                    if (out == null) throw new IOException();
                    out.write(bytes);
                } catch (Exception e) {
                    answer = "error";
                }
                final Object result = answer;
                main.post(() -> reply.b(result));
            }, "MusePlaylistSave").start();
            return true;
        }
        if (code != PICK) return false;
        final Reply reply = picking;
        picking = null;
        if (reply == null) return true;
        final Uri uri = data == null ? null : data.getData();
        if (status != Activity.RESULT_OK || uri == null) { reply.b(null); return true; }
        read(host, uri, reply);
        return true;
    }

    /** The file another app opened in Muse or shared to it, if the intent has one. */
    public static Uri incoming(Intent intent) {
        if (intent == null) return null;
        String action = intent.getAction();
        if (Intent.ACTION_VIEW.equals(action)) return intent.getData();
        if (Intent.ACTION_SEND.equals(action)) {
            Parcelable p = Build.VERSION.SDK_INT >= 33
                ? intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri.class)
                : intent.getParcelableExtra(Intent.EXTRA_STREAM);
            return p instanceof Uri ? (Uri) p : null;
        }
        return null;
    }

    /** Reads [uri] off the main thread: {text}, "big" or "error". */
    public static void read(Context host, Uri uri, Reply reply) {
        String scheme = uri.getScheme();
        if (!"content".equals(scheme) && !"file".equals(scheme)) { reply.b("error"); return; }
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
                    HashMap<String, Object> text = new HashMap<>();
                    text.put("text", new String(out.toByteArray(), StandardCharsets.UTF_8));
                    answer = text;
                }
            } catch (Exception e) {
                answer = "error";
            }
            final Object result = answer;
            main.post(() -> reply.b(result));
        }, "MusePlaylistFile").start();
    }
}
