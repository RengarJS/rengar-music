import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/apple_audio_stream.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_stream.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const base = 'http://127.0.0.1:8000/plugin';
  const runtime = PluginRuntime();
  for (final (provider, id) in [
    ('tx', '0039MnYb0qxYhV'),
    ('qs', '7711446756395255843'),
    ('am', '535824738'),
  ]) {
    testWidgets('live $provider FLAC stream', (tester) async {
      final client = HttpClient();
      PluginStreamServer? proxy;
      final player = AudioPlayer();
      try {
        final download = await client.getUrl(
          Uri.parse('$base/download?baseUrl=${Uri.encodeQueryComponent(base)}'),
        );
        final response = await download.close();
        expect(response.statusCode, 200);
        final script = await utf8.decoder.bind(response).join();
        final resolved = await runtime.resolve(
          script: script,
          providerId: provider,
          id: id,
          quality: 'flac',
        );
        expect(resolved['ok'], true);
        var url = Uri.parse(resolved['url'] as String);
        final headers = Map<String, String>.from(
          resolved['requestHeaders'] as Map? ?? {},
        );
        final stream = resolved['stream'] as Map<String, dynamic>?;
        if (stream != null) {
          final LocalAudioStreamSource source =
              stream['type'] == 'apple-hls'
                  ? await AppleAudioStream.open(
                    url: url.toString(),
                    adamId: stream['adamId'] as String,
                    keyUrl: stream['keyUrl'] as String,
                    codec: stream['codec'] as String?,
                    keyHeaders: headers,
                  )
                  : PluginStream(
                    uri: url,
                    headers: headers,
                    length: stream['contentLength'] as int,
                    contentType: stream['contentType'] as String,
                    transform:
                        (offset, bytes, cancellation) => runtime.transformAudio(
                          script: script,
                          providerId: provider,
                          info: stream['info'] as Map<String, dynamic>,
                          offset: offset,
                          bytes: bytes,
                          cancellationToken: cancellation,
                        ),
                  );
          proxy = await PluginStreamServer.start(source);
          url = proxy.uri;
        }
        await player.setVolume(0);
        final watch = Stopwatch()..start();
        final duration = await player
            .setAudioSource(
              ProgressiveAudioSource(
                url,
                headers: proxy == null ? headers : null,
                options: const ProgressiveAudioSourceOptions(
                  darwinAssetOptions: DarwinAssetOptions(
                    preferPreciseDurationAndTiming: true,
                  ),
                ),
              ),
              initialPosition: const Duration(seconds: 30),
            )
            .timeout(const Duration(seconds: 35));
        debugPrint(
          '$provider ready ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(2)}s duration=$duration position=${player.position}',
        );
        expect(duration, isNotNull);
        expect(
          (player.position - const Duration(seconds: 30)).abs(),
          lessThan(const Duration(seconds: 2)),
        );
        unawaited(player.play());
        await Future<void>.delayed(const Duration(milliseconds: 800));
        expect(player.position, greaterThan(const Duration(seconds: 30)));
        await player
            .seek(const Duration(seconds: 45))
            .timeout(const Duration(seconds: 20));
        expect(
          (player.position - const Duration(seconds: 45)).abs(),
          lessThan(const Duration(seconds: 2)),
        );
        debugPrint('$provider seek ready');
      } finally {
        await player.dispose();
        proxy?.close();
        client.close(force: true);
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
