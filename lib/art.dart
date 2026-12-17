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
  /// [pixels] is the width it will be drawn at, rounded to two sizes so that
  /// the same picture is not decoded over and over.
  static ImageProvider of(String url, [double? pixels]) => ResizeImage(
    CachedArt(url),
    width: pixels != null && pixels <= 220 ? 220 : 600,
  );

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
