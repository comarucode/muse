package dev.muse.muse;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.media.MediaMetadataRetriever;
import android.media.MediaMuxer;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.*;

/**
 * Lets the user pick their own audio files (any format the phone can play:
 * MP3, FLAC, M4A/AAC, OGG/Opus, WAV, AMR...), copies them into the app's
 * files and reads their tags and embedded cover. From a video only the
 * sound is kept: AAC and Opus/Vorbis tracks are copied as they are, any other
 * codec is decoded and encoded again as AAC.
 */
public final class AudioImport {
    public interface Reply { void b(Object value); }
    public interface Progress { void b(int done, int total, int percent); }
    private interface Tick { void at(long us, long duration); }
    private static final int REQUEST = 0x4d41;
    private static final long LIMIT = 1L << 30; // 1 GB a file
    private static Reply pending;
    private static Progress progress;
    private static String target;

    public static void pick(Activity host, String dir, boolean video, Progress step, Reply reply) {
        if (pending != null) { reply.b(null); return; }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        if (video) {
            intent.setType("video/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{
                "video/*", "application/x-matroska"});
        } else {
            intent.setType("*/*");
            // Some providers label audio oddly (FLAC as application/x-flac, M4A
            // as video/mp4, OGG as application/ogg): ask for all of them.
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{
                "audio/*", "application/ogg", "application/x-flac", "application/flac",
                "video/mp4", "application/x-matroska", "video/webm", "application/octet-stream"});
        }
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
                final int before = done;
                final int[] shown = {-1};
                Tick tick = (us, duration) -> {
                    if (step == null || duration <= 0) return;
                    int p = (int) Math.max(0, Math.min(99, us * 100 / duration));
                    if (p == shown[0]) return;
                    shown[0] = p;
                    main.post(() -> step.b(before, uris.size(), p));
                };
                out.add(read(host, uri, folder, tick));
                final int n = ++done;
                if (step != null) main.post(() -> step.b(n, uris.size(), 0));
            }
            main.post(() -> reply.b(out));
        }, "MuseImport").start();
        return true;
    }

    private static Map<String, Object> read(Activity host, Uri uri, File folder, Tick tick) {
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
        // A file with a picture track is a video: keep only its sound.
        MediaExtractor probe = new MediaExtractor();
        boolean video = false;
        try {
            probe.setDataSource(host, uri, null);
            for (int i = 0; i < probe.getTrackCount(); i++) {
                String mime = probe.getTrackFormat(i).getString(MediaFormat.KEY_MIME);
                if (mime != null && mime.startsWith("video/")) video = true;
            }
        } catch (Exception ignored) {
            // Not something the extractor knows: copy it and let the checks decide.
        }
        if (video) {
            try {
                return fromVideo(host, uri, probe, folder, stem, m, tick);
            } finally {
                probe.release();
            }
        }
        probe.release();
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

    /** Takes the sound out of a video into [folder]/[stem].audio. */
    private static Map<String, Object> fromVideo(Activity host, Uri uri, MediaExtractor ex,
                                                 File folder, String stem, Map<String, Object> m, Tick tick) {
        File audio = new File(folder, stem + ".audio");
        try {
            int track = -1;
            MediaFormat format = null;
            for (int i = 0; i < ex.getTrackCount(); i++) {
                MediaFormat f = ex.getTrackFormat(i);
                String mime = f.getString(MediaFormat.KEY_MIME);
                if (mime != null && mime.startsWith("audio/")) { track = i; format = f; break; }
            }
            if (track < 0) throw new IOException("silent");
            ex.selectTrack(track);
            String mime = format.getString(MediaFormat.KEY_MIME);
            long duration = format.containsKey(MediaFormat.KEY_DURATION)
                ? format.getLong(MediaFormat.KEY_DURATION) : 0;
            String kept = null;
            if ("audio/mp4a-latm".equals(mime)) {
                remux(ex, format, audio, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4, duration, tick);
                kept = "audio/aac";
            } else if ("audio/opus".equals(mime) || "audio/vorbis".equals(mime)) {
                try {
                    remux(ex, format, audio, MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM, duration, tick);
                    kept = mime;
                } catch (IOException e) {
                    if ("big".equals(e.getMessage())) throw e;
                    audio.delete();
                    ex.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
                } catch (RuntimeException e) {
                    // Older phones cannot put Opus into WebM: encode it instead.
                    audio.delete();
                    ex.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
                }
            }
            if (kept == null) {
                transcode(ex, format, audio, duration, tick);
                kept = "audio/aac";
                m.put("converted", true);
            }
            if (audio.length() == 0) throw new IOException("audio");
            m.put("video", true);
            m.put("mime", kept);
            m.put("bytes", audio.length());
            m.put("path", audio.getAbsolutePath());
            long ms = duration / 1000;
            MediaMetadataRetriever r = new MediaMetadataRetriever();
            try {
                r.setDataSource(host, uri);
                String d = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
                if (d != null) ms = Long.parseLong(d);
                put(m, "title", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE));
                put(m, "artist", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST));
                put(m, "album", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM));
                put(m, "genre", r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_GENRE));
                // The cover is a frame from a third of the way in, cut square.
                Bitmap frame = null;
                byte[] pic = r.getEmbeddedPicture();
                if (pic != null) frame = BitmapFactory.decodeByteArray(pic, 0, pic.length);
                if (frame == null && ms > 0) {
                    frame = r.getFrameAtTime(ms * 1000 / 3, MediaMetadataRetriever.OPTION_CLOSEST_SYNC);
                }
                if (frame != null) {
                    int side = Math.min(frame.getWidth(), frame.getHeight());
                    Bitmap square = Bitmap.createBitmap(frame,
                        (frame.getWidth() - side) / 2, (frame.getHeight() - side) / 2, side, side);
                    if (side > 800) square = Bitmap.createScaledBitmap(square, 800, 800, true);
                    File art = new File(folder, stem + ".jpg");
                    try (OutputStream os = new FileOutputStream(art)) {
                        square.compress(Bitmap.CompressFormat.JPEG, 88, os);
                    }
                    m.put("art", art.getAbsolutePath());
                }
            } catch (Exception ignored) {
                // Tags and a picture are a bonus; the sound is already out.
            } finally {
                try { r.release(); } catch (Exception ignored) {}
            }
            if (ms <= 0) throw new IOException("audio");
            m.put("ms", ms);
        } catch (Exception e) {
            audio.delete();
            String why = e.getMessage();
            m.put("error", "big".equals(why) ? "big" : "silent".equals(why) ? "silent" : "read");
            m.remove("path");
        }
        return m;
    }

    /** Copies one compressed track into a new container, untouched. */
    private static void remux(MediaExtractor ex, MediaFormat format, File out, int container,
                              long duration, Tick tick) throws IOException {
        MediaMuxer mux = new MediaMuxer(out.getAbsolutePath(), container);
        boolean started = false;
        try {
            int track = mux.addTrack(format);
            mux.start();
            started = true;
            int cap = 1 << 20;
            if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                cap = Math.max(cap, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE));
            }
            ByteBuffer buf = ByteBuffer.allocateDirect(cap);
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            long written = 0;
            while (true) {
                buf.clear();
                int n = ex.readSampleData(buf, 0);
                if (n < 0) break;
                long at = ex.getSampleTime();
                int flags = (ex.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_SYNC) != 0
                    ? MediaCodec.BUFFER_FLAG_KEY_FRAME : 0;
                info.set(0, n, Math.max(0, at), flags);
                mux.writeSampleData(track, buf, info);
                written += n;
                if (written > LIMIT) throw new IOException("big");
                tick.at(at, duration);
                ex.advance();
            }
        } finally {
            if (started) {
                try { mux.stop(); } catch (RuntimeException ignored) {}
            }
            try { mux.release(); } catch (RuntimeException ignored) {}
        }
    }

    /** Decodes any track the phone can read and writes it again as AAC. */
    private static void transcode(MediaExtractor ex, MediaFormat format, File out,
                                  long duration, Tick tick) throws IOException {
        MediaCodec dec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME));
        MediaCodec enc = null;
        MediaMuxer mux = new MediaMuxer(out.getAbsolutePath(), MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
        boolean muxing = false;
        try {
            dec.configure(format, null, null, 0);
            dec.start();
            int rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE);
            int channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            int outChannels = Math.min(channels, 2);
            boolean inputDone = false, decodeDone = false, endSent = false;
            ByteBuffer pending = null;
            long frames = 0, written = 0;
            int track = -1;
            MediaCodec.BufferInfo di = new MediaCodec.BufferInfo(), ei = new MediaCodec.BufferInfo();
            while (true) {
                if (!inputDone) {
                    int i = dec.dequeueInputBuffer(2000);
                    if (i >= 0) {
                        ByteBuffer b = dec.getInputBuffer(i);
                        int n = ex.readSampleData(b, 0);
                        if (n < 0) {
                            dec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                            inputDone = true;
                        } else {
                            long at = Math.max(0, ex.getSampleTime());
                            dec.queueInputBuffer(i, 0, n, at, 0);
                            tick.at(at, duration);
                            ex.advance();
                        }
                    }
                }
                if (pending == null && !decodeDone) {
                    int o = dec.dequeueOutputBuffer(di, 2000);
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        MediaFormat f = dec.getOutputFormat();
                        rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE);
                        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                        if (f.containsKey(MediaFormat.KEY_PCM_ENCODING)
                            && f.getInteger(MediaFormat.KEY_PCM_ENCODING) != android.media.AudioFormat.ENCODING_PCM_16BIT) {
                            throw new IOException("pcm");
                        }
                    } else if (o >= 0) {
                        if (enc == null) {
                            outChannels = Math.min(channels, 2);
                            MediaFormat f = MediaFormat.createAudioFormat("audio/mp4a-latm", rate, outChannels);
                            f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC);
                            f.setInteger(MediaFormat.KEY_BIT_RATE, outChannels == 1 ? 128000 : 192000);
                            f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 1 << 16);
                            enc = MediaCodec.createEncoderByType("audio/mp4a-latm");
                            enc.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
                            enc.start();
                        }
                        ByteBuffer b = dec.getOutputBuffer(o);
                        if (b != null && di.size > 0) {
                            b.position(di.offset);
                            b.limit(di.offset + di.size);
                            pending = downmix(b, channels, outChannels);
                        }
                        dec.releaseOutputBuffer(o, false);
                        if ((di.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) decodeDone = true;
                        if (pending != null && !pending.hasRemaining()) pending = null;
                    }
                }
                if (enc == null) {
                    if (decodeDone) throw new IOException("audio");
                    continue;
                }
                if (!endSent && (pending != null || decodeDone)) {
                    int i = enc.dequeueInputBuffer(2000);
                    if (i >= 0) {
                        long pts = frames * 1000000L / rate;
                        if (pending != null) {
                            ByteBuffer b = enc.getInputBuffer(i);
                            b.clear();
                            int frame = 2 * outChannels;
                            int n = Math.min(b.remaining(), pending.remaining());
                            n -= n % frame;
                            ByteBuffer part = pending.duplicate();
                            part.limit(part.position() + n);
                            b.put(part);
                            pending.position(pending.position() + n);
                            frames += n / frame;
                            enc.queueInputBuffer(i, 0, n, pts, 0);
                            if (pending.remaining() < frame) pending = null;
                        } else {
                            enc.queueInputBuffer(i, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                            endSent = true;
                        }
                    }
                }
                int o = enc.dequeueOutputBuffer(ei, 2000);
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = mux.addTrack(enc.getOutputFormat());
                    mux.start();
                    muxing = true;
                } else if (o >= 0) {
                    ByteBuffer b = enc.getOutputBuffer(o);
                    if ((ei.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) ei.size = 0;
                    if (b != null && ei.size > 0 && muxing) {
                        b.position(ei.offset);
                        b.limit(ei.offset + ei.size);
                        mux.writeSampleData(track, b, ei);
                        written += ei.size;
                        if (written > LIMIT) throw new IOException("big");
                    }
                    enc.releaseOutputBuffer(o, false);
                    if ((ei.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
                }
            }
        } finally {
            try { dec.stop(); } catch (RuntimeException ignored) {}
            dec.release();
            if (enc != null) {
                try { enc.stop(); } catch (RuntimeException ignored) {}
                enc.release();
            }
            if (muxing) {
                try { mux.stop(); } catch (RuntimeException ignored) {}
            }
            try { mux.release(); } catch (RuntimeException ignored) {}
        }
    }

    /** 16-bit PCM with any number of channels, keeping the front left and right. */
    private static ByteBuffer downmix(ByteBuffer in, int channels, int out) {
        ByteBuffer src = in.slice().order(ByteOrder.nativeOrder());
        if (channels == out) {
            ByteBuffer copy = ByteBuffer.allocate(src.remaining()).order(ByteOrder.nativeOrder());
            copy.put(src);
            copy.flip();
            return copy;
        }
        int frames = src.remaining() / (2 * channels);
        ByteBuffer copy = ByteBuffer.allocate(frames * 2 * out).order(ByteOrder.nativeOrder());
        for (int f = 0; f < frames; f++) {
            for (int c = 0; c < out; c++) copy.putShort(src.getShort((f * channels + c) * 2));
        }
        copy.flip();
        return copy;
    }

    private static void put(Map<String, Object> m, String key, String value) {
        if (value != null && !value.trim().isEmpty()) m.put(key, value.trim());
    }
}
