import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'deck.dart';
import 'deck_specs.dart';
import 'player.dart';
import 'store.dart';

/// RemoteViews hosts the image and the system click targets separately.
/// Only render layouts placed on the launcher.
class HomeWidgets {
  final Player player;
  HomeWidgets(this.player);
  late Directory dir;
  Set<int> active = {};
  Timer? clock, fallback;
  bool rendering = false, pending = false;
  ui.Image? cover;
  String? url;
  Object? last;
  File path(String name) => File('${dir.path}/$name');
  Future<void> start() async {
    if (Platform.isIOS) return startIos();
    if (!Platform.isAndroid) return;
    try {
      final root = await Store.channel.invokeMethod<String>('filesDir');
      if (root == null) return;
      dir = await Directory('$root/deck').create(recursive: true);
      try {
        dir.watch().listen(
          (event) {
            if (event.path.contains('/cmd') || event.path.contains('/active'))
              scan();
          },
          onError: (_) => poll(),
          onDone: poll,
        );
      } catch (_) {
        poll();
      }
      player.addListener(update);
      scan();
      await path('ready').writeAsString('ok');
    } catch (e) {
      debugPrint('widgets: $e');
    }
  }

  /// The iPhone: the frames go to the App Group folder the WidgetKit
  /// extension reads, the widget's buttons drop the same cmd files there,
  /// and which designs are on the home screen comes from WidgetCenter.
  Future<void> startIos() async {
    try {
      final root = await Store.channel.invokeMethod<String>('deckDir');
      if (root == null) return;
      dir = await Directory(root).create(recursive: true);
      player.addListener(update);
      await placed();
      Timer.periodic(const Duration(seconds: 20), (_) => placed());
      poll();
      await path('ready').writeAsString('ok');
    } catch (e) {
      debugPrint('widgets: $e');
    }
  }

  /// Writes the designs placed on the home screen into `active`.
  Future<void> placed() async {
    try {
      final got = await Store.channel.invokeListMethod<int>('deckActive');
      final text = (got ?? const <int>[]).join(',');
      final file = path('active');
      if (!file.existsSync() || file.readAsStringSync() != text) {
        await file.writeAsString(text);
      }
    } catch (_) {}
  }

  Object? shown;
  DateTime shownAt = DateTime(2000);

  /// Asks WidgetKit to redraw: at once for a new song, a pause or a like,
  /// at most once a minute for the progress line (iOS rations redraws).
  void reload() {
    final t = player.current;
    final look = (
      t.id,
      player.playing,
      player.isLiked(t),
      player.shuffle,
      player.repeat,
    );
    final now = DateTime.now();
    if (look == shown && now.difference(shownAt).inSeconds < 60) return;
    shown = look;
    shownAt = now;
    Store.channel.invokeMethod<void>('deckReload').catchError((_) {});
  }

  void poll() {
    fallback ??= Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => scan(),
    );
  }

  void scan() {
    try {
      final file = path('active');
      if (file.existsSync()) {
        final designsNow = file
            .readAsStringSync()
            .split(',')
            .map(int.tryParse)
            .whereType<int>()
            .where((i) => i >= 0 && i < designs.length)
            .toSet();
        if (!setEquals(designsNow, active)) {
          active = designsNow;
          last = null;
          update();
        }
      }
      final commands =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.startsWith('${dir.path}/cmd'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in commands) {
        if (!f.existsSync()) continue;
        final age = DateTime.now().difference(f.lastModifiedSync());
        f.deleteSync();
        if (age.inSeconds > 90) continue;
        switch (f.path.substring(f.path.length - 1)) {
          case 'p':
            player.toggle();
          case 'b':
            player.previous();
          case 'n':
            player.skip(1);
          case 'r':
            player.toggleRepeat();
          case 's':
            player.toggleShuffle();
          case 'l':
            player.like(player.current);
        }
      }
    } catch (e) {
      debugPrint('widget command: $e');
    }
  }

  Future<void> artwork(String key) async {
    try {
      final f = key.startsWith('file://')
          ? File(Uri.parse(key).toFilePath())
          : await DefaultCacheManager().getSingleFile(key);
      if (url != key) return;
      final codec = await ui.instantiateImageCodec(
        await f.readAsBytes(),
        targetWidth: 640,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (url != key) {
        frame.image.dispose();
        return;
      }
      cover = frame.image;
      last = null;
      update();
    } catch (_) {}
  }

  void update() {
    if (active.isEmpty || !player.playing) {
      clock?.cancel();
      clock = null;
    } else {
      clock ??= Timer.periodic(const Duration(seconds: 5), (_) => update());
    }
    if (active.isEmpty) {
      url = null;
      cover?.dispose();
      cover = null;
      return;
    }
    final t = player.current;
    if (t.art != url) {
      url = t.art;
      cover?.dispose();
      cover = null;
      if (url != null) unawaited(artwork(url!));
    }
    final time = player.position.inSeconds;
    final next = active.contains(11)
        ? player.upcoming
              .skip(1)
              .take(2)
              .map((t) => '${t.title} · ${t.artist}')
              .toList()
        : <String>[];
    final mark = (
      t.id,
      player.playing,
      player.isLiked(t),
      player.shuffle,
      player.repeat,
      player.duration.inSeconds,
      player.playing ? time ~/ 5 : time,
      next.join('|'),
    );
    if (mark == last) return;
    last = mark;
    pending = true;
    if (!rendering) unawaited(render());
  }

  Future<void> render() async {
    rendering = true;
    try {
      while (pending) {
        pending = false;
        final t = player.current;
        final art = DeckArt(
          t.title,
          t.artist,
          player.upcoming
              .skip(1)
              .take(2)
              .map((x) => '${x.title} · ${x.artist}')
              .toList(),
          player.progress.clamp(0, 1),
          player.duration.inSeconds,
          player.playing,
          player.isLiked(t),
          player.shuffle,
          player.repeat,
          cover?.clone(),
        );
        try {
          for (final i in active) {
            if (pending) break;
            final img = await art.draw(i);
            try {
              final bytes = await img.toByteData(
                format: ui.ImageByteFormat.png,
              );
              if (bytes != null && !pending) {
                final tmp = path('frame$i.tmp');
                await tmp.writeAsBytes(bytes.buffer.asUint8List());
                await tmp.rename(path('frame$i.png').path);
              }
            } finally {
              img.dispose();
            }
          }
        } finally {
          art.image?.dispose();
        }
      }
      if (Platform.isIOS) reload();
    } catch (e) {
      last = null;
      debugPrint('widget image: $e');
    } finally {
      rendering = false;
    }
  }
}
