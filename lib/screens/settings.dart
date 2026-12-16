import 'wave_style.dart';
import 'customize.dart';
import 'download_ui.dart';

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../orb.dart';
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
                        _Credit('RxPlayer', _Link.repository),
                        Text('и', style: type(15, color: dim)),
                        _Credit('Liner', _Link.liner),
                      ],
                    ),
                  ),
                  Text('за источники музыки', style: type(14, color: dim)),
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
