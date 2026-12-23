import 'screens/wave_style.dart';
import 'home_widgets.dart';
import 'downloads.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'art.dart';
import 'cover.dart';
import 'native_http.dart';
import 'store.dart';
import 'taste.dart';
import 'orb.dart';
import 'streaming.dart';
import 'data.dart';
import 'lyrics.dart';
import 'output.dart';
import 'intro.dart';
import 'media.dart';
import 'accounts.dart';
import 'playlists.dart';
import 'glass.dart';
import 'player.dart';
import 'shell.dart';
import 'sound.dart';
import 'skin.dart';
import 'theme.dart';

/// Android reports "transition animation scale = 0" (a common speed-up in
/// developer options) as "disable animations", which makes Flutter finish every
/// animation almost instantly. Muse is built around motion, so it ignores that
/// flag. If an in-app "reduce motion" switch is added later, hook it in here.
class MuseBinding extends WidgetsFlutterBinding {
  @override
  bool get disableAnimations => false;
}

Future<void> main() async {
  MuseBinding();
  WidgetsFlutterBinding.ensureInitialized();
  // The iPhone's own networking for every request (lib/native_http.dart).
  if (Platform.isIOS) HttpOverrides.global = NativeHttpOverrides();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // Colours, fonts and icons of the user's theme, before anything is drawn.
  await Skin.i.load();
  await Glass.warmUp();
  await Cover.warmUp();
  await Orb.warmUp();
  await WaveStyle.load();
  // Open with the last catalogue and refresh it behind the screen. Only the
  // very first launch has to wait for the network.
  final downloads = Downloads.instance;
  try {
    await downloads.init();
  } catch (e) {
    debugPrint("muse: offline storage unavailable: $e");
  }
  await Accounts.instance.load();
  await Source.load();
  final repository = LiveRepository();
  final cached = await repository.cached();
  // The very first launch needs the network: say so until it answers.
  final first =
      downloads.saved.isNotEmpty && (cached == null || downloads.offline)
      ? LiveRepository.build(downloads.saved.values.toList())
      : cached ?? await _firstCatalog(repository);
  final catalog = ValueNotifier(first);
  // Bake the first covers before the first frame so nothing pops in.
  await Future.wait([
    for (final t in first.tracks.take(10)) CoverCache.load(t.cover, t.id),
  ]);
  await Taste.instance.load();
  await Sound.instance.load();
  await Playlists.instance.load();

  await LyricsPrefs.instance.load();
  unawaited(AudioOutput.instance.refresh());
  final saved = await Store.read('likes');
  final player = Player(first.tracks, liked: Track.listFrom(saved))
    ..onArtwork = (url) => CachedArt.of(url).resolve(ImageConfiguration.empty);
  player.restoreVolume(await Store.read('music_level'));
  player.restore(await Store.read('session'));
  // The song left from last time is the likeliest first tap.
  if (player.current.live &&
      !downloads.offline &&
      !downloads.saved.containsKey(player.current.id))
    Streaming.prefetch(player.current);
  try {
    await MediaControls.attach(player);
  } catch (e) {
    debugPrint('muse: no system media controls: $e');
  }
  runApp(MuseApp(catalog: catalog, player: player, intro: Skin.i.intro));
  unawaited(HomeWidgets(player).start());
  if (cached != null && !downloads.offline) {
    final fresh = await repository.fetch();
    if (fresh != null) catalog.value = fresh;
  }
}

/// Shows the name while the first catalogue loads, and an honest "no
/// connection" with a retry button if it does not.
Future<Catalog> _firstCatalog(LiveRepository repository) async {
  while (true) {
    runApp(const _Splash());
    Catalog? got;
    try {
      got = await repository.fetch().timeout(const Duration(seconds: 25));
    } catch (e) {
      debugPrint('muse: first load failed: $e');
    }
    if (got != null) return got;
    final again = Completer<void>();
    runApp(_Splash(onRetry: again.complete));
    await again.future;
  }
}

class _Splash extends StatelessWidget {
  const _Splash({this.onRetry});

  /// Set when loading failed.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: ink,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: TweenAnimationBuilder(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, child) => Opacity(opacity: v, child: child),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Muse', style: type(44, weight: 800, spacing: -1.8)),
              if (onRetry != null) ...[
                const SizedBox(height: 14),
                Text('Нет связи с сервером', style: type(15, color: dim)),
                const SizedBox(height: 28),
                GestureDetector(
                  onTap: onRetry,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 30,
                      vertical: 15,
                    ),
                    decoration: BoxDecoration(
                      color: white,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Text(
                      'Повторить',
                      style: type(15.5, weight: 700, color: ink),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class MuseApp extends StatelessWidget {
  const MuseApp({
    super.key,
    this.intro = false,
    required this.catalog,
    required this.player,
    this.home,
  });

  final ValueNotifier<Catalog> catalog;
  final Player player;
  final Widget? home;

  /// Whether to play the opening animation (a real launch).
  final bool intro;

  @override
  Widget build(BuildContext context) => PlayerScope(
    player: player,
    child: ListenableBuilder(
      listenable: Skin.i,
      builder: (context, _) => _app(context),
    ),
  );

  Widget _app(BuildContext context) => MaterialApp(
    // Follow the system's text size, but not so far that rows and the
    // player controls no longer fit.
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: intro ? Intro(child: child!) : child!,
    ),
    title: 'Muse',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Skin.i.light ? Brightness.light : Brightness.dark,
      fontFamily: Skin.i.family,
      scaffoldBackgroundColor: ink,
      canvasColor: panel,
      colorScheme:
          (Skin.i.light ? const ColorScheme.light() : const ColorScheme.dark())
              .copyWith(
                primary: accent,
                onPrimary: onAccent,
                secondary: accent,
                onSecondary: onAccent,
                surface: ink,
                onSurface: white,
              ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: .35),
        selectionHandleColor: accent,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: tone(.16),
        contentTextStyle: type(14),
        actionTextColor: accent,
      ),
      splashColor: shade(0.078),
      highlightColor: shade(0.039),
    ),
    home:
        home ??
        ValueListenableBuilder(
          valueListenable: catalog,
          builder: (_, value, _) => Shell(
            value,
            onRefresh: () async {
              final fresh = await LiveRepository().fetch();
              if (fresh != null) catalog.value = fresh;
              Taste.instance.refresh(player.likedTracks);
            },
          ),
        ),
  );
}
