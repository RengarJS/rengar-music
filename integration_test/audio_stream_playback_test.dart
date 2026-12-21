import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_stream.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'JavaScript plugin audio supports playback and switching at a position',
    (tester) async {
      // Eight seconds of silent stereo FLAC generated with ffmpeg anullsrc.
      final audio = base64Decode(
        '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',
      );
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        if (request.uri.path == '/resolve') {
          await request.drain<void>();
          request.response.write(
            jsonEncode({
              'url': 'http://127.0.0.1:${upstream.port}/encrypted.flac',
              'stream': {
                'contentType': 'audio/flac',
                'contentLength': audio.length,
                'info': {'key': 90},
              },
            }),
          );
          await request.response.close();
          return;
        }
        final match = RegExp(r'^bytes=(\d+)-(\d+)$')
            .firstMatch(request.headers.value('range') ?? '');
        final start = match == null ? 0 : int.parse(match[1]!);
        final end = match == null ? audio.length - 1 : int.parse(match[2]!);
        if (match != null) {
          request.response.statusCode = 206;
          request.response.headers.set(
            'content-range',
            'bytes $start-$end/${audio.length}',
          );
        }
        request.response.headers.set('content-type', 'audio/flac');
        final bytes = audio.sublist(start, end + 1);
        request.response.add(
          request.uri.path == '/encrypted.flac'
              ? bytes.map((byte) => byte ^ 90).toList()
              : bytes,
        );
        await request.response.close();
      });
      final url = Uri.parse('http://127.0.0.1:${upstream.port}/audio.flac');
      final script =
          '''
export default {
  manifest:{apiVersion:1,id:'test',version:'1',name:'Test',
    providers:[{id:'demo',name:'demo',capabilities:['music.resolve','audio.transform']}]},
  async resolve(ctx) {
    const response=await ctx.request({url:'http://127.0.0.1:${upstream.port}/resolve'});
    return JSON.parse(response.body);
  },
  transformAudio(ctx,{data,info}) {
    const bytes=Uint8Array.fromBase64(data);
    for(let i=0;i<bytes.length;i++)bytes[i]^=info.key;
    return {data:bytes.toBase64()};
  }
};
''';
      final resolved = await const PluginRuntime().resolve(
        script: script,
        providerId: 'demo',
        id: 'tone',
      );
      final stream = resolved['stream'] as Map<String, dynamic>;
      final proxy = await PluginStreamServer.start(
        PluginStream(
          uri: Uri.parse(resolved['url'] as String),
          headers: const {},
          length: stream['contentLength'] as int,
          contentType: stream['contentType'] as String,
          transform: (offset, bytes, cancellation) =>
              const PluginRuntime().transformAudio(
                script: script,
                providerId: 'demo',
                info: stream['info'] as Map<String, dynamic>,
                offset: offset,
                bytes: bytes,
                cancellationToken: cancellation,
              ),
        ),
      );
      final nextUrl = proxy.uri;
      final player = AudioPlayer();
      try {
        await player.setAudioSource(
          AudioSource.uri(url),
          initialPosition: const Duration(seconds: 3),
        );
        unawaited(player.play());
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final previous = player.position;
        AudioSource next = AudioSource.uri(nextUrl);
        if (Platform.isMacOS || Platform.isIOS) {
          next = ProgressiveAudioSource(
            nextUrl,
            options: const ProgressiveAudioSourceOptions(
              darwinAssetOptions: DarwinAssetOptions(
                preferPreciseDurationAndTiming: true,
              ),
            ),
          );
        }
        final duration = await player
            .setAudioSource(next, initialPosition: previous)
            .timeout(const Duration(seconds: 20));
        expect(duration, isNotNull);
        expect(
          (player.position - previous).abs(),
          lessThan(const Duration(seconds: 1)),
        );
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(player.position, greaterThan(previous));
        expect(player.processingState, ProcessingState.ready);
      } finally {
        await player.dispose();
        proxy.close();
        await upstream.close(force: true);
      }
    },
  );
}
