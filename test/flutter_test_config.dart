import 'dart:async';

import 'package:muse/skin.dart';

/// Behaviour tests find icons by their classic glyphs; the skin tests switch
/// sets themselves.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Skin.i.iconSet = IconSet.original;
  await testMain();
}
