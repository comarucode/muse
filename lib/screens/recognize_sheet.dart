import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../art.dart';
import '../data.dart';
import '../listening.dart';
import '../motion.dart';
import '../player.dart';
import '../recognize.dart';
import '../skin.dart';
import '../skin_icons.dart';
import '../theme.dart';
import 'actions.dart' show showMuseSheet;

/// «Что играет»: listens at once, says what the song is, plays it from
/// Muse's own sources. [onSearch] puts a name into the search field when
/// Muse has no copy of the song.
Future<void> showRecognize(
  BuildContext context, {
  ValueChanged<String>? onSearch,
  Listening? listening,
}) {
  Haptics.mediumImpact();
  unawaited(Recognizer.instance.load());
  return showMuseSheet(
    context,
    (_) => RecognizePanel(onSearch: onSearch, listening: listening),
  );
}

class RecognizePanel extends StatefulWidget {
  const RecognizePanel({super.key, this.onSearch, this.listening});
  final ValueChanged<String>? onSearch;
  final Listening? listening;

  @override
  State<RecognizePanel> createState() => _RecognizePanelState();
}

class _RecognizePanelState extends State<RecognizePanel> {
  late final Listening ear = widget.listening ?? Listening();
  Player? player;

  /// Muse was playing: it went quiet to let the microphone hear the room,
  /// and speaks again when the sheet closes without a new song.
  bool hushed = false, played = false;

  /// Looking for the heard song in Muse's sources; null once looked.
  Future<Track?>? finding;
  Heard? findingFor;

  @override
  void initState() {
    super.initState();
    ear.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    player = context
        .dependOnInheritedWidgetOfExactType<PlayerScope>()
        ?.notifier;
  }

  void _changed() {
    if (!mounted) return;
    if (ear.state == Hearing.found && ear.heard != findingFor) {
      Haptics.heavyImpact();
      findingFor = ear.heard;
      finding = Recognizer.playable(ear.heard!).catchError((_) => null);
    }
    setState(() {});
  }

  void _listen() {
    final p = player;
    if (p != null && p.playing && !hushed) {
      hushed = true;
      p.toggle();
    }
    finding = null;
    findingFor = null;
    unawaited(ear.start());
  }

  @override
  void dispose() {
    ear.removeListener(_changed);
    if (widget.listening == null) {
      ear.dispose();
    } else {
      unawaited(ear.stop());
    }
    final p = player;
    // Not while the tree is being torn down: the player tells its listeners.
    if (hushed && !played && p != null) {
      Future.microtask(() {
        if (!p.playing) p.toggle();
      });
    }
    super.dispose();
  }

  Future<void> _play(Heard h, {bool fromNow = false}) async {
    final p = player;
    final found = await (identical(h, findingFor) && finding != null
        ? finding!
        : Recognizer.playable(h).catchError((_) => null));
    if (!mounted) return;
    if (found == null || p == null) {
      Haptics.selectionClick();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Этой песни нет в источниках Muse')),
      );
      return;
    }
    Haptics.mediumImpact();
    played = true;
    final at = fromNow ? ear.songNow : Duration.zero;
    unawaited(
      p.play(
        found,
        [found],
        found.seconds > 0 && at.inSeconds < found.seconds - 5
            ? at
            : Duration.zero,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  void _search(Heard h) {
    Navigator.pop(context);
    widget.onSearch?.call('${h.artist} ${h.title}');
  }

  Future<void> _share(Heard h) async {
    final text =
        '${h.artist} — ${h.title}${h.link == null ? '' : '\n${h.link}'}';
    try {
      await const MethodChannel('muse/share').invokeMethod('text', text);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final history = Recognizer.instance;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(23, 0, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Что играет',
                  style: type(25, weight: 700, spacing: -1),
                ),
              ),
              IconButton(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.pop(context),
                icon: MIcon(CupertinoIcons.xmark, size: 19, color: dim),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 360),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(
                scale: Tween(begin: .94, end: 1.0).animate(a),
                child: c,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(
              key: ValueKey(switch (ear.state) {
                Hearing.idle || Hearing.asking => Hearing.listening,
                final s => s,
              }),
              child: switch (ear.state) {
                Hearing.found => _found(ear.heard!),
                Hearing.idle ||
                Hearing.asking ||
                Hearing.listening => _listening(),
                _ => _trouble(),
              },
            ),
          ),
        ),
        ListenableBuilder(
          listenable: history,
          builder: (_, _) {
            final rows = history.history
                .where((h) => h.key != ear.heard?.key)
                .take(20)
                .toList();
            if (rows.isEmpty) return const SizedBox(height: 8);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(23, 18, 23, 6),
                  child: Text(
                    'Узнанные раньше',
                    style: type(17, weight: 700, spacing: -.3),
                  ),
                ),
                for (final h in rows) _HeardRow(h, () => _play(h)),
                const SizedBox(height: 8),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _listening() {
    final s = ear.seconds;
    final hint = ear.state != Hearing.listening
        ? 'Включаю микрофон…'
        : s < 6
        ? 'Поднесите телефон ближе к музыке'
        : s < 10
        ? 'Ещё немного…'
        : 'Почти, ещё пару секунд';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
      child: Column(
        children: [
          GestureDetector(
            onTap: () {
              Haptics.selectionClick();
              unawaited(ear.stop());
              Navigator.pop(context);
            },
            child: SizedBox.square(
              dimension: 230,
              child: HearingOrb(
                level: ear.level,
                on: ear.state == Hearing.listening,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('Слушаю', style: type(22, weight: 700, spacing: -.5)),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: Text(
              hint,
              key: ValueKey(hint),
              textAlign: TextAlign.center,
              style: type(14, color: dim),
            ),
          ),
          const SizedBox(height: 14),
          _Progress(ear.seconds / Listening.limit),
        ],
      ),
    );
  }

  Widget _found(Heard h) {
    final side = math.min(MediaQuery.sizeOf(context).width - 120, 240.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Column(
        children: [
          Container(
            width: side,
            height: side,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: shade(.06),
              borderRadius: BorderRadius.circular(Skin.i.radius(22)),
              border: Border.all(color: shade(.1), width: .7),
            ),
            child: h.bigCover == null
                ? Center(
                    child: MIcon(
                      CupertinoIcons.music_note_2,
                      size: 48,
                      color: faint,
                    ),
                  )
                : Image(
                    image: CachedArt.ofSide(h.bigCover!, side),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(),
                  ),
          ),
          const SizedBox(height: 16),
          Text(
            h.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: type(24, weight: 700, spacing: -.6),
          ),
          const SizedBox(height: 2),
          Text(
            h.artist,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type(16, color: dim),
          ),
          if (h.details.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              h.details,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(13, color: faint),
            ),
          ],
          const SizedBox(height: 18),
          FutureBuilder<Track?>(
            future: finding,
            builder: (context, snap) {
              final looking = snap.connectionState != ConnectionState.done;
              final none = !looking && snap.data == null;
              final at = ear.songNow;
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _Pill(
                          looking
                              ? null
                              : none
                              ? CupertinoIcons.search
                              : CupertinoIcons.play_fill,
                          looking
                              ? 'Ищу в источниках'
                              : none
                              ? 'Искать в Muse'
                              : 'Слушать',
                          filled: true,
                          onTap: looking
                              ? null
                              : none
                              ? (widget.onSearch == null
                                    ? null
                                    : () => _search(h))
                              : () => _play(h),
                        ),
                      ),
                      if (!looking && !none && at.inSeconds > 5) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Pill(
                            CupertinoIcons.forward_end_alt,
                            'С ${songClock(at)}',
                            onTap: () => _play(h, fromNow: true),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (none)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'В источниках Muse этой песни не нашлось',
                        style: type(12.5, color: dim),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Pill(
                  CupertinoIcons.arrow_counterclockwise,
                  'Ещё раз',
                  onTap: _listen,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Pill(
                  CupertinoIcons.share,
                  'Поделиться',
                  onTap: () => unawaited(_share(h)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _trouble() {
    final (icon, title, hint, action, tap) = switch (ear.state) {
      Hearing.denied => (
        CupertinoIcons.mic_slash,
        'Нужен микрофон',
        'Muse слушает несколько секунд и отправляет только отпечаток звука, '
            'не запись',
        'Разрешить',
        _listen,
      ),
      Hearing.never => (
        CupertinoIcons.mic_slash,
        'Микрофон выключен',
        '${Platform.isIOS ? 'iPhone' : 'Android'} больше не спрашивает. '
            'Включите микрофон для Muse в настройках приложения',
        'Открыть настройки',
        () => unawaited(ear.openSettings()),
      ),
      Hearing.busy => (
        CupertinoIcons.mic,
        'Микрофон занят',
        'Его держит другое приложение или звонок',
        'Ещё раз',
        _listen,
      ),
      Hearing.offline => (
        CupertinoIcons.wifi_slash,
        'Нет ответа',
        'Shazam не отвечает. Проверьте интернет',
        'Ещё раз',
        _listen,
      ),
      _ => (
        CupertinoIcons.music_note_2,
        'Не узнали',
        'Слишком тихо, слишком шумно или этой записи нет в базе Shazam',
        'Ещё раз',
        _listen,
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: shade(.16)),
            ),
            child: MIcon(icon, size: 32, color: dim),
          ),
          const SizedBox(height: 16),
          Text(title, style: type(22, weight: 700, spacing: -.5)),
          const SizedBox(height: 4),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: type(14, color: dim),
          ),
          const SizedBox(height: 18),
          _Pill(CupertinoIcons.mic_fill, action, filled: true, onTap: tap),
        ],
      ),
    );
  }
}

String songClock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Rings that breathe with what the microphone hears, around one glyph.
class HearingOrb extends StatefulWidget {
  const HearingOrb({super.key, required this.level, required this.on});
  final double level;
  final bool on;

  @override
  State<HearingOrb> createState() => _HearingOrbState();
}

class _HearingOrbState extends State<HearingOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();
  double shown = 0;

  @override
  void dispose() {
    time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: time,
    builder: (_, _) {
      shown += (widget.level - shown) * .18;
      return CustomPaint(
        painter: _OrbPainter(time.value, shown, widget.on, accent),
        child: Center(
          child: Transform.scale(
            scale: 1 + .06 * shown,
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              child: SkinGlyph(
                id: 'recognize',
                original: appIcon('recognize')!.glyph,
                size: 44,
                color: onAccent,
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.t, this.level, this.on, this.color);
  final double t, level;
  final bool on;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const core = 56.0;
    final room = size.shortestSide / 2 - core;
    // Three rings leave the core in turn and fade on the way out.
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1;
      final r = core + room * Curves.easeOut.transform(p) * (.55 + .45 * level);
      final a = (1 - p) * (on ? .26 + .5 * level : .12);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 + 2.2 * level * (1 - p)
          ..color = color.withValues(alpha: a.clamp(0, 1)),
      );
    }
    // A soft halo the size of the sound.
    canvas.drawCircle(
      c,
      core + 10 + 26 * level,
      Paint()
        ..color = color.withValues(alpha: .08 + .14 * level)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.t != t || old.level != level || old.on != on || old.color != color;
}

class _Progress extends StatelessWidget {
  const _Progress(this.value);
  final double value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 140,
    height: 3,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: Stack(
        children: [
          Container(color: shade(.12)),
          AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 160),
            widthFactor: value.clamp(0, 1),
            child: Container(color: dim),
          ),
        ],
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.label, {this.onTap, this.filled = false});
  final IconData? icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? ink : white;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Pressable(
        onTap: () {
          if (onTap == null) return;
          Haptics.selectionClick();
          onTap!();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: filled ? white : ink,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: filled ? white : shade(.251)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon == null)
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                )
              else
                MIcon(icon!, size: 16, color: fg),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(15, weight: 650, color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeardRow extends StatelessWidget {
  const _HeardRow(this.h, this.onTap);
  final Heard h;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final when = h.at;
    return Pressable(
      onTap: onTap,
      onLongPress: () {
        Haptics.mediumImpact();
        Recognizer.instance.forget(h);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: shade(.06),
                borderRadius: BorderRadius.circular(Skin.i.radius(10)),
              ),
              child: h.cover == null
                  ? MIcon(CupertinoIcons.music_note, size: 18, color: faint)
                  : Image(
                      image: CachedArt.ofSide(h.cover!, 46),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    h.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(15.5, weight: 600),
                  ),
                  Text(
                    h.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(13, color: dim),
                  ),
                ],
              ),
            ),
            if (when != null) Text(_ago(when), style: type(12, color: faint)),
          ],
        ),
      ),
    );
  }

  static String _ago(DateTime at) {
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'только что';
    if (d.inHours < 1) return '${d.inMinutes} мин';
    if (d.inDays < 1) return '${d.inHours} ч';
    if (d.inDays < 7) return '${d.inDays} дн';
    const months = [
      'янв', 'фев', 'мар', 'апр', 'мая', 'июн', //
      'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
    ];
    return '${at.day} ${months[at.month - 1]}';
  }
}
