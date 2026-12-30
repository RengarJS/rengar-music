import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'request_retry.dart';

/// Uses a dedicated client because NetworkImage appends its headers to Dart's
/// default User-Agent, which causes NetEase's CDN to reject the request.
ImageProvider artworkImageProvider(String url) {
  final uri = Uri.tryParse(url);
  if (uri != null &&
      uri.scheme == 'file' &&
      (uri.host.isEmpty || uri.host.toLowerCase() == 'localhost')) {
    return FileImage(File.fromUri(uri.replace(host: '')));
  }
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    return RemoteArtworkImage(url);
  }
  return NetworkImage(url);
}

@immutable
class RemoteArtworkImage extends ImageProvider<RemoteArtworkImage> {
  const RemoteArtworkImage(this.url);

  final String url;

  @override
  Future<RemoteArtworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    RemoteArtworkImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: 1,
    debugLabel: url,
  );

  Future<ui.Codec> _load(
    RemoteArtworkImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      return await retryRequest((attempt) async {
        const timeout = Duration(seconds: 15);
        final client = HttpClient()..connectionTimeout = timeout;
        try {
          final uri = Uri.base.resolve(url);
          if (uri.host == 'music.126.net' ||
              uri.host.endsWith('.music.126.net')) {
            client.userAgent = 'Mozilla/5.0';
          }
          final response = await (await client.getUrl(uri).timeout(timeout))
              .close()
              .timeout(timeout);
          if (response.statusCode != HttpStatus.ok) {
            await response.listen(null).cancel();
            if (attempt < maxRequestAttempts) {
              throw HttpException("HTTP ${response.statusCode}");
            }
            throw NetworkImageLoadException(
              statusCode: response.statusCode,
              uri: uri,
            );
          }
          final bytes = await consolidateHttpClientResponseBytes(response)
              .timeout(timeout);
          if (bytes.isEmpty) throw StateError('Artwork is empty: $uri');
          return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
        } finally {
          client.close(force: true);
        }
      });
    } catch (_) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is RemoteArtworkImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
