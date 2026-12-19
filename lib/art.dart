import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// A cover from the network that is kept on the phone, so it is downloaded
/// once and shows at once on the next launch.
@immutable
class CachedArt extends ImageProvider<CachedArt> {
  const CachedArt(this.url);
  final String url;

  /// The provider the app draws covers with, decoded no larger than needed:
  /// [pixels] is the width it will be drawn at in device pixels (null: as
  /// big as the screen), rounded up to a few sizes so that the same picture
  /// is not decoded over and over. Big draws also ask the service for a
  /// sharper picture, so a full-width cover on a dense screen stays crisp.
  static ImageProvider of(String url, [double? pixels]) {
    final want = pixels ?? 1200;
    final width = _sizes.firstWhere((s) => s >= want, orElse: () => 1200);
    return ResizeImage(
      CachedArt(width > 640 ? sharper(url) : url),
      width: width,
    );
  }

  /// [of] for a picture [side] logical pixels wide.
  static ImageProvider ofSide(String url, double side) =>
      of(url, side * ui.PlatformDispatcher.instance.views.first.devicePixelRatio);

  static const _sizes = [160, 320, 640, 1200];

  /// The same picture at about 1200 px where the service can do it.
  static String sharper(String url) {
    // YouTube Music and Google: any size can be asked for.
    final g = RegExp(r'=w\d+-h\d+(-[^/?#]*)?$');
    if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
      if (g.hasMatch(url)) return url.replaceFirst(g, '=w1200-h1200-l90-rj');
    }
    // Yandex covers come in fixed sizes, 1000x1000 the largest.
    if (url.contains('avatars.yandex.net')) {
      return url.replaceFirst(RegExp(r'/\d+x\d+$'), '/1000x1000');
    }
    return url;
  }

  @override
  Future<CachedArt> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CachedArt key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      // Covers of the user's own files sit next to them on the phone.
      final file = url.startsWith('file://')
          ? File(Uri.parse(url).toFilePath())
          : await DefaultCacheManager().getSingleFile(url);
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes()),
      );
    } catch (_) {
      // Let the next attempt try again instead of caching the failure.
      PaintingBinding.instance.imageCache.evict(this);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is CachedArt && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
