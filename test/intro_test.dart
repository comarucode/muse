import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/intro.dart';

void main() {
  testWidgets(
    'opening waits for foreground and replays after a real background cycle',
    (t) async {
      Future<void> state(AppLifecycleState s) async {
        t.binding.handleAppLifecycleStateChanged(s);
        await t.pump();
      }

      Future<void> play() async {
        await t.pump(const Duration(milliseconds: 160));
        await t.pump(const Duration(milliseconds: 1320));
        expect(find.text('M'), findsOneWidget);
        expect(
          t
              .widgetList<Opacity>(
                find.ancestor(
                  of: find.text('M'),
                  matching: find.byType(Opacity),
                ),
              )
              .every((w) => w.opacity > .95),
          isTrue,
        );
        await t.pump(const Duration(milliseconds: 1300));
        expect(find.text('M'), findsNothing);
      }

      await state(AppLifecycleState.resumed);
      await t.pumpWidget(
        const MaterialApp(
          builder: wrap,
          home: Scaffold(body: Text('Медиатека')),
        ),
      );
      final page = t.element(find.text('Медиатека'));
      await play();
      await state(AppLifecycleState.inactive);
      await state(AppLifecycleState.resumed);
      expect(find.text('M'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await state(AppLifecycleState.inactive);
        await state(AppLifecycleState.hidden);
        await state(AppLifecycleState.paused);
        await t.pump(const Duration(seconds: 5));
        await state(AppLifecycleState.hidden);
        await state(AppLifecycleState.inactive);
        await state(AppLifecycleState.resumed);
        expect(find.text('M'), findsOneWidget);
        if (i == 0) {
          await play();
        } else {
          await t.tapAt(const Offset(150, 200));
          await t.pump();
          await t.pump(const Duration(milliseconds: 850));
          expect(find.text('M'), findsNothing);
        }
        expect(t.element(find.text('Медиатека')), same(page));
      }
    },
  );
}

Widget wrap(BuildContext context, Widget? child) => Intro(child: child!);
