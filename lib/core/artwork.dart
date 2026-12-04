import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Uses a dedicated client because NetworkImage appends its headers to Dart's
/// default User-Agent, which causes NetEase's CDN to reject the request.
ImageProvider artworkImageProvider(String url) {
  final uri = Uri.tryParse(url);
  if (uri != null &&
      uri.scheme == 'file' &&
      (uri.host.isEmpty || uri.host.toLowerCase() == 'localhost')) {
    return FileImage(File.fromUri(uri.replace(host: '')));
  }
  final host = uri?.host.toLowerCase();
  if (uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      host != null &&
      (host == 'music.126.net' || host.endsWith('.music.126.net'))) {
    return NeteaseArtworkImage(url);
  }
  return NetworkImage(url);
}

@immutable
class NeteaseArtworkImage extends ImageProvider<NeteaseArtworkImage> {
  const NeteaseArtworkImage(this.url);

  final String url;

  @override
  Future<NeteaseArtworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    NeteaseArtworkImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: 1,
    debugLabel: url,
  );

  Future<ui.Codec> _load(
    NeteaseArtworkImage key,
    ImageDecoderCallback decode,
  ) async {
    final client = HttpClient()..userAgent = 'Mozilla/5.0';
    try {
      final uri = Uri.base.resolve(url);
      final response = await (await client.getUrl(uri)).close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw NetworkImageLoadException(
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      final bytes = await consolidateHttpClientResponseBytes(response);
      if (bytes.isEmpty) throw StateError('Artwork is empty: $uri');
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    } finally {
      client.close();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is NeteaseArtworkImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
