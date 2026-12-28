import 'plugin_browser.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/apple_audio_native.dart';
import 'package:rengar_music/core/apple_audio_stream.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_stream.dart';

Uint8List _u32(int value) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, value, Endian.big);
  return out;
}

Uint8List _u16(int value) {
  final out = Uint8List(2);
  ByteData.sublistView(out).setUint16(0, value, Endian.big);
  return out;
}

Uint8List _concat(List<Uint8List> parts) {
  final builder = BytesBuilder(copy: false);
  for (final part in parts) {
    builder.add(part);
  }
  return builder.takeBytes();
}

Uint8List _box(String type, List<Uint8List> parts) {
  final payload = _concat(parts);
  return _concat([
    _u32(payload.length + 8),
    Uint8List.fromList(ascii.encode(type)),
    payload,
  ]);
}

Uint8List _fullBox(String type, int flags, List<Uint8List> parts) =>
    _box(type, [_u32(flags), ...parts]);

class _BitWriter {
  final _bytes = <int>[];
  int _cur = 0;
  int _bits = 0;

  void write(int value, int count) {
    for (var i = count - 1; i >= 0; i--) {
      _cur = (_cur << 1) | ((value >> i) & 1);
      _bits++;
      if (_bits == 8) {
        _bytes.add(_cur);
        _cur = 0;
        _bits = 0;
      }
    }
  }

  Uint8List finish() {
    if (_bits > 0) {
      _bytes.add(_cur << (8 - _bits));
      _cur = 0;
      _bits = 0;
    }
    return Uint8List.fromList(_bytes);
  }
}

/// Builds a valid uncompressed (verbatim) 16-bit stereo ALAC frame packet
/// decodable by LibreMPEG/FFmpeg's ALAC decoder.
Uint8List _makeVerbatimAlacPacket(List<(int, int)> stereoSamples) {
  final w = _BitWriter();
  w.write(1, 3); // ID_CPE (stereo pair)
  w.write(0, 4); // element_instance_tag
  w.write(0, 12); // unused
  w.write(1, 1); // hasSize = true (explicit outputSamples)
  w.write(0, 2); // extraBits = 0
  w.write(1, 1); // uncompressed = true
  w.write(stereoSamples.length, 32); // outputSamples
  for (final (left, right) in stereoSamples) {
    w.write(left & 0xffff, 16);
    w.write(right & 0xffff, 16);
  }
  w.write(7, 3); // ID_END
  return w.finish();
}

class _XorDecryptor implements TemariDecryptor {
  _XorDecryptor(this.mask);
  final int mask;
  bool closed = false;

  @override
  Uint8List decrypt(Uint8List data) {
    final out = Uint8List.fromList(data);
    final aligned = out.length & ~15;
    for (var i = 0; i < aligned; i++) {
      out[i] ^= mask;
    }
    return out;
  }

  @override
  void close() {
    closed = true;
  }
}

Uint8List _buildInitSegment({required String codec, int sampleRate = 44100}) {
  final ftyp = _box('ftyp', [Uint8List.fromList(ascii.encode('isom'))]);
  final mvhd = _fullBox('mvhd', 0, [
    Uint8List(8), // creation/mod time
    _u32(sampleRate), // timescale
    _u32(0), // duration
    Uint8List(80),
  ]);
  final tkhd = _fullBox('tkhd', 0, [
    Uint8List(12),
    _u32(1), // track id
    _u32(0),
    _u32(0), // duration
    Uint8List(60),
  ]);
  final mdhd = _fullBox('mdhd', 0, [
    Uint8List(8),
    _u32(sampleRate), // timescale
    _u32(0), // duration
    Uint8List(4),
  ]);
  final sinf = _box('sinf', [
    _box('frma', [Uint8List.fromList(ascii.encode(codec))]),
  ]);
  final codecChild =
      codec == 'alac'
          ? _box('alac', [
            _u32(0), // version/flags
            _u32(4096), // frameLength
            Uint8List.fromList([
              0, // compatibleVersion
              16, // bitDepth
              40, // pb
              10, // mb
              14, // kb
              2, // channels
              0,
              255, // maxRun
            ]),
            _u32(0), // maxCodedFrameSize
            _u32(0), // avgBitRate
            _u32(sampleRate),
          ])
          : _box('esds', [Uint8List(8)]);
  final stsd = _fullBox('stsd', 0, [
    _u32(1),
    _box('enca', [Uint8List(28), codecChild, sinf]),
  ]);
  final stbl = _box('stbl', [stsd]);
  final minf = _box('minf', [stbl]);
  final mdia = _box('mdia', [mdhd, minf]);
  final trak = _box('trak', [tkhd, mdia]);
  final mvex = _box('mvex', [
    _fullBox('trex', 0, [_u32(1), _u32(1), _u32(0), _u32(0), _u32(0)]),
  ]);
  final moov = _box('moov', [mvhd, trak, mvex]);
  return _concat([ftyp, moov]);
}

Uint8List _buildFragment({
  required List<Uint8List> samples,
  required List<int> durations,
  List<List<(int, int)>>? subsamples,
}) {
  final samplePayload = _concat(samples);
  final trunEntries = <Uint8List>[];
  for (var i = 0; i < samples.length; i++) {
    trunEntries.add(_u32(durations[i]));
    trunEntries.add(_u32(samples[i].length));
  }
  final trun = _fullBox('trun', 0x300, [_u32(samples.length), ...trunEntries]);
  final tfhd = _fullBox('tfhd', 0, [_u32(1)]);
  final trafChildren = <Uint8List>[tfhd, trun];
  if (subsamples != null) {
    final sencParts = <Uint8List>[_u32(samples.length)];
    for (final list in subsamples) {
      sencParts.add(_u16(list.length));
      for (final (clear, protected) in list) {
        sencParts.add(_u16(clear));
        sencParts.add(_u32(protected));
      }
    }
    trafChildren.add(_fullBox('senc', 0x02, sencParts));
  }
  final moof = _box('moof', [_box('traf', trafChildren)]);
  final mdat = _box('mdat', [samplePayload]);
  return _concat([moof, mdat]);
}

void main() {
  useBrowserPlugins();
  test('validateAppleUrl enforces HTTPS Apple domains by default', () {
    expect(
      validateAppleUrl(
        'https://audio-ssl.itunes.apple.com/hls/playlist.m3u8',
      ).host,
      'audio-ssl.itunes.apple.com',
    );
    expect(
      () => validateAppleUrl('https://evil.example.com/playlist.m3u8'),
      throwsFormatException,
    );
    expect(
      () => validateAppleUrl('http://audio-ssl.itunes.apple.com/a.m3u8'),
      throwsFormatException,
    );
    expect(
      () => validateAppleUrl('http://127.0.0.1:8080/a.m3u8'),
      throwsFormatException,
    );
    expect(
      validateAppleUrl(
        'http://127.0.0.1:8080/a.m3u8',
        allowLoopback: true,
      ).host,
      '127.0.0.1',
    );
  });

  test('native LibreMPEG decodes a real ALAC packet and Temari rejects bad JSON safely', () {
    expect(
      () => NativeTemariDecryptor.fromTemplate({'invalid': true}),
      throwsFormatException,
    );

    final decoder = NativeAlacDecoder(
      frameLength: 4096,
      bitDepth: 16,
      channels: 2,
      sampleRate: 44100,
    );
    try {
      final packet = _makeVerbatimAlacPacket([
        (16384, -16384),
        (8192, -8192),
        (0, 32767),
        (-32768, 0),
      ]);
      final floats = decoder.decodePacket(packet);
      expect(floats.length, 8);
      expect(floats[0], closeTo(0.5, 0.001));
      expect(floats[1], closeTo(-0.5, 0.001));
      expect(floats[2], closeTo(0.25, 0.001));
      expect(floats[3], closeTo(-0.25, 0.001));
      expect(floats[4], closeTo(0.0, 0.001));
      expect(floats[5], closeTo(32767 / 32768, 0.001));
      expect(floats[6], closeTo(-1.0, 0.001));
      expect(floats[7], closeTo(0.0, 0.001));
    } finally {
      decoder.close();
    }
  });

  test('AppleAudioStream serves decrypted AAC MP4 with full and seek ranges via PluginStreamServer', () async {
    final init = _buildInitSegment(codec: 'mp4a');
    final plain1 = Uint8List.fromList(List.generate(36, (i) => i + 1));
    final plain2 = Uint8List.fromList(List.generate(32, (i) => i + 100));
    const xorMask = 0x5a;
    // Sample 1: 4 clear bytes + 32 protected bytes
    final cipher1 = Uint8List.fromList(plain1);
    for (var i = 4; i < 36; i++) {
      cipher1[i] ^= xorMask;
    }
    // Sample 2: 0 clear + 32 protected bytes
    final cipher2 = Uint8List.fromList(plain2);
    for (var i = 0; i < 32; i++) {
      cipher2[i] ^= xorMask;
    }
    final frag = _buildFragment(
      samples: [cipher1, cipher2],
      durations: [1024, 1024],
      subsamples: [
        [(4, 32)],
        [(0, 32)],
      ],
    );
    final fileBytes = _concat([init, frag]);

    var keyRequests = 0;
    String? seenMusicId;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      if (path == '/master.m3u8') {
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=1000000,CODECS="alac"\n'
          '/alac.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=256000,CODECS="mp4a.40.2"\n'
          '/aac.m3u8\n',
        );
      } else if (path == '/aac.m3u8') {
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-MAP:URI="/audio.m4s",BYTERANGE="${init.length}@0"\n'
          '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://itunes.apple.com/P123/s1/e1"\n'
          '#EXT-X-BYTERANGE:${frag.length}@${init.length}\n'
          '/audio.m4s\n',
        );
      } else if (path == '/audio.m4s') {
        final match = RegExp(r'^bytes=(\d+)-(\d+)$')
            .firstMatch(req.headers.value('range')!)!;
        final start = int.parse(match[1]!);
        final end = int.parse(match[2]!);
        req.response.statusCode = 206;
        req.response.headers.set(
          'content-range',
          'bytes $start-$end/${fileBytes.length}',
        );
        req.response.add(fileBytes.sublist(start, end + 1));
      } else if (path == '/music/key') {
        keyRequests++;
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        seenMusicId = body['musicId'] as String?;
        req.response.write(jsonEncode({'code': 200, 'data': {'mask': xorMask}}));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final created = <_XorDecryptor>[];
    final stream = await AppleAudioStream.open(
      url: 'http://127.0.0.1:${server.port}/master.m3u8',
      adamId: '987654',
      keyUrl: 'http://127.0.0.1:${server.port}/music/key',
      codec: 'aac',
      allowLoopback: true,
      temariFactory: (template) {
        final d = _XorDecryptor((template as Map)['mask'] as int);
        created.add(d);
        return d;
      },
    );
    final proxy = await PluginStreamServer.start(stream);
    final client = HttpClient();
    try {
      expect(stream.contentType, 'audio/mp4');
      final fullReq = await client.getUrl(proxy.uri);
      final fullRes = await fullReq.close();
      expect(fullRes.statusCode, 200);
      expect(fullRes.headers.contentType?.mimeType, 'audio/mp4');
      final fullBytes = Uint8List.fromList(
        await fullRes.expand((chunk) => chunk).toList(),
      );
      expect(fullBytes.length, stream.length);
      // Verify reconstructed MP4 contains clean mp4a (sinf stripped) and decrypted payload at the tail.
      expect(ascii.decode(fullBytes.sublist(4, 8)), 'ftyp');
      final payloadStart = fullBytes.length - plain1.length - plain2.length;
      expect(
        fullBytes.sublist(payloadStart),
        _concat([plain1, plain2]),
      );

      // Verify random-access Range seek across sample boundary reuses cached decryptor.
      final seekStart = payloadStart + 20;
      final seekEnd = fullBytes.length - 5;
      final seekReq = await client.getUrl(proxy.uri);
      seekReq.headers.set('range', 'bytes=$seekStart-$seekEnd');
      final seekRes = await seekReq.close();
      expect(seekRes.statusCode, 206);
      final seekBytes = Uint8List.fromList(
        await seekRes.expand((chunk) => chunk).toList(),
      );
      expect(seekBytes, fullBytes.sublist(seekStart, seekEnd + 1));
      expect(keyRequests, 1);
      expect(seenMusicId, '987654');
    } finally {
      client.close(force: true);
      proxy.close();
      await server.close(force: true);
    }
    expect(created.single.closed, isTrue);
  });

  test('AppleAudioStream decodes native ALAC into seekable IEEE float WAV', () async {
    final init = _buildInitSegment(codec: 'alac', sampleRate: 44100);
    final pkt1 = _makeVerbatimAlacPacket([
      (16384, -16384),
      (8192, -8192),
    ]);
    final pkt2 = _makeVerbatimAlacPacket([
      (0, 32767),
      (-32768, 0),
    ]);
    final frag = _buildFragment(
      samples: [pkt1, pkt2],
      durations: [2, 2],
    );
    final fileBytes = _concat([init, frag]);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/alac.m3u8') {
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-MAP:URI="/alac.m4s",BYTERANGE="${init.length}@0"\n'
          '#EXT-X-KEY:METHOD=NONE\n'
          '#EXT-X-BYTERANGE:${frag.length}@${init.length}\n'
          '/alac.m4s\n',
        );
      } else if (req.uri.path == '/alac.m4s') {
        final match = RegExp(r'^bytes=(\d+)-(\d+)$')
            .firstMatch(req.headers.value('range')!)!;
        final start = int.parse(match[1]!);
        final end = int.parse(match[2]!);
        req.response.statusCode = 206;
        req.response.headers.set(
          'content-range',
          'bytes $start-$end/${fileBytes.length}',
        );
        req.response.add(fileBytes.sublist(start, end + 1));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final stream = await AppleAudioStream.open(
      url: 'http://127.0.0.1:${server.port}/alac.m3u8',
      adamId: '111',
      keyUrl: 'http://127.0.0.1:${server.port}/music/key',
      codec: 'alac',
      allowLoopback: true,
    );
    final proxy = await PluginStreamServer.start(stream);
    final client = HttpClient();
    try {
      expect(stream.contentType, 'audio/wav');
      expect(stream.length, 44 + 4 * 2 * 4);

      final fullReq = await client.getUrl(proxy.uri);
      final fullRes = await fullReq.close();
      expect(fullRes.statusCode, 200);
      final wav = Uint8List.fromList(
        await fullRes.expand((chunk) => chunk).toList(),
      );
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
      final pcm = Float32List.sublistView(wav, 44);
      expect(pcm.length, 8);
      expect(pcm[0], closeTo(0.5, 0.001));
      expect(pcm[1], closeTo(-0.5, 0.001));
      expect(pcm[5], closeTo(32767 / 32768, 0.001));
      expect(pcm[6], closeTo(-1.0, 0.001));

      // Seek directly into second ALAC frame (starts at byte 44 + 16 = 60).
      final seekReq = await client.getUrl(proxy.uri);
      seekReq.headers.set('range', 'bytes=60-75');
      final seekRes = await seekReq.close();
      expect(seekRes.statusCode, 206);
      final slice = Uint8List.fromList(
        await seekRes.expand((chunk) => chunk).toList(),
      );
      expect(slice, wav.sublist(60, 76));
    } finally {
      client.close(force: true);
      proxy.close();
      await server.close(force: true);
    }
  });

  test('AppleAudioStream retries resets and prefetches each audio batch once', () async {
    final init = _buildInitSegment(codec: 'mp4a');
    final sample = Uint8List(32 * 1024)..last = 7;
    final frag = _buildFragment(
      samples: List.filled(16, sample),
      durations: List.filled(16, 1024),
    );
    final fileBytes = _concat([init, frag]);

    var m3u8Attempts = 0;
    var rangeAttempts = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/media.m3u8') {
        m3u8Attempts++;
        if (m3u8Attempts == 1) {
          final socket = await req.response.detachSocket(writeHeaders: false);
          socket.destroy();
          return;
        }
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-MAP:URI="/audio.m4s",BYTERANGE="${init.length}@0"\n'
          '#EXT-X-KEY:METHOD=NONE\n'
          '#EXT-X-BYTERANGE:${frag.length}@${init.length}\n'
          '/audio.m4s\n',
        );
      } else if (req.uri.path == '/audio.m4s') {
        rangeAttempts++;
        if (rangeAttempts == 1) {
          final socket = await req.response.detachSocket(writeHeaders: false);
          socket.destroy();
          return;
        }
        final match = RegExp(r'^bytes=(\d+)-(\d+)$')
            .firstMatch(req.headers.value('range')!)!;
        final start = int.parse(match[1]!);
        final end = int.parse(match[2]!);
        req.response.statusCode = 206;
        req.response.headers.set(
          'content-range',
          'bytes $start-$end/${fileBytes.length}',
        );
        req.response.add(fileBytes.sublist(start, end + 1));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final stream = await AppleAudioStream.open(
      url: 'http://127.0.0.1:${server.port}/media.m3u8',
      adamId: '222',
      keyUrl: 'http://127.0.0.1:${server.port}/music/key',
      codec: 'aac',
      allowLoopback: true,
    );
    try {
      final bytes = Uint8List.fromList(
        await stream.readRange(0, stream.length).expand((x) => x).toList(),
      );
      expect(bytes.sublist(bytes.length - sample.length), sample);
      expect(m3u8Attempts, 2);
      // Failed init, retried init, fragment header and two audio batches.
      expect(rangeAttempts, 5);
    } finally {
      stream.cancel();
      await server.close(force: true);
    }
  });

  test('PluginRuntime accepts apple-hls stream without audio.transform capability', () async {
    const runtime = PluginRuntime();
    const script = '''
export default {
  manifest:{apiVersion:1,id:'apple.test',name:'Apple',version:'1',providers:[
    {id:'am',name:'Apple Music',capabilities:['music.resolve']}]},
  resolve() {
    return {
      url:'https://audio-ssl.itunes.apple.com/test/master.m3u8',
      stream:{type:'apple-hls',adamId:'12345',keyUrl:'https://server.example/plugin/music/key',codec:'alac'}
    };
  }
}''';
    final resolved = await runtime.resolve(
      script: script,
      providerId: 'am',
      id: '12345',
    );
    expect(resolved['ok'], isTrue);
    expect(resolved['stream']['type'], 'apple-hls');
    expect(resolved['stream']['adamId'], '12345');
    expect(resolved['stream']['keyUrl'], 'https://server.example/plugin/music/key');
  });
}
