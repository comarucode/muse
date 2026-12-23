import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'recognize_sheet.dart' show showRecognize;

import '../data.dart';
import '../glass.dart';
import '../motion.dart';
import '../store.dart';
import '../streaming.dart';
import '../skin_icons.dart' show SkinGlyph, iconPaint;
import '../theme.dart';
import '../widgets.dart';
import 'sources.dart';
import 'library.dart';
import '../cover.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen(
    this.catalog, {
    super.key,
    this.lookup = MusicEntry.find,
    this.songs = Streaming.searching,
    this.prefetch = Streaming.prefetch,
  });
  final Future<List<MusicEntry>> Function(String, Source, Category) lookup;
  final Stream<List<Track>> Function(String, Source) songs;
  final Catalog catalog;
  final void Function(Track) prefetch;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _field = TextEditingController();
  Timer? _debounce;
  StreamSubscription<List<Track>>? _answers;
  List<Track> _remote = const [];
  Category _kind = Category.all;
  final _entries = <(Source, Category), List<MusicEntry>>{};
  final _pending = <Category, int>{};
  final _errors = <Category>{};
  bool _remembered = false;
  bool get _busy => _kind == Category.all
      ? _searching || _pending.isNotEmpty
      : _kind == Category.songs
      ? _searching
      : _pending.containsKey(_kind);
  void _save(String q) {
    if (!_remembered) {
      _remembered = true;
      _remember(q);
    }
  }

  Future<void> _lookup(int ask, String q, Source source, Category kind) async {
    try {
      final hits = await widget
          .lookup(q, source, kind)
          .timeout(const Duration(seconds: 20));
      if (!mounted || _ask != ask) return;
      _entries[(source, kind)] = hits;
      if (hits.isNotEmpty) _save(q);
    } catch (e) {
      if (mounted && ask == _ask) _errors.add(kind);
    } finally {
      if (mounted && ask == _ask)
        setState(() {
          if (_pending[kind] == 1) {
            _pending.remove(kind);
          } else {
            _pending[kind] = _pending[kind]! - 1;
          }
        });
    }
  }

  List<MusicEntry> _items(Category k, String q) {
    final lists = [
      for (final src in Source.catalogues)
        if (_entries[(src, k)] != null) _entries[(src, k)]!,
    ];
    final hits = [
      for (var i = 0; lists.any((l) => l.length > i); i++)
        for (final list in lists)
          if (i < list.length) list[i],
    ];
    bool exact(MusicEntry m) => m.name.toLowerCase() == q;
    return [...hits.where(exact), ...hits.where((m) => !exact(m))];
  }

  void _select(Category k) {
    FocusScope.of(context).unfocus();
    setState(() => _kind = k);
  }

  Widget _heading(Category k) => InkWell(
    onTap: () => _select(k),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Row(
        children: [
          Text(k.label, style: type(19, weight: 700)),
          const SizedBox(width: 6),
          MIcon(CupertinoIcons.chevron_right, color: dim, size: 15),
        ],
      ),
    ),
  );
  Widget _entry(MusicEntry m) => InkWell(
    onTap: () {
      FocusScope.of(context).unfocus();
      openMusicEntry(context, m);
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          Cover(
            CoverStyle.vinyl,
            art: m.art,
            seed: m.id.hashCode,
            size: 52,
            radius: m.artist ? 26 : 8,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(16, weight: 600),
                ),
                const SizedBox(height: 3),
                Text(
                  m.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(12.5, color: dim),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          MIcon(CupertinoIcons.chevron_right, size: 15, color: faint),
        ],
      ),
    ),
  );

  bool _searching = false;

  /// Past queries that found something, newest first.
  List<String> _past = [];

  void _remember(String q) {
    // Drop the shorter forms typed on the way to this one.
    _past.removeWhere((p) => q.toLowerCase().startsWith(p.toLowerCase()));
    _past.insert(0, q);
    if (_past.length > 8) _past.removeLast();
    Store.write('searches', _past);
  }

  void _use(String q) {
    _field.text = q;
    _changed(q);
  }

  Source _source = Source.all;
  bool _broken = false;
  int _ask = 0;

  @override
  void initState() {
    super.initState();
    Source.changes.addListener(_sourcesChanged);
    Store.read('searches').then((v) {
      if (mounted && v is List)
        setState(() => _past = v.cast<String>().toList());
    });
  }

  void _sourcesChanged() {
    if (!_source.enabled ||
        (_source != Source.flac && !Source.available.contains(_source)))
      _source = Source.all;
    _changed(_field.text);
  }

  /// Ask the network after the user stops typing for a moment.
  void _changed(String text) {
    _debounce?.cancel();
    _answers?.cancel();
    final ask = ++_ask;
    final q = text.trim();
    final source = _source;
    setState(() {
      _broken = false;
      _searching = q.length >= 2;
      _remote = const [];
      _entries.clear();
      _pending.clear();
      _errors.clear();
      _remembered = false;
      if (_searching && source != Source.flac) {
        for (final k in [Category.artists, Category.albums]) {
          _pending[k] = source == Source.all
              ? Source.catalogues.length
              : (Source.catalogues.contains(source) ? 1 : 0);
          if (_pending[k] == 0) _pending.remove(k);
        }
      }
    });
    if (!_searching) return;
    _debounce = Timer(const Duration(milliseconds: 450), () {
      for (final s in Source.catalogues) {
        if (source == Source.all || s == source) {
          for (final k in [Category.artists, Category.albums]) {
            _lookup(ask, q, s, k);
          }
        }
      }
      // A newer request (other text or source) wins.
      _answers = widget
          .songs(q, source)
          .listen(
            (found) {
              if (!mounted || ask != _ask) return;
              setState(() {
                _remote = found;
              });
            },
            onError: (Object e) {
              debugPrint('muse: search failed: $e');
              if (!mounted || ask != _ask) return;
              setState(() {
                _searching = false;
                _broken = true;

                _remote = const [];
              });
            },
            onDone: () {
              if (!mounted || ask != _ask) return;
              if (_remote.isNotEmpty) _save(q);
              // The top results are the likely taps: fetch their addresses now.
              if (_kind == Category.all || _kind == Category.songs) {
                Streaming.originalsFirst(
                  _remote,
                  q,
                ).where((t) => !t.locked).take(1).forEach(widget.prefetch);
              }
              setState(() => _searching = false);
            },
          );
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _answers?.cancel();
    Source.changes.removeListener(_sourcesChanged);
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.catalog.tracks;
    final q = _field.text.trim().toLowerCase();
    final local = tracks.where((t) {
      final provider = ArchiveAudio.owns(t)
          ? Source.flac
          : (t.endpoint?.startsWith('yt:') ?? false)
          ? Source.youtube
          : (t.endpoint?.startsWith('ya:') ?? false)
          ? Source.yandex
          : (t.endpoint?.startsWith('vk:') ?? false)
          ? Source.vk
          : (t.endpoint?.startsWith('sp:') ?? false)
          ? Source.spotify
          : Source.soundcloud;
      return provider.enabled &&
          (_source == Source.all || _source == provider) &&
          '${t.title} ${t.artist} ${t.genre}'.toLowerCase().contains(q);
    }).toList();
    final seen = {for (final t in local) t.id};
    final found = Streaming.originalsFirst([
      ...local,

      for (final t in _remote)
        if (seen.add(t.id)) t,
    ], q);
    final genres = <String, int>{};
    for (final t in tracks) {
      // "Музыка" only means the uploader named no genre.
      if (t.genre != 'Музыка') genres[t.genre] = (genres[t.genre] ?? 0) + 1;
    }

    final artists = _items(Category.artists, q),
        albums = _items(Category.albums, q);
    final all = _kind == Category.all;
    final failed = all
        ? _broken && _errors.length == 2
        : _kind == Category.songs
        ? _broken
        : _errors.contains(_kind);
    final empty = switch (_kind) {
      Category.all => found.isEmpty && artists.isEmpty && albums.isEmpty,
      Category.artists => artists.isEmpty,
      Category.songs => found.isEmpty,
      Category.albums => albums.isEmpty,
    };
    final Widget body;
    if (q.isEmpty) {
      body = Column(
        key: const ValueKey('genres'),
        children: [
          if (_past.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Вы искали',
                          style: type(14, weight: 600, color: dim),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(_past.clear);
                          Store.write('searches', _past);
                        },
                        child: Text('Очистить', style: type(13, color: faint)),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in _past)
                        Pressable(
                          depth: 0.06,
                          onTap: () => _use(p),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: shade(0.2)),
                            ),
                            child: Text(p, style: type(14, weight: 500)),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          for (final (i, g) in genres.entries.indexed)
            Reveal(
              index: i + 2,
              child: Pressable(
                depth: 0.02,
                onTap: () {
                  _field.text = g.key;
                  _changed(g.key);
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: hairline)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          g.key,
                          style: type(26, weight: 600, spacing: -0.6),
                        ),
                      ),
                      Text('${g.value}', style: type(14, color: faint)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    } else if (empty && _busy) {
      body = _SearchMotion(
        key: ValueKey(('loading', _kind)),
        rows: true,
        round: _kind == Category.artists || all,
      );
    } else if (empty) {
      body = Padding(
        key: const ValueKey('none'),
        padding: const EdgeInsets.all(20),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            failed
                ? _source == Source.all
                      ? 'Нет связи. Попробуйте ещё раз.'
                      : '${_source.label} не отвечает. Попробуйте ещё раз.'
                : 'Ничего не нашлось. Проверьте написание.',
            style: type(15, color: dim),
          ),
        ),
      );
    } else {
      body = Column(
        key: ValueKey(_kind),
        children: [
          if ((all || _kind == Category.artists) && artists.isNotEmpty) ...[
            if (all) _heading(Category.artists),
            for (final m in artists.take(all ? 1 : artists.length)) _entry(m),
          ],
          if ((all || _kind == Category.songs) && found.isNotEmpty) ...[
            if (all) _heading(Category.songs),
            for (final t in found.take(all ? 4 : found.length))
              TrackRow(t, queue: found),
          ],
          if ((all || _kind == Category.albums) && albums.isNotEmpty) ...[
            if (all) _heading(Category.albums),
            for (final m in albums.take(all ? 3 : albums.length)) _entry(m),
          ],
        ],
      );
    }

    return PageScaffold(
      title: 'Поиск',
      children: [
        Reveal(
          index: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Glass(
              radius: 26,
              child: TextField(
                controller: _field,
                onChanged: _changed,
                style: type(16),
                cursorColor: white,
                decoration: InputDecoration(
                  hintText: 'Трек, автор или альбом',
                  hintStyle: type(16, color: faint),
                  prefixIcon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 190),
                    child: _busy
                        ? const _SearchMotion()
                        : MIcon(CupertinoIcons.search, size: 20, color: dim),
                  ),
                  suffixIcon: q.isEmpty
                      ? IconButton(
                          tooltip: 'Что играет',
                          onPressed: () => showRecognize(
                            context,
                            onSearch: (text) {
                              _field.text = text;
                              _changed(text);
                            },
                          ),
                          icon: SkinGlyph(
                            id: 'recognize',
                            original: CupertinoIcons.waveform,
                            size: 21,
                            color: iconPaint('recognize', dim),
                          ),
                        )
                      : IconButton(
                          tooltip: 'Очистить',
                          onPressed: () {
                            _field.clear();
                            _changed('');
                          },
                          icon: MIcon(
                            CupertinoIcons.xmark,
                            size: 18,
                            color: dim,
                          ),
                        ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 15),
                ),
              ),
            ),
          ),
        ),
        Reveal(
          index: 2,
          child: SourcePicker(_source, (v) {
            _source = v;
            if (v == Source.flac) _kind = Category.songs;
            _changed(_field.text);
          }),
        ),
        if (_source == Source.flac)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
            child: Text(
              'Internet Archive · Netlabels\nИщи по артисту или релизу. Загрузка в оригинале.',
              style: type(13, color: dim),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Row(
              children: [
                for (final k in Category.values)
                  Expanded(
                    flex: k == Category.all
                        ? 6
                        : k == Category.albums
                        ? 11
                        : 9,
                    child: Semantics(
                      button: true,
                      selected: _kind == k,
                      child: InkWell(
                        onTap: () => _select(k),
                        borderRadius: BorderRadius.circular(20),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 40,
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 180),
                                    style: type(
                                      14,
                                      weight: 650,
                                      color: _kind == k ? white : dim,
                                    ),
                                    child: Text(k.label),
                                  ),
                                ),
                              ),
                            ),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              width: _kind == k ? 22 : 0,
                              height: 2.5,
                              decoration: BoxDecoration(
                                color: white,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(a),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: body,
          ),
        ),
      ],
    );
  }
}

class _SearchMotion extends StatefulWidget {
  const _SearchMotion({super.key, this.rows = false, this.round = false});
  final bool rows, round;
  @override
  State<_SearchMotion> createState() => _SearchMotionState();
}

class _SearchMotionState extends State<_SearchMotion>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.rows ? 1650 : 1150),
  )..repeat();
  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.rows ? null : 'Поиск',
    child: RepaintBoundary(
      child: SizedBox(
        width: widget.rows ? double.infinity : 24,
        height: widget.rows ? 272 : 24,
        child: CustomPaint(
          painter: _SearchPainter(clock, widget.rows, widget.round),
        ),
      ),
    ),
  );
}

class _SearchPainter extends CustomPainter {
  _SearchPainter(this.clock, this.rows, this.round) : super(repaint: clock);
  final Animation<double> clock;
  final bool rows, round;
  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final p = Paint()..strokeCap = StrokeCap.round;
    if (!rows) {
      p.strokeWidth = 2.2;
      for (var i = 0; i < 5; i++) {
        final h = .5 - .5 * math.cos(2 * math.pi * t - i * .9);
        final y = 2.2 + 6.6 * h;
        final x = size.width / 2 + (i - 2) * 4.25;
        p.color = white.withValues(alpha: .5 + .5 * h);
        canvas.drawLine(
          Offset(x, size.height / 2 - y),
          Offset(x, size.height / 2 + y),
          p,
        );
      }
      return;
    }
    final w = size.width;
    final x = (t * 2 - .5) * w;
    p.shader = LinearGradient(colors: [tone(0.078), tone(0.157), tone(0.078)])
        .createShader(Rect.fromLTWH(x - w * .5, 0, w, size.height));
    void box(
      double left,
      double top,
      double width,
      double height,
      double radius,
    ) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, width, height),
          Radius.circular(radius),
        ),
        p,
      );
    }

    final text = math.max(0.0, w - 115);
    for (var i = 0; i < 4; i++) {
      final y = 8.0 + 68 * i;
      box(20, y, 52, 52, round ? 26 : 9);
      box(86, y + 9, text * const [.81, .57, .92, .66][i], 12, 6);
      box(86, y + 32, text * const [.43, .72, .52, .35][i], 8, 4);
    }
  }

  @override
  bool shouldRepaint(_SearchPainter old) =>
      old.round != round || old.rows != rows || old.clock != clock;
}
