import 'wave_style.dart';
import 'customize.dart';
import 'download_ui.dart';

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../lyrics.dart';
import '../accounts.dart';
import '../brain.dart';
import '../player.dart';
import '../taste.dart';
import '../orb.dart';
import '../streaming.dart';
import '../theme.dart';
import '../motion.dart';

class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Настройки',
    icon: MIcon(CupertinoIcons.gear_alt, size: 25, color: white),
    onPressed: () => Navigator.of(
      context,
      rootNavigator: true,
    ).push(CupertinoPageRoute<void>(builder: (_) => const SettingsScreen())),
  );
}

AppBar _header(BuildContext context, String title) => AppBar(
  backgroundColor: ink,
  surfaceTintColor: Colors.transparent,
  centerTitle: true,
  leading: IconButton(
    tooltip: 'Назад',
    icon: MIcon(CupertinoIcons.chevron_left, color: white, size: 22),
    onPressed: () => Navigator.pop(context),
  ),
  title: Text(title, style: type(17, weight: 600)),
);

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: _header(context, 'Настройки'),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            leading: MIcon(CupertinoIcons.paintbrush, color: white),
            title: Text('Оформление', style: type(17, weight: 550)),
            subtitle: Text(
              'Цвета, шрифты, каждая иконка',
              style: type(13, color: dim),
            ),
            trailing: MIcon(CupertinoIcons.chevron_right, size: 16, color: dim),
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(builder: (_) => const CustomizeScreen()),
            ),
          ),
          Divider(height: 1, color: hairline),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            leading: MIcon(CupertinoIcons.photo_on_rectangle, color: white),
            title: Text('Фон Muse Wave', style: type(17, weight: 550)),
            trailing: MIcon(CupertinoIcons.chevron_right, size: 16, color: dim),
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(builder: (_) => const WaveEditor()),
            ),
          ),
          Divider(height: 1, color: hairline),
          if (BrainKind.offered.length > 1) ...[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 6,
              ),
              leading: MIcon(CupertinoIcons.sparkles, color: white),
              title: Text('Рекомендации', style: type(17, weight: 550)),
              subtitle: ListenableBuilder(
                listenable: Listenable.merge([
                  Taste.instance,
                  Accounts.instance,
                ]),
                builder: (_, _) => Text(
                  Taste.instance.brain.label,
                  style: type(13, color: dim),
                ),
              ),
              trailing: MIcon(
                CupertinoIcons.chevron_right,
                size: 16,
                color: dim,
              ),
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const WaveBrainSettings(),
                ),
              ),
            ),
            Divider(height: 1, color: hairline),
          ],
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            leading: MIcon(CupertinoIcons.quote_bubble, color: white),
            title: Text('Тексты песен', style: type(17, weight: 550)),
            subtitle: ListenableBuilder(
              listenable: LyricsPrefs.instance,
              builder: (_, _) {
                final n = LyricsSettings.offered
                    .where(LyricsPrefs.instance.enabled)
                    .length;
                return Text(
                  '${n == 0 ? 'Выключены' : '$n ${n == 1
                            ? 'источник'
                            : n < 5
                            ? 'источника'
                            : 'источников'}'}'
                  '${LyricsPrefs.instance.words ? ', по словам' : ''}',
                  style: type(13, color: dim),
                );
              },
            ),
            trailing: MIcon(CupertinoIcons.chevron_right, size: 16, color: dim),
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(builder: (_) => const LyricsSettings()),
            ),
          ),
          Divider(height: 1, color: hairline),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            leading: MIcon(CupertinoIcons.arrow_down_circle, color: white),
            title: Text('Загрузки', style: type(17, weight: 550)),
            trailing: MIcon(CupertinoIcons.chevron_right, size: 16, color: dim),
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const DownloadSettings(),
              ),
            ),
          ),
          Divider(height: 1, color: hairline),
          if (Streaming.youtubeEnabled) ...[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 6,
              ),
              leading: MIcon(
                CupertinoIcons.antenna_radiowaves_left_right,
                color: white,
              ),
              title: Text('Источники', style: type(17, weight: 550)),
              subtitle: ListenableBuilder(
                listenable: Listenable.merge([
                  Accounts.instance,
                  Source.changes,
                ]),
                builder: (_, _) => Text(
                  [
                    if (Source.yandexOn) 'Яндекс',
                    if (Source.vkOn) 'ВК',
                    if (Source.spotifyOn) 'Spotify',
                    if (Source.youtube.enabled) 'YouTube',
                    if (Source.soundcloud.enabled) 'SoundCloud',
                  ].join(', '),
                  style: type(13, color: dim),
                ),
              ),
              trailing: MIcon(
                CupertinoIcons.chevron_right,
                size: 16,
                color: dim,
              ),
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const SourcesSettings(),
                ),
              ),
            ),
            Divider(height: 1, color: hairline),
          ],
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              vertical: 6,
              horizontal: 4,
            ),
            leading: MIcon(CupertinoIcons.info, color: white, size: 24),
            title: Text('О приложении', style: type(17, weight: 550)),
            trailing: MIcon(CupertinoIcons.chevron_right, size: 16, color: dim),
            onTap: () => Navigator.of(context)
                .push(CupertinoPageRoute<void>(builder: (_) => const _About())),
          ),
          Divider(height: 1, color: hairline),
        ],
      ),
    ),
  );
}

enum _Link {
  channel('comaruChannel', 'https://t.me/comarulovecode'),
  repository('rxPlaya', 'https://github.com/rx-playa-team/rx-playa'),
  liner('linerRepo', 'https://github.com/tryliner/desktop');

  const _Link(this.method, this.url);
  final String method, url;
  Future<void> open(BuildContext context) async {
    try {
      await const MethodChannel('muse/share').invokeMethod<void>(method);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Не удалось открыть ссылку'),
          action: SnackBarAction(
            label: 'Копировать',
            onPressed: () => Clipboard.setData(ClipboardData(text: url)),
          ),
        ),
      );
    }
  }
}

class _About extends StatelessWidget {
  const _About();
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: _header(context, 'О приложении'),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, b) {
          final side = math.min(360.0, math.min(b.maxWidth, b.maxHeight * .43));
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: b.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox.square(dimension: side, child: const Orb()),
                  Text('Muse', style: type(38, weight: 800, spacing: -1.6)),
                  const SizedBox(height: 4),
                  Text('2 preview', style: type(16, weight: 500, color: dim)),
                  const SizedBox(height: 26),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Semantics(
                        label: 'Comaru | Code в Telegram',
                        link: true,
                        child: Pressable(
                          depth: .035,
                          onTap: () => _Link.channel.open(context),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Image.asset(
                                'assets/comaru.webp',
                                fit: BoxFit.contain,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('спасибо,', style: type(15, color: dim)),
                        _Credit('RxPlaya', _Link.repository),
                        Text('и', style: type(15, color: dim)),
                        _Credit('Liner', _Link.liner),
                      ],
                    ),
                  ),
                  Text('за источники музыки', style: type(14, color: dim)),
                  const SizedBox(height: 26),
                  const _Borrowed(),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// What Muse learned from other projects and which services it leans on,
/// said plainly. The ideas are re-made here, not copied.
class _Borrowed extends StatelessWidget {
  const _Borrowed();

  static const rows = [
    (
      'Яндекс Музыка как источник',
      'Вход, подписанные запросы к звуку и тексту, импорт плейлистов. '
          'Подсмотрено у RxPlaya',
    ),
    (
      'Тексты по словам',
      'Разметка Apple Music из BetterLyrics и LyricsPlus, слова LRCLIB и '
          'Unison. Набор источников — как в RxPlaya',
    ),
    ('Сдвиг текста', 'Поправка для каждой песни. Идея RxPlaya'),
    (
      'Плейлист из Dotify',
      'Файл из Dotify («В файл» в меню плейлиста). Формат прочитан из приложения, кода Dotify '
          'в Muse нет',
    ),
    (
      'Что играет',
      'Песню узнаёт Shazam. Отпечаток звука Muse считает сама, по открытому '
          'описанию формата',
    ),
    (
      'Тексты песен',
      'LRCLIB, BetterLyrics, LyricsPlus (YouLy+), Unison и Яндекс Музыка',
    ),
    (
      'Музыка',
      'YouTube Music, SoundCloud, Яндекс Музыка, ВКонтакте и Internet Archive',
    ),
    ('Источники музыки', 'Подход к ним — от RxPlaya и Liner'),
  ];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              'Что взято у других',
              style: type(13, weight: 650, color: dim),
            ),
          ),
          for (final (title, text) in rows) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: type(15, weight: 600)),
                  const SizedBox(height: 2),
                  Text(text, style: type(13, color: dim)),
                ],
              ),
            ),
            Divider(height: 1, color: hairline),
          ],
        ],
      ),
    ),
  );
}

class _Credit extends StatelessWidget {
  const _Credit(this.name, this.link);
  final String name;
  final _Link link;
  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    child: TextButton(
      style: TextButton.styleFrom(
        foregroundColor: white,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 9),
      ),
      onPressed: () => link.open(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(name, style: type(15, weight: 650)),
          const SizedBox(width: 3),
          const MIcon(CupertinoIcons.arrow_up_right, size: 13),
        ],
      ),
    ),
  );
}

/// Where music comes from. Yandex Music joins once the user signs in.
class SourcesSettings extends StatefulWidget {
  const SourcesSettings({super.key});

  @override
  State<SourcesSettings> createState() => _SourcesSettingsState();
}

class _SourcesSettingsState extends State<SourcesSettings> {
  ({String name, bool plus})? account;
  bool busy = false;
  Service? signing;
  bool checking = false;
  List<String>? report;

  Future<void> _check() async {
    if (checking) return;
    Haptics.selectionClick();
    setState(() {
      checking = true;
      report = null;
    });
    final lines = await Accounts.instance.yandexCheck();
    if (!mounted) return;
    setState(() {
      checking = false;
      report = lines;
    });
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!Accounts.instance.connected(Service.yandex)) {
      setState(() => account = null);
      return;
    }
    try {
      final a = await Accounts.instance.yandexAccount();
      if (mounted) setState(() => account = a);
    } catch (e) {
      debugPrint('muse: yandex account: $e');
    }
  }

  Future<void> _toggle() async {
    if (busy) return;
    Haptics.selectionClick();
    final accounts = Accounts.instance;
    setState(() => busy = true);
    try {
      if (accounts.connected(Service.yandex)) {
        await accounts.disconnect(Service.yandex);
      } else {
        await accounts.connect(Service.yandex);
      }
    } catch (e) {
      debugPrint('muse: yandex sign-in: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть вход в Яндекс')),
        );
      }
    }
    if (!mounted) return;
    setState(() => busy = false);
    await _refresh();
  }

  /// Signs in to or out of VK or Spotify.
  Future<void> _flip(Service s) async {
    if (signing != null) return;
    Haptics.selectionClick();
    final accounts = Accounts.instance;
    setState(() => signing = s);
    try {
      if (accounts.connected(s)) {
        await accounts.disconnect(s);
      } else {
        await accounts.connect(s);
      }
    } catch (e) {
      debugPrint('muse: ${s.name} sign-in: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось войти в ${s.label}')),
        );
      }
    }
    if (mounted) setState(() => signing = null);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: _header(context, 'Источники'),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Accounts.instance,
        builder: (context, _) {
          final on = Accounts.instance.connected(Service.yandex);
          final a = account;
          Widget row(
            IconData icon,
            String title,
            String subtitle, {
            Widget? trailing,
            VoidCallback? onTap,
          }) => ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            leading: MIcon(icon, color: white),
            title: Text(title, style: type(17, weight: 550)),
            subtitle: Text(subtitle, style: type(13, color: dim)),
            trailing: trailing,
            onTap: onTap,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            children: [
              row(
                CupertinoIcons.music_note_2,
                'Яндекс Музыка',
                !on
                    ? 'Поиск, звук и импорт плейлистов прямо из Яндекса'
                    : a == null
                    ? 'Подключено'
                    : a.plus
                    ? '${a.name} · Плюс'
                    : '${a.name} · без Плюса, треки найдутся '
                          'на YouTube и SoundCloud',
                trailing: busy
                    ? SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: dim,
                        ),
                      )
                    : Text(
                        on ? 'Выйти' : 'Войти',
                        style: type(15, weight: 650, color: on ? dim : white),
                      ),
                onTap: _toggle,
              ),
              Divider(height: 1, color: hairline),
              if (on) ...[
                row(
                  CupertinoIcons.waveform,
                  'Проверить Яндекс',
                  checking
                      ? 'Пробую получить звук одного трека…'
                      : Accounts.instance.yandexProblem == null
                      ? 'Пройти все шаги на одном треке и показать, где отказ'
                      : 'Последний отказ: ${Accounts.instance.yandexProblem}',
                  trailing: checking
                      ? SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: dim,
                          ),
                        )
                      : MIcon(
                          CupertinoIcons.chevron_right,
                          size: 16,
                          color: dim,
                        ),
                  onTap: _check,
                ),
                if (report case final lines?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                    child: SelectableText(
                      lines.join('\n'),
                      style: type(13, color: dim, height: 1.45),
                    ),
                  ),
                Divider(height: 1, color: hairline),
              ],
              for (final (s, icon, off, on) in [
                (
                  Service.vk,
                  CupertinoIcons.music_albums,
                  'Поиск, «Моя музыка», плейлисты и звук прямо из ВК',
                  'Подключено · треки играют прямо из ВК',
                ),
                (
                  Service.spotify,
                  CupertinoIcons.circle_grid_hex,
                  'Поиск по каталогу и импорт. Звук Spotify закрыт, '
                      'песни найдутся в других источниках',
                  'Подключено · каталог и «Любимые треки»',
                ),
              ]) ...[
                row(
                  icon,
                  s == Service.vk ? 'ВК Музыка' : s.label,
                  Accounts.instance.connected(s) ? on : off,
                  trailing: signing == s
                      ? SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: dim,
                          ),
                        )
                      : Text(
                          Accounts.instance.connected(s) ? 'Выйти' : 'Войти',
                          style: type(
                            15,
                            weight: 650,
                            color: Accounts.instance.connected(s) ? dim : white,
                          ),
                        ),
                  onTap: () => _flip(s),
                ),
                Divider(height: 1, color: hairline),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
                child: Text(
                  'Поиск и воспроизведение',
                  style: type(18, weight: 650),
                ),
              ),
              for (final s in [
                ...Source.audio,
                if (Accounts.instance.connected(Service.spotify))
                  Source.spotify,
                Source.flac,
              ]) ...[
                row(
                  switch (s) {
                    Source.youtube => CupertinoIcons.play_rectangle,
                    Source.soundcloud => CupertinoIcons.cloud,
                    Source.vk => CupertinoIcons.music_albums,
                    Source.spotify => CupertinoIcons.circle_grid_hex,
                    Source.flac => CupertinoIcons.waveform,
                    _ => CupertinoIcons.music_note_2,
                  },
                  s.label,
                  s.locked
                      ? 'Чтобы отключить, включите другой источник звука'
                      : s == Source.flac
                      ? 'Отдельный поиск в Internet Archive'
                      : s == Source.spotify
                      ? 'Только каталог'
                      : s.enabled
                      ? 'Включён'
                      : 'Выключен',
                  trailing: CupertinoSwitch(
                    value: s.enabled,
                    activeTrackColor: white,
                    thumbColor: s.enabled ? ink : white,
                    onChanged: s.locked ? null : (_) => setState(s.toggle),
                  ),
                  onTap: s.locked ? null : () => setState(s.toggle),
                ),
                Divider(height: 1, color: hairline),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
                child: Text(
                  'Подключённые Яндекс и ВК ищутся вместе со всеми и играют '
                  'свой звук; импорт по ссылке берёт треки прямо из них. '
                  'Spotify даёт каталог и импорт, а сами песни Muse находит '
                  'в других источниках. Если сервис не отдаёт песню целиком, '
                  'она играет из другого. Пароль вводится на странице '
                  'самого сервиса, Muse хранит только ключ входа.',
                  style: type(13, color: faint),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Which service Muse Wave asks what sounds like what.
class WaveBrainSettings extends StatelessWidget {
  const WaveBrainSettings({super.key});

  static const _about = {
    BrainKind.yandex:
        'Радио Яндекса по каждому любимому треку, то же, что внутри «Моей '
        'волны». Лучше всех знает русскую сцену',
    BrainKind.youtube:
        'Радио YouTube Music и поклонники артистов. Самый большой каталог',
    BrainKind.soundcloud:
        'Связанные треки и артисты SoundCloud. Андеграунд и новые имена',
  };

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    return Scaffold(
      backgroundColor: ink,
      appBar: _header(context, 'Рекомендации'),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([Taste.instance, Accounts.instance]),
          builder: (context, _) {
            final taste = Taste.instance;
            void choose(BrainKind? kind) {
              Haptics.selectionClick();
              taste.setBrain(kind, player.likedTracks);
            }

            Widget row(
              IconData icon,
              String title,
              String subtitle,
              bool selected,
              VoidCallback onTap,
            ) => Semantics(
              selected: selected,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 6,
                ),
                leading: MIcon(icon, color: white),
                title: Text(title, style: type(17, weight: 550)),
                subtitle: Text(subtitle, style: type(13, color: dim)),
                trailing: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: selected ? 1 : 0,
                  child: MIcon(
                    CupertinoIcons.check_mark,
                    size: 20,
                    color: white,
                  ),
                ),
                onTap: onTap,
              ),
            );
            final lanes = {
              for (final l in Lane.values)
                l: taste.picks.where((p) => p.lane == l).length,
            };
            final status = taste.busy
                ? 'Собираю подборку…'
                : taste.picks.isEmpty
                ? 'Подборка появится, когда будет пара лайков или '
                      'прослушанных треков'
                : 'Сейчас в подборке ${taste.picks.length}: '
                      '${lanes[Lane.close]} рядом с любимыми, '
                      '${lanes[Lane.fresh]} от новых для вас артистов, '
                      '${lanes[Lane.deep]} ещё у любимых';
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              children: [
                row(
                  CupertinoIcons.wand_stars,
                  'Как в источниках',
                  Source.yandexOn
                      ? 'Яндекс, пока он подключён'
                      : '${BrainKind.fallback.label}, а с подключённым '
                            'Яндексом — Яндекс',
                  !taste.brainChosen,
                  () => choose(null),
                ),
                Divider(height: 1, color: hairline),
                for (final k in BrainKind.offered) ...[
                  row(
                    switch (k) {
                      BrainKind.yandex => CupertinoIcons.music_note_2,
                      BrainKind.youtube => CupertinoIcons.play_rectangle,
                      BrainKind.soundcloud => CupertinoIcons.cloud,
                    },
                    k.label,
                    _about[k]!,
                    taste.brainChosen && taste.brain == k,
                    () => choose(k),
                  ),
                  Divider(height: 1, color: hairline),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
                  child: Text(status, style: type(13, color: dim)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(
                    'Muse сам помнит, что вы лайкаете, дослушиваете и '
                    'пропускаете. У сервиса он только спрашивает, что на что '
                    'похоже, и ничего не отправляет обратно: ваши лайки туда не '
                    'попадают, а рекомендации в самом сервисе не меняются. '
                    'Яндекс спрашивается от вашего аккаунта, если вы вошли: '
                    'без него радио по треку не отвечает. Сменили сервис — '
                    'подборка соберётся заново.',
                    style: type(13, color: faint),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Where song texts come from, and how they light up.
class LyricsSettings extends StatelessWidget {
  const LyricsSettings({super.key});

  /// Yandex is asked only in the build that can sign in to it.
  static List<LyricsProvider> get offered => [
    for (final p in LyricsProvider.values)
      if (p != LyricsProvider.yandex || Streaming.youtubeEnabled) p,
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: _header(context, 'Тексты песен'),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([LyricsPrefs.instance, Accounts.instance]),
        builder: (context, _) {
          final prefs = LyricsPrefs.instance;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 6,
                ),
                leading: MIcon(CupertinoIcons.textformat, color: white),
                title: Text('По словам', style: type(17, weight: 550)),
                subtitle: Text(
                  'Слова заливаются светом, пока их поют. Где разметки по '
                  'словам нет, текст идёт строками',
                  style: type(13, color: dim),
                ),
                trailing: Switch(
                  value: prefs.words,
                  onChanged: (v) {
                    Haptics.selectionClick();
                    prefs.words = v;
                  },
                  activeThumbColor: onAccent,
                  activeTrackColor: accent,
                  inactiveThumbColor: dim,
                  inactiveTrackColor: shade(.1),
                  trackOutlineColor: WidgetStatePropertyAll(hairline),
                ),
                onTap: () {
                  Haptics.selectionClick();
                  prefs.words = !prefs.words;
                },
              ),
              Divider(height: 1, color: hairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 22, 4, 6),
                child: Text(
                  'Источники',
                  style: type(13, weight: 650, color: dim),
                ),
              ),
              for (final p in offered) ...[
                Semantics(
                  selected: prefs.enabled(p),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    leading: MIcon(
                      p == LyricsProvider.yandex
                          ? CupertinoIcons.music_note_2
                          : CupertinoIcons.text_quote,
                      color: white,
                    ),
                    title: Text(p.label, style: type(17, weight: 550)),
                    subtitle: Text(
                      p == LyricsProvider.yandex &&
                              !Accounts.instance.connected(Service.yandex)
                          ? 'Заработает, когда войдёте в Яндекс в Источниках'
                          : p.about,
                      style: type(13, color: dim),
                    ),
                    trailing: AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: prefs.enabled(p) ? 1 : 0,
                      child: MIcon(
                        CupertinoIcons.check_mark,
                        size: 20,
                        color: white,
                      ),
                    ),
                    onTap: () {
                      Haptics.selectionClick();
                      prefs.toggle(p);
                    },
                  ),
                ),
                Divider(height: 1, color: hairline),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
                child: Text(
                  'Muse спрашивает всех сразу и берёт текст по словам, если он '
                  'где-то есть, иначе — по строкам, в порядке этого списка. '
                  'Сервисам уходят только название, артист и длина песни. '
                  'Если текст спешит или опаздывает, поправьте его в меню '
                  'трека: «Сдвиг текста».',
                  style: type(13, color: faint),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
