package dev.muse.muse;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import java.io.*;
import java.util.*;

/**
 * Lets the user pick their own audio files (any format the phone can play:
 * MP3, FLAC, M4A/AAC, OGG/Opus, WAV, AMR...), copies them into the app's
 * files and reads their tags and embedded cover.
 */
public final class AudioImport {
    public interface Reply { void b(Object value); }
    public interface Progress { void b(int done, int total); }
    private static final int REQUEST = 0x4d41;
    private static final long LIMIT = 1L << 30; // 1 GB a file
    private static Reply pending;
    private static Progress progress;
    private static String target;

    public static void pick(Activity host, String dir, Progress step, Reply reply) {
        if (pending != null) { reply.b(null); return; }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        // Some providers label audio oddly (FLAC as application/x-flac, M4A as
        // video/mp4, OGG as application/ogg): ask for all of them.
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{
            "audio/*", "application/ogg", "application/x-flac", "application/flac",
            "video/mp4", "application/x-matroska", "video/webm", "application/octet-stream"});
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        pending = reply;
        progress = step;
        target = dir;
        try { host.startActivityForResult(intent, REQUEST); }
        catch (RuntimeException e) { pending = null; reply.b("error"); }
    }

    public static boolean result(Activity host, int code, int status, Intent data) {
        if (code != REQUEST) return false;
        final Reply reply = pending;
        final Progress step = progress;
        final String dir = target;
        pending = null;
        progress = null;
        if (reply == null) return true;
        final List<Uri> uris = new ArrayList<>();
        if (status == Activity.RESULT_OK && data != null) {
            ClipData clip = data.getClipData();
            if (clip != null) {
                for (int i = 0; i < clip.getItemCount(); i++) uris.add(clip.getItemAt(i).getUri());
            } else if (data.getData() != null) {
                uris.add(data.getData());
            }
        }
        if (uris.isEmpty()) { reply.b(null); return true; }
        final Handler main = new Handler(Looper.getMainLooper());
        new Thread(() -> {
            List<Map<String, Object>> out = new ArrayList<>();
            File folder = new File(dir);
            folder.mkdirs();
            int done = 0;
            for (Uri uri : uris) {
                out.add(read(host, uri, folder));
                final int n = ++done;
                if (step != null) main.post(() -> step.b(n, uris.size()));
            }
            main.post(() -> reply.b(out));
        }, "MuseImport").start();
        return true;
    }

    private static Map<String, Object> read(Activity host, Uri uri, File folder) {
        Map<String, Object> m = new HashMap<>();
        String name = "audio";
        long size = -1;
        try (Cursor c = host.getContentResolver().query(uri, null, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                int s = c.getColumnIndex(OpenableColumns.SIZE);
                if (n >= 0 && c.getString(n) != null) name = c.getString(n);
                if (s >= 0 && !c.isNull(s)) size = c.getLong(s);
            }
        } catch (Exception ignored) {}
        m.put("name", name);
        String stem = UUID.randomUUID().toString();
        File audio = new File(folder, stem + ".audio");
        try {
            if (size > LIMIT) throw new IOException("big");
            long total = 0;
            try (InputStream in = host.getContentResolver().openInputStream(uri);
                 OutputStream os = new FileOutputStream(audio)) {
                if (in == null) throw new IOException("open");
                byte[] buf = new byte[1 << 16];
                int n;
                while ((n = in.read(buf)) != -1) {
                    total += n;
                    if (total > LIMIT) throw new IOException("big");
                    os.write(buf, 0, n);
                }
            }
            MediaMetadataRetriever r = new MediaMetadataRetriever();
            try {
                r.setDataSource(audio.getAbsolutePath());
                String ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
                String hasAudio = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO);
                if (ms == null || Long.parseLong(ms) <= 0 || "no".equals(hasAudio)) throw new IOException("audio");
                m.put("ms", Long.parseLong(ms));
                put(m, "title", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE));
                put(m, "artist", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST));
                put(m, "albumArtist", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST));
                put(m, "album", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM));
                put(m, "genre", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_GENRE));
                put(m, "mime", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE));
                put(m, "bitrate", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE));
                byte[] pic = r.getEmbeddedPicture();
                if (pic != null) {
                    Bitmap bmp = BitmapFactory.decodeByteArray(pic, 0, pic.length);
                    if (bmp != null) {
                        int side = Math.max(bmp.getWidth(), bmp.getHeight());
                        if (side > 1000) {
                            float k = 1000f / side;
                            bmp = Bitmap.createScaledBitmap(bmp,
                                Math.round(bmp.getWidth() * k), Math.round(bmp.getHeight() * k), true);
                        }
                        File art = new File(folder, stem + ".jpg");
                        try (OutputStream os = new FileOutputStream(art)) {
                            bmp.compress(Bitmap.CompressFormat.JPEG, 90, os);
                        }
                        m.put("art", art.getAbsolutePath());
                    }
                }
            } finally {
                try { r.release(); } catch (Exception ignored) {}
            }
            m.put("path", audio.getAbsolutePath());
            m.put("bytes", total);
        } catch (Exception e) {
            audio.delete();
            m.put("error", "big".equals(e.getMessage()) ? "big" : "audio".equals(e.getMessage()) ? "notAudio" : "read");
        }
        return m;
    }

    private static void put(Map<String, Object> m, String key, String value) {
        if (value != null && !value.trim().isEmpty()) m.put(key, value.trim());
    }
}
