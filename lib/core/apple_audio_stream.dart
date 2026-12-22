import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'apple_audio_native.dart';
import 'plugin_manifest.dart';
import 'plugin_runtime.dart';
import 'plugin_stream.dart';

typedef TemariFactory = TemariDecryptor Function(Object template);
typedef AlacDecoderFactory =
    AlacPacketDecoder Function({
      required int frameLength,
      required int bitDepth,
      required int channels,
      required int sampleRate,
    });

const _requestTimeout = Duration(seconds: 30);
const _connectTimeout = Duration(seconds: 15);
const _keyTimeout = Duration(seconds: 20);
const _initialHeaderProbe = 16 * 1024;
const _segmentConcurrency = 6;
const _maxFetchAttempts = 3;
const _appleUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/17.0 Safari/605.1.15';
const _maxInitBytes = 1024 * 1024;
const _maxRangeBytes = 2 * 1024 * 1024;
const _probeBatchBytes = 64 * 1024;
const _sampleBatchBytes = 256 * 1024;
const _maxCachedBatches = 4;
const _mp4ChunkBytes = 64 * 1024;
const _wavHeaderBytes = 44;
const _floatBytes = 4;
const _defaultKeyUri = 'skd://itunes.apple.com/P000000000/s1/e1';

HttpClient _createAppleHttpClient() =>
    HttpClient()
      ..connectionTimeout = _connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 6
      ..userAgent = _appleUserAgent;

Uri validateAppleUrl(String value, {bool allowLoopback = false}) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    throw const FormatException('Apple Music 地址无效');
  }
  final loopback =
      allowLoopback &&
      uri.scheme == 'http' &&
      const ['127.0.0.1', 'localhost', '::1'].contains(uri.host);
  if (loopback) return uri;
  final host = uri.host.toLowerCase();
  final allowedHost =
      host == 'apple.com' ||
      host.endsWith('.apple.com') ||
      host == 'itunes.apple.com' ||
      host.endsWith('.itunes.apple.com');
  if (uri.scheme != 'https' || uri.hasPort || !allowedHost) {
    throw const FormatException('Apple Music 地址无效');
  }
  return uri;
}

/// Locally decrypts and serves Apple Music HLS (AAC MP4 / ALAC WAV) directly
/// from Apple CDN so audio traffic never passes through the Rengar server.
class AppleAudioStream implements LocalAudioStreamSource {
  AppleAudioStream._({
    required this.length,
    required this.contentType,
    required this._cdnClient,
    required this._fileUrl,
    required this._adamId,
    required this._keyUrl,
    required this._keyHeaders,
    required this._samples,
    required this._sampleOffsets,
    required this._mp4Header,
    required this._alac,
    required this._wavHeader,
    required this._allowLoopback,
    required this._temariFactory,
    required this._alacFactory,
  });

  @override
  final int length;

  @override
  final String contentType;

  final HttpClient _cdnClient;
  final Uri _fileUrl;
  final String _adamId;
  final Uri _keyUrl;
  final Map<String, String> _keyHeaders;
  final List<_Sample> _samples;
  final Uint32List _sampleOffsets;
  final Uint8List _mp4Header;
  final _AlacTrack? _alac;
  final Uint8List? _wavHeader;
  final bool _allowLoopback;
  final TemariFactory _temariFactory;
  final AlacDecoderFactory _alacFactory;

  final Set<HttpClient> _keyClients = {};
  final Map<String, TemariDecryptor> _decryptors = {};
  final Map<String, Future<TemariDecryptor>> _pendingDecryptors = {};
  final List<_CachedBatch> _batchCache = [];
  final Map<int, Future<_CachedBatch>> _pendingBatches = {};
  bool _cancelled = false;

  static Future<AppleAudioStream> open({
    required String url,
    required String adamId,
    required String keyUrl,
    String? codec,
    Map<String, String> keyHeaders = const {},
    PluginCancellationToken? cancellationToken,
    bool allowLoopback = false,
    TemariFactory? temariFactory,
    AlacDecoderFactory? alacFactory,
  }) async {
    if (cancellationToken?.isCancelled == true) {
      throw const PluginOperationCancelled();
    }
    final validatedKeyUrl = pluginUrl(keyUrl);
    final initialUrl = validateAppleUrl(url, allowLoopback: allowLoopback);
    final cdnClient = _createAppleHttpClient();
    var transferred = false;
    var openDone = false;

    if (cancellationToken != null) {
      unawaited(
        cancellationToken.whenCancelled.then((_) {
          if (!openDone) cdnClient.close();
        }),
      );
    }

    Future<_HttpBytes> fetchApple(Uri target, {String? range}) async {
      if (cancellationToken?.isCancelled == true) {
        throw const PluginOperationCancelled();
      }
      try {
        return await _fetchApple(
          target,
          client: cdnClient,
          range: range,
          allowLoopback: allowLoopback,
          isCancelled: () => cancellationToken?.isCancelled == true,
        );
      } catch (_) {
        if (cancellationToken?.isCancelled == true) {
          throw const PluginOperationCancelled();
        }
        rethrow;
      }
    }

    try {
      var playlistUrl = initialUrl;
      var playlistText = (await fetchApple(playlistUrl)).text;
      final variants = _parseMasterPlaylist(playlistUrl, playlistText);
      if (variants.isNotEmpty) {
        final preferAlac = codec?.toLowerCase() == 'alac';
        final chosen =
            (preferAlac
                ? variants.where(_isAlacVariant).firstOrNull
                : variants.where((v) => !_isAlacVariant(v)).firstOrNull) ??
            variants.first;
        playlistUrl = chosen.uri;
        playlistText = (await fetchApple(playlistUrl)).text;
      }

      final media = _parseMediaPlaylist(playlistUrl, playlistText);
      final fileUrl = validateAppleUrl(
        media.fileUrl.toString(),
        allowLoopback: allowLoopback,
      );
      final initLen = media.init.end - media.init.start + 1;
      if (initLen > _maxInitBytes) {
        throw const FormatException('HLS 初始化段过大');
      }
      final initResp = await fetchApple(
        fileUrl,
        range: 'bytes=${media.init.start}-${media.init.end}',
      );
      final initBytes = Uint8List.sublistView(initResp.bytes, 0, initLen);

      final ftyp = _readBoxChecked(initBytes, 0);
      if (ftyp == null || ftyp.type != 'ftyp') {
        throw const FormatException('初始化段开头不是 ftyp');
      }
      final moov = _readBoxChecked(initBytes, ftyp.end);
      if (moov == null || moov.type != 'moov') {
        throw const FormatException('初始化段缺少 moov');
      }
      final trak = _findChild(initBytes, moov, 'trak');
      final mdia = trak == null ? null : _findChild(initBytes, trak, 'mdia');
      final minf = mdia == null ? null : _findChild(initBytes, mdia, 'minf');
      final stbl = minf == null ? null : _findChild(initBytes, minf, 'stbl');
      final stsd = stbl == null ? null : _findChild(initBytes, stbl, 'stsd');
      if (trak == null ||
          mdia == null ||
          minf == null ||
          stbl == null ||
          stsd == null) {
        throw const FormatException('初始化段结构不完整');
      }

      final entry = _readBoxChecked(initBytes, stsd.body + 8);
      if (entry == null || entry.end > stsd.end || entry.body + 28 > entry.end) {
        throw const FormatException('音频样本描述不完整');
      }
      final entryChildren = _children(
        initBytes,
        _Mp4Box(entry.type, entry.start, entry.end, entry.body + 28),
      );
      final sinf = entryChildren.where((b) => b.type == 'sinf').firstOrNull;
      final frma = sinf == null ? null : _findChild(initBytes, sinf, 'frma');
      final realCodec =
          (frma != null && frma.body + 4 <= frma.end)
              ? ascii.decode(initBytes.sublist(frma.body, frma.body + 4))
              : entry.type;
      if (realCodec != 'alac' && realCodec != 'mp4a') {
        throw FormatException('暂不支持的 Apple 音频编码：$realCodec');
      }

      final cleanStsd = _fullBox('stsd', [
        _u32(1),
        _box(realCodec, [
          initBytes.sublist(entry.body, entry.body + 28),
          for (final child in entryChildren)
            if (!identical(child, sinf))
              initBytes.sublist(child.start, child.end),
        ]),
      ]);

      final mvex = _findChild(initBytes, moov, 'mvex');
      final trex = mvex == null ? null : _findChild(initBytes, mvex, 'trex');
      final defaults =
          trex != null && trex.body + 20 <= trex.end
              ? _TrackDefaults(
                duration: _readU32(initBytes, trex.body + 12),
                size: _readU32(initBytes, trex.body + 16),
              )
              : const _TrackDefaults(duration: 0, size: 0);

      final mdhd = _findChild(initBytes, mdia, 'mdhd');
      final mvhd = _findChild(initBytes, moov, 'mvhd');
      final tkhd = _findChild(initBytes, trak, 'tkhd');
      if (mdhd == null || mvhd == null || tkhd == null) {
        throw const FormatException('初始化段缺少时长信息');
      }
      final mdhdScale = _readU32(
        initBytes,
        mdhd.body + (initBytes[mdhd.body] == 1 ? 20 : 12),
      );
      final mvhdScale = _readU32(
        initBytes,
        mvhd.body + (initBytes[mvhd.body] == 1 ? 20 : 12),
      );
      if (mdhdScale <= 0 || mvhdScale <= 0) {
        throw const FormatException('MP4 时基无效');
      }

      _AlacConfig? alacConfig;
      if (realCodec == 'alac') {
        final alacBox = entryChildren.where((b) => b.type == 'alac').firstOrNull;
        if (alacBox == null || alacBox.end - alacBox.body < 28) {
          throw const FormatException('ALAC 解码配置不完整');
        }
        final frameLength = _readU32(initBytes, alacBox.body + 4);
        final bitDepth = initBytes[alacBox.body + 9];
        final channels = initBytes[alacBox.body + 13];
        final sampleRate = _readU32(initBytes, alacBox.body + 24);
        if (frameLength < 1 ||
            frameLength > 65536 ||
            !const [16, 20, 24, 32].contains(bitDepth) ||
            channels < 1 ||
            channels > 8 ||
            sampleRate < 1 ||
            sampleRate > 384000) {
          throw const FormatException('ALAC 解码配置无效');
        }
        alacConfig = _AlacConfig(
          frameLength: frameLength,
          bitDepth: bitDepth,
          channels: channels,
          sampleRate: sampleRate,
        );
      }

      final segmentSamples = await _mapConcurrent(
        media.segments,
        _segmentConcurrency,
        (segment) async {
          final maxProbe = min(segment.end - segment.start + 1, _maxInitBytes);
          var probeSize = min(maxProbe, _initialHeaderProbe);
          while (true) {
            final resp = await fetchApple(
              fileUrl,
              range: 'bytes=${segment.start}-${segment.start + probeSize - 1}',
            );
            final parsed = _parseSegmentSamples(resp.bytes, defaults, segment);
            if (parsed != null) return parsed;
            if (probeSize >= maxProbe) {
              throw const FormatException('HLS 分片头解析失败');
            }
            probeSize = min(probeSize * 4, maxProbe);
          }
        },
      );

      final samples = <_Sample>[
        for (final list in segmentSamples) ...list,
      ];
      if (samples.isEmpty) {
        throw const FormatException('HLS 清单没有音频样本');
      }
      final durations = <int>[
        for (final sample in samples)
          sample.duration != 0
              ? sample.duration
              : (alacConfig != null
                  ? ((alacConfig.frameLength * mdhdScale) /
                          alacConfig.sampleRate)
                      .round()
                  : 0),
      ];
      if (durations.any((d) => d <= 0)) {
        throw const FormatException('HLS 样本时长无效');
      }

      var totalSampleBytes = 0;
      for (final sample in samples) {
        totalSampleBytes += sample.size;
      }
      var totalMediaDuration = 0;
      for (final duration in durations) {
        totalMediaDuration += duration;
      }
      final totalMovieDuration =
          ((totalMediaDuration * mvhdScale) / mdhdScale).round();

      Uint8List buildMoov(Uint32List chunkOffsets) {
        final sttsRuns = <(int, int)>[];
        for (final d in durations) {
          if (sttsRuns.isNotEmpty && sttsRuns.last.$2 == d) {
            sttsRuns[sttsRuns.length - 1] = (sttsRuns.last.$1 + 1, d);
          } else {
            sttsRuns.add((1, d));
          }
        }
        final stts = _fullBox('stts', [
          _u32(sttsRuns.length),
          for (final (count, delta) in sttsRuns) ...[_u32(count), _u32(delta)],
        ]);
        final stsz = _fullBox('stsz', [
          _u32(0),
          _u32(samples.length),
          for (final sample in samples) _u32(sample.size),
        ]);
        final stsc = _fullBox('stsc', [_u32(1), _u32(1), _u32(1), _u32(1)]);
        final stco = _fullBox('stco', [
          _u32(chunkOffsets.length),
          for (final offset in chunkOffsets) _u32(offset),
        ]);
        final newStbl = _box('stbl', [cleanStsd, stts, stsz, stsc, stco]);
        final newMinf = _box('minf', [
          for (final child in _children(initBytes, minf))
            if (child.type != 'stbl') initBytes.sublist(child.start, child.end),
          newStbl,
        ]);
        final newMdia = _box('mdia', [
          _patchDuration(initBytes, mdhd, totalMediaDuration),
          for (final child in _children(initBytes, mdia))
            if (child.type != 'mdhd' && child.type != 'minf')
              initBytes.sublist(child.start, child.end),
          newMinf,
        ]);
        final newTrak = _box('trak', [
          _patchDuration(initBytes, tkhd, totalMovieDuration),
          newMdia,
        ]);
        return _box('moov', [
          _patchDuration(initBytes, mvhd, totalMovieDuration),
          newTrak,
        ]);
      }

      final ftypBytes = initBytes.sublist(ftyp.start, ftyp.end);
      final moovSize =
          alacConfig != null ? 0 : buildMoov(Uint32List(samples.length)).length;
      final dataStart = alacConfig != null ? 0 : ftypBytes.length + moovSize + 8;
      final totalMp4Size = dataStart + totalSampleBytes;
      if (totalMp4Size > 0xffffffff) {
        throw const FormatException('曲目过大，超出 32 位偏移');
      }

      final sampleOffsets = Uint32List(samples.length + 1);
      sampleOffsets[0] = dataStart;
      for (var i = 0; i < samples.length; i++) {
        sampleOffsets[i + 1] = sampleOffsets[i] + samples[i].size;
      }

      Uint8List mp4Header = Uint8List(0);
      _AlacTrack? alacTrack;
      Uint8List? wavHeader;
      late final int outputLength;
      late final String contentType;

      if (alacConfig != null) {
        final pcmStarts = <int>[0];
        var acc = 0;
        for (final d in durations) {
          acc += d;
          pcmStarts.add(((acc * alacConfig.sampleRate) / mdhdScale).round());
        }
        alacTrack = _AlacTrack(
          config: alacConfig,
          pcmStarts: pcmStarts,
        );
        wavHeader = _buildWavHeader(alacTrack);
        final dataBytes = ByteData.sublistView(wavHeader).getUint32(40, Endian.little);
        outputLength = wavHeader.length + dataBytes;
        contentType = 'audio/wav';
      } else {
        mp4Header = _concat([
          ftypBytes,
          buildMoov(Uint32List.sublistView(sampleOffsets, 0, samples.length)),
          _u32(totalSampleBytes + 8),
          Uint8List.fromList(ascii.encode('mdat')),
        ]);
        outputLength = totalMp4Size;
        contentType = 'audio/mp4';
      }

      final stream = AppleAudioStream._(
        length: outputLength,
        contentType: contentType,
        cdnClient: cdnClient,
        fileUrl: fileUrl,
        adamId: adamId,
        keyUrl: validatedKeyUrl,
        keyHeaders: Map<String, String>.unmodifiable(keyHeaders),
        samples: samples,
        sampleOffsets: sampleOffsets,
        mp4Header: mp4Header,
        alac: alacTrack,
        wavHeader: wavHeader,
        allowLoopback: allowLoopback,
        temariFactory: temariFactory ?? NativeTemariDecryptor.fromTemplate,
        alacFactory:
            alacFactory ??
            ({
              required int frameLength,
              required int bitDepth,
              required int channels,
              required int sampleRate,
            }) => NativeAlacDecoder(
              frameLength: frameLength,
              bitDepth: bitDepth,
              channels: channels,
              sampleRate: sampleRate,
            ),
      );
      transferred = true;
      stream._prefetchKeys();
      return stream;
    } finally {
      openDone = true;
      if (!transferred) cdnClient.close();
    }
  }

  void _prefetchKeys() {
    if (_cancelled) return;
    final seen = <String>{};
    for (final sample in _samples) {
      if (sample.keyUri.isNotEmpty && seen.add(sample.keyUri)) {
        _getDecryptor(sample.keyUri);
      }
    }
  }

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _cdnClient.close();
    final clients = _keyClients.toList();
    _keyClients.clear();
    for (final client in clients) {
      client.close();
    }
    for (final decryptor in _decryptors.values) {
      decryptor.close();
    }
    _decryptors.clear();
    _pendingDecryptors.clear();
    _batchCache.clear();
    _pendingBatches.clear();
  }

  @override
  Stream<List<int>> readRange(int start, int end) async* {
    if (_cancelled || start >= end) return;
    final smallProbe = end - start <= _probeBatchBytes;
    final maxBatchBytes = smallProbe ? _probeBatchBytes : _sampleBatchBytes;
    final prefetch = !smallProbe;
    try {
      if (_alac != null && _wavHeader != null) {
        final alac = _alac;
        final wavHeader = _wavHeader;
        if (start < _wavHeaderBytes) {
          yield Uint8List.sublistView(
            wavHeader,
            start,
            min(end, _wavHeaderBytes),
          );
        }
        if (end <= _wavHeaderBytes || _cancelled) return;
        final frameBytes = alac.config.channels * _floatBytes;
        final decoder = _alacFactory(
          frameLength: alac.config.frameLength,
          bitDepth: alac.config.bitDepth,
          channels: alac.config.channels,
          sampleRate: alac.config.sampleRate,
        );
        try {
          var pos = max(start, _wavHeaderBytes);
          var index = _upperBound(
            alac.pcmStarts,
            (pos - _wavHeaderBytes) ~/ frameBytes,
          );
          while (pos < end) {
            if (_cancelled) return;
            final expectedFrames =
                alac.pcmStarts[index + 1] - alac.pcmStarts[index];
            if (expectedFrames < 1 ||
                expectedFrames > alac.config.frameLength) {
              throw const FormatException('ALAC 样本时长无效');
            }
            final sample = await _readDecryptedSample(
              index,
              maxBatchBytes: maxBatchBytes,
              prefetch: prefetch,
            );
            if (_cancelled) return;
            final floats = decoder.decodePacket(sample);
            final rawBytes = Uint8List.view(
              floats.buffer,
              floats.offsetInBytes,
              floats.lengthInBytes,
            );
            final expectedBytes = expectedFrames * frameBytes;
            final pcmBytes = Uint8List(expectedBytes);
            final copyLen = min(rawBytes.length, expectedBytes);
            pcmBytes.setRange(0, copyLen, rawBytes);
            final chunkStart =
                _wavHeaderBytes + alac.pcmStarts[index] * frameBytes;
            final chunkEnd = min(end, chunkStart + pcmBytes.length);
            yield Uint8List.sublistView(
              pcmBytes,
              pos - chunkStart,
              chunkEnd - chunkStart,
            );
            pos = chunkEnd;
            index++;
          }
        } finally {
          decoder.close();
        }
      } else {
        for (var offset = start; offset < end;) {
          if (_cancelled) return;
          final last = min(end, offset + _mp4ChunkBytes);
          yield await _readVirtualMp4(
            offset,
            last - 1,
            maxBatchBytes: maxBatchBytes,
            prefetch: prefetch,
          );
          offset = last;
        }
      }
    } catch (_) {
      if (!_cancelled) rethrow;
    }
  }

  Future<Uint8List> _readVirtualMp4(
    int start,
    int endInclusive, {
    required int maxBatchBytes,
    required bool prefetch,
  }) async {
    final output = Uint8List(endInclusive - start + 1);
    final dataStart = _mp4Header.length;
    if (start < dataStart) {
      final headerEnd = min(dataStart, endInclusive + 1);
      output.setRange(0, headerEnd - start, _mp4Header, start);
    }
    var pos = max(start, dataStart);
    if (pos > endInclusive) return output;
    var index = _upperBound(_sampleOffsets, pos);
    while (pos <= endInclusive) {
      if (_cancelled) return output;
      final sample = await _readDecryptedSample(
        index,
        maxBatchBytes: maxBatchBytes,
        prefetch: prefetch,
      );
      final sampleEnd = min(endInclusive + 1, _sampleOffsets[index + 1]);
      output.setRange(
        pos - start,
        sampleEnd - start,
        sample,
        pos - _sampleOffsets[index],
      );
      pos = sampleEnd;
      index++;
    }
    return output;
  }

  Future<_CachedBatch> _fetchSampleBatch(
    int index, {
    int maxBatchBytes = _sampleBatchBytes,
  }) {
    final sample = _samples[index];
    for (var i = _batchCache.length - 1; i >= 0; i--) {
      final cached = _batchCache[i];
      if (cached.contains(sample.offset, sample.size)) {
        return Future.value(cached);
      }
    }
    final pending = _pendingBatches[sample.offset];
    if (pending != null) return pending;

    var batchEnd = sample.offset + sample.size;
    for (var next = index + 1; next < _samples.length; next++) {
      final candidate = _samples[next];
      if (candidate.offset != batchEnd ||
          batchEnd + candidate.size - sample.offset > maxBatchBytes) {
        break;
      }
      batchEnd += candidate.size;
    }

    final future = _fetchApple(
      _fileUrl,
      client: _cdnClient,
      range: 'bytes=${sample.offset}-${batchEnd - 1}',
      allowLoopback: _allowLoopback,
      isCancelled: () => _cancelled,
    ).then((fetched) {
      final batch = _CachedBatch(sample.offset, fetched.bytes);
      if (!_cancelled) {
        _batchCache.add(batch);
        while (_batchCache.length > _maxCachedBatches) {
          _batchCache.removeAt(0);
        }
      }
      return batch;
    }).whenComplete(() {
      _pendingBatches.remove(sample.offset);
    });
    future.ignore();
    _pendingBatches[sample.offset] = future;
    return future;
  }

  void _prefetchNextBatch(int currentIndex, int maxBatchBytes) {
    if (_cancelled) return;
    final sample = _samples[currentIndex];
    var batchEnd = sample.offset + sample.size;
    var nextIndex = currentIndex + 1;
    while (nextIndex < _samples.length) {
      final candidate = _samples[nextIndex];
      if (candidate.offset != batchEnd ||
          batchEnd + candidate.size - sample.offset > maxBatchBytes) {
        break;
      }
      batchEnd += candidate.size;
      nextIndex++;
    }
    if (nextIndex >= _samples.length) return;
    final nextSample = _samples[nextIndex];
    for (final cached in _batchCache) {
      if (cached.contains(nextSample.offset, nextSample.size)) return;
    }
    if (_pendingBatches.containsKey(nextSample.offset)) return;
    _fetchSampleBatch(nextIndex, maxBatchBytes: maxBatchBytes);
  }

  Future<Uint8List> _readDecryptedSample(
    int index, {
    required int maxBatchBytes,
    required bool prefetch,
  }) async {
    if (_cancelled) throw const FormatException('Apple Music 音轨已关闭');
    final sample = _samples[index];
    final batchFuture = _fetchSampleBatch(index, maxBatchBytes: maxBatchBytes);
    final decryptorFuture =
        sample.keyUri.isEmpty ? null : _getDecryptor(sample.keyUri);
    final batch = await batchFuture;
    if (_cancelled) throw const FormatException('Apple Music 音轨已关闭');
    if (prefetch) _prefetchNextBatch(index, maxBatchBytes);
    final data = batch.copySlice(sample.offset, sample.size);
    if (decryptorFuture == null) return data;

    final decryptor = await decryptorFuture;
    if (_cancelled) throw const FormatException('Apple Music 音轨已关闭');
    final subsamples = sample.subsamples;
    if (subsamples == null || subsamples.isEmpty) {
      return decryptor.decrypt(data);
    }
    var cursor = 0;
    for (final sub in subsamples) {
      cursor += sub.clear;
      final protectedEnd = cursor + sub.protected;
      if (protectedEnd > data.length) {
        throw const FormatException('HLS 子样本超出样本长度');
      }
      if (sub.protected > 0) {
        final decrypted = decryptor.decrypt(
          Uint8List.sublistView(data, cursor, protectedEnd),
        );
        data.setRange(cursor, protectedEnd, decrypted);
      }
      cursor = protectedEnd;
    }
    return data;
  }

  Future<TemariDecryptor> _getDecryptor(String keyUri) {
    final existing = _decryptors[keyUri];
    if (existing != null) return Future.value(existing);
    final pending = _pendingDecryptors[keyUri];
    if (pending != null) return pending;

    final future = _fetchDecryptor(keyUri).whenComplete(() {
      _pendingDecryptors.remove(keyUri);
    });
    future.ignore();
    _pendingDecryptors[keyUri] = future;
    return future;
  }

  Future<TemariDecryptor> _fetchDecryptor(String keyUri) async {
    Object? lastError;
    for (var attempt = 0; attempt < _maxFetchAttempts; attempt++) {
      if (_cancelled) throw const FormatException('Apple Music 音轨已关闭');
      final client = HttpClient()..connectionTimeout = _keyTimeout;
      _keyClients.add(client);
      try {
        final reqFuture = client.postUrl(_keyUrl);
        reqFuture.ignore();
        final request = await reqFuture.timeout(_keyTimeout);
        request.followRedirects = false;
        request.persistentConnection = false;
        _keyHeaders.forEach(request.headers.set);
        request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        final payload = jsonEncode({
          'source': 'am',
          'musicId': keyUri == _defaultKeyUri ? '0' : _adamId,
          'uri': keyUri,
        });
        request.write(payload);
        final resFuture = request.close();
        resFuture.ignore();
        final response = await resFuture.timeout(_keyTimeout);
        final raw = await _readResponseBytes(
          response,
          maxBytes: _maxRangeBytes,
          timeout: _keyTimeout,
          isCancelled: () => _cancelled,
        );
        if (_cancelled) throw const FormatException('Apple Music 音轨已关闭');
        if (response.statusCode >= 400) {
          throw FormatException('解密模板接口返回 ${response.statusCode}');
        }
        final decoded = jsonDecode(utf8.decode(raw));
        final template = decoded is Map ? (decoded['data'] ?? decoded) : null;
        if (template is! Map) {
          throw const FormatException('解密模板无效');
        }
        if (_cancelled) {
          throw const FormatException('Apple Music 音轨已关闭');
        }
        final decryptor = _temariFactory(template);
        if (_cancelled) {
          decryptor.close();
          throw const FormatException('Apple Music 音轨已关闭');
        }
        final existing = _decryptors[keyUri];
        if (existing != null) {
          decryptor.close();
          return existing;
        }
        _decryptors[keyUri] = decryptor;
        return decryptor;
      } catch (error) {
        if (_cancelled ||
            !_isRetryableNetworkError(error) ||
            attempt + 1 >= _maxFetchAttempts) {
          rethrow;
        }
        lastError = error;
        await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
      } finally {
        client.close();
        _keyClients.remove(client);
      }
    }
    throw lastError ?? const FormatException('解密模板获取失败');
  }
}

class _HttpBytes {
  const _HttpBytes(this.status, this.headers, this.bytes, this.text);
  final int status;
  final Map<String, String> headers;
  final Uint8List bytes;
  final String text;
}

bool _isRetryableNetworkError(Object error) =>
    error is HttpException ||
    error is SocketException ||
    error is HandshakeException ||
    error is TimeoutException;

Future<_HttpBytes> _fetchApple(
  Uri initialUrl, {
  required HttpClient client,
  String? range,
  required bool allowLoopback,
  required bool Function() isCancelled,
}) async {
  Object? lastError;
  for (var attempt = 0; attempt < _maxFetchAttempts; attempt++) {
    if (isCancelled()) {
      throw const FormatException('Apple Music 请求已取消');
    }
    try {
      return await _fetchAppleOnce(
        initialUrl,
        client: client,
        range: range,
        allowLoopback: allowLoopback,
        isCancelled: isCancelled,
        persistentConnection: attempt == 0,
      );
    } catch (error) {
      if (isCancelled() ||
          !_isRetryableNetworkError(error) ||
          attempt + 1 >= _maxFetchAttempts) {
        rethrow;
      }
      lastError = error;
      await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
    }
  }
  throw lastError ?? const FormatException('Apple CDN 读取失败');
}

Future<_HttpBytes> _fetchAppleOnce(
  Uri initialUrl, {
  required HttpClient client,
  String? range,
  required bool allowLoopback,
  required bool Function() isCancelled,
  required bool persistentConnection,
}) async {
  var current = initialUrl;
  for (var redirects = 0; redirects <= 5; redirects++) {
    if (isCancelled()) {
      throw const FormatException('Apple Music 请求已取消');
    }
    final reqFuture = client.getUrl(current);
    reqFuture.ignore();
    final request = await reqFuture.timeout(_requestTimeout);
    request.followRedirects = false;
    request.persistentConnection = persistentConnection;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (range != null) {
      request.headers.set(HttpHeaders.rangeHeader, range);
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
    } else {
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.apple.mpegurl, application/x-mpegURL, */*',
      );
    }
    final resFuture = request.close();
    resFuture.ignore();
    final response = await resFuture.timeout(_requestTimeout);
    if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
      await response.drain<void>().timeout(_requestTimeout);
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null || redirects == 5) {
        throw const FormatException('Apple Music 重定向无效');
      }
      current = validateAppleUrl(
        current.resolve(location).toString(),
        allowLoopback: allowLoopback,
      );
      continue;
    }
    final bytes = await _readResponseBytes(
      response,
      maxBytes: _maxRangeBytes,
      timeout: _requestTimeout,
      isCancelled: isCancelled,
    );
    if (isCancelled()) {
      throw const FormatException('Apple Music 请求已取消');
    }
    if (response.statusCode >= 400) {
      throw FormatException('Apple CDN 读取失败 (${response.statusCode})');
    }
    final headers = <String, String>{};
    response.headers.forEach((name, values) {
      if (values.isNotEmpty) headers[name.toLowerCase()] = values.join(', ');
    });
    if (range != null) {
      final reqMatch = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
      final contentRange = headers['content-range'];
      final resMatch =
          contentRange == null
              ? null
              : RegExp(
                r'^bytes (\d+)-(\d+)/(?:\d+|\*)$',
                caseSensitive: false,
              ).firstMatch(contentRange);
      if (response.statusCode != HttpStatus.partialContent ||
          reqMatch == null ||
          resMatch == null) {
        throw FormatException(
          'Apple CDN Range 响应无效（status=${response.statusCode}）',
        );
      }
      final reqStart = int.parse(reqMatch[1]!);
      final reqEnd = int.parse(reqMatch[2]!);
      final resStart = int.parse(resMatch[1]!);
      final resEnd = int.parse(resMatch[2]!);
      final expectedLen = reqEnd - reqStart + 1;
      if (resStart != reqStart ||
          resEnd != reqEnd ||
          bytes.length != expectedLen) {
        throw FormatException(
          'Apple CDN Range 字节不完整（requested=$range received=${bytes.length}）',
        );
      }
    }
    final text = range == null ? utf8.decode(bytes) : '';
    return _HttpBytes(response.statusCode, headers, bytes, text);
  }
  throw const FormatException('Apple Music 重定向无效');
}

Future<Uint8List> _readResponseBytes(
  HttpClientResponse response, {
  required int maxBytes,
  required Duration timeout,
  required bool Function() isCancelled,
}) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response.timeout(timeout)) {
    if (isCancelled()) break;
    if (builder.length + chunk.length > maxBytes) {
      throw const FormatException('Apple Music 响应体过大');
    }
    builder.add(chunk);
  }
  return builder.takeBytes();
}

/* ---------------- HLS playlist parsing ---------------- */

class _MasterVariant {
  const _MasterVariant({
    required this.codec,
    required this.uri,
  });
  final String codec;
  final Uri uri;
}

bool _isAlacVariant(_MasterVariant variant) =>
    variant.codec.split(',').any((part) => part.trim() == 'alac');

String? _hlsAttr(String attrs, String name) {
  final match = RegExp('(?:^|,)$name=("[^"]*"|[^,]*)').firstMatch(attrs);
  if (match == null) return null;
  final raw = match[1]!;
  if (raw.length >= 2 && raw.startsWith('"') && raw.endsWith('"')) {
    return raw.substring(1, raw.length - 1);
  }
  return raw;
}

List<_MasterVariant> _parseMasterPlaylist(Uri baseUrl, String text) {
  final lines = text.split(RegExp(r'\r?\n'));
  final variants = <_MasterVariant>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final attrs = line.substring(18);
    final next = i + 1 < lines.length ? lines[i + 1].trim() : '';
    if (next.isEmpty || next.startsWith('#')) continue;
    variants.add(
      _MasterVariant(
        codec: (_hlsAttr(attrs, 'CODECS') ?? '').toLowerCase(),
        uri: baseUrl.resolve(next),
      ),
    );
  }
  return variants;
}

class _ByteSpan {
  const _ByteSpan({required this.start, required this.end});
  final int start;
  final int end;
}

class _HlsSegment {
  const _HlsSegment({
    required this.start,
    required this.end,
    required this.keyUri,
  });
  final int start;
  final int end;
  final String keyUri;
}

class _MediaPlaylist {
  const _MediaPlaylist({
    required this.fileUrl,
    required this.init,
    required this.segments,
  });
  final Uri fileUrl;
  final _ByteSpan init;
  final List<_HlsSegment> segments;
}

_ByteSpan _parseByteRange(String value, int? fallbackStart) {
  final match = RegExp(r'^(\d+)(?:@(\d+))?$').firstMatch(value.trim());
  if (match == null) throw const FormatException('HLS 字节区间无效');
  final length = int.parse(match[1]!);
  final start = match[2] != null ? int.parse(match[2]!) : fallbackStart;
  if (start == null || start < 0 || length <= 0) {
    throw const FormatException('HLS 字节区间无效');
  }
  return _ByteSpan(start: start, end: start + length - 1);
}

_MediaPlaylist _parseMediaPlaylist(Uri baseUrl, String text) {
  Uri? initUrl;
  _ByteSpan? initSpan;
  Uri? fileUrl;
  String? pendingRange;
  var keyUri = '';
  final segments = <_HlsSegment>[];

  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.startsWith('#EXT-X-MAP:')) {
      final attrs = line.substring(11);
      final uriAttr = _hlsAttr(attrs, 'URI');
      final rangeAttr = _hlsAttr(attrs, 'BYTERANGE');
      if (uriAttr == null || rangeAttr == null) {
        throw const FormatException('HLS 初始化段缺少字节区间');
      }
      final resolved = baseUrl.resolve(uriAttr);
      final span = _parseByteRange(rangeAttr, 0);
      if (initSpan != null &&
          (resolved != initUrl ||
              span.start != initSpan.start ||
              span.end != initSpan.end)) {
        throw const FormatException('HLS 中途更换初始化段');
      }
      initUrl = resolved;
      initSpan = span;
    } else if (line.startsWith('#EXT-X-KEY:')) {
      final attrs = line.substring(11);
      final method = _hlsAttr(attrs, 'METHOD');
      final uriAttr = _hlsAttr(attrs, 'URI');
      if (method == 'NONE') {
        keyUri = '';
      } else if (uriAttr != null && uriAttr.startsWith('skd:')) {
        keyUri = uriAttr;
      }
    } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
      pendingRange = line.substring(17);
    } else if (line.isNotEmpty && !line.startsWith('#') && pendingRange != null) {
      final resolved = baseUrl.resolve(line);
      if (fileUrl != null && resolved != fileUrl) {
        throw const FormatException('HLS 音频分片位于多个文件');
      }
      fileUrl = resolved;
      final fallbackStart =
          segments.isNotEmpty
              ? segments.last.end + 1
              : (initSpan != null ? initSpan.end + 1 : null);
      final span = _parseByteRange(pendingRange, fallbackStart);
      segments.add(
        _HlsSegment(start: span.start, end: span.end, keyUri: keyUri),
      );
      pendingRange = null;
    }
  }

  if (fileUrl == null || segments.isEmpty) {
    throw const FormatException('HLS 清单没有音频分片');
  }
  if (initUrl != null && initUrl != fileUrl) {
    throw const FormatException('HLS 初始化段与分片位于不同文件');
  }
  final init = initSpan ?? _ByteSpan(start: 0, end: segments.first.start - 1);
  if (init.end < init.start) {
    throw const FormatException('HLS 清单缺少初始化段');
  }
  return _MediaPlaylist(fileUrl: fileUrl, init: init, segments: segments);
}

/* ---------------- MP4 / fMP4 parsing & building ---------------- */

class _Mp4Box {
  const _Mp4Box(this.type, this.start, this.end, this.body);
  final String type;
  final int start;
  final int end;
  final int body;
}

class _TrackDefaults {
  const _TrackDefaults({required this.duration, required this.size});
  final int duration;
  final int size;
}

class _Subsample {
  const _Subsample({required this.clear, required this.protected});
  final int clear;
  final int protected;
}

class _Sample {
  _Sample({
    required this.offset,
    required this.size,
    required this.duration,
    required this.keyUri,
  });
  final int offset;
  final int size;
  final int duration;
  final String keyUri;
  List<_Subsample>? subsamples;
}

class _AlacConfig {
  const _AlacConfig({
    required this.frameLength,
    required this.bitDepth,
    required this.channels,
    required this.sampleRate,
  });
  final int frameLength;
  final int bitDepth;
  final int channels;
  final int sampleRate;
}

class _AlacTrack {
  const _AlacTrack({required this.config, required this.pcmStarts});
  final _AlacConfig config;
  final List<int> pcmStarts;
}

class _CachedBatch {
  const _CachedBatch(this.start, this.bytes);
  final int start;
  final Uint8List bytes;

  bool contains(int offset, int size) =>
      bytes.isNotEmpty && offset >= start && offset + size <= start + bytes.length;

  Uint8List copySlice(int offset, int size) {
    final relative = offset - start;
    return Uint8List.fromList(
      Uint8List.sublistView(bytes, relative, relative + size),
    );
  }
}

int _readU32(Uint8List bytes, int offset) =>
    ((bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3]) &
    0xffffffff;

_Mp4Box? _readBoxHeader(Uint8List bytes, int offset) {
  if (offset + 8 > bytes.length) return null;
  var size = _readU32(bytes, offset);
  final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
  var headerLen = 8;
  if (size == 1) {
    if (offset + 16 > bytes.length) return null;
    size = _readU32(bytes, offset + 8) * 4294967296 + _readU32(bytes, offset + 12);
    headerLen = 16;
  } else if (size == 0) {
    size = bytes.length - offset;
  }
  if (size < headerLen) return null;
  return _Mp4Box(type, offset, offset + size, offset + headerLen);
}

_Mp4Box? _readBoxChecked(Uint8List bytes, int offset) {
  final box = _readBoxHeader(bytes, offset);
  if (box == null || box.end > bytes.length) return null;
  return box;
}

List<_Mp4Box> _children(Uint8List bytes, _Mp4Box parent) {
  final out = <_Mp4Box>[];
  var cursor = parent.body;
  while (cursor < parent.end) {
    final child = _readBoxChecked(bytes, cursor);
    if (child == null) break;
    out.add(child);
    cursor = child.end;
  }
  return out;
}

_Mp4Box? _findChild(Uint8List bytes, _Mp4Box parent, String type) {
  for (final child in _children(bytes, parent)) {
    if (child.type == type) return child;
  }
  return null;
}

Uint8List _u32(int value) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, value & 0xffffffff, Endian.big);
  return out;
}

Uint8List _concat(List<Uint8List> parts) {
  var total = 0;
  for (final part in parts) {
    total += part.length;
  }
  final out = Uint8List(total);
  var offset = 0;
  for (final part in parts) {
    out.setAll(offset, part);
    offset += part.length;
  }
  return out;
}

Uint8List _box(String type, List<Uint8List> parts) {
  var size = 8;
  for (final part in parts) {
    size += part.length;
  }
  final out = Uint8List(size);
  ByteData.sublistView(out).setUint32(0, size, Endian.big);
  for (var i = 0; i < 4; i++) {
    out[4 + i] = type.codeUnitAt(i);
  }
  var offset = 8;
  for (final part in parts) {
    out.setAll(offset, part);
    offset += part.length;
  }
  return out;
}

Uint8List _fullBox(String type, List<Uint8List> parts) =>
    _box(type, [Uint8List(4), ...parts]);

Uint8List _patchDuration(Uint8List source, _Mp4Box box, int duration) {
  final copy = Uint8List.fromList(source.sublist(box.start, box.end));
  final view = ByteData.sublistView(copy);
  final version = source[box.body];
  int rel(int abs) => abs - box.start;
  if (box.type == 'mdhd' || box.type == 'mvhd') {
    if (version == 1) {
      view.setUint64(rel(box.body + 24), duration, Endian.big);
    } else {
      view.setUint32(rel(box.body + 16), duration & 0xffffffff, Endian.big);
    }
  } else if (box.type == 'tkhd') {
    if (version == 1) {
      view.setUint64(rel(box.body + 28), duration, Endian.big);
    } else {
      view.setUint32(rel(box.body + 20), duration & 0xffffffff, Endian.big);
    }
  }
  return copy;
}

List<_Sample>? _parseSegmentSamples(
  Uint8List bytes,
  _TrackDefaults defaults,
  _HlsSegment segment,
) {
  _Mp4Box? moof;
  var cursor = 0;
  while (cursor < bytes.length) {
    final box = _readBoxHeader(bytes, cursor);
    if (box == null) return null;
    if (box.type == 'mdat' && moof != null) {
      return _extractMoofSamples(bytes, moof, box, defaults, segment);
    }
    if (box.end > bytes.length) return null;
    if (box.type == 'moof') moof = box;
    cursor = box.end;
  }
  return null;
}

List<_Sample> _extractMoofSamples(
  Uint8List bytes,
  _Mp4Box moof,
  _Mp4Box mdat,
  _TrackDefaults defaults,
  _HlsSegment segment,
) {
  final traf = _findChild(bytes, moof, 'traf');
  if (traf == null) throw const FormatException('HLS 分片缺少 traf');
  final tfhd = _findChild(bytes, traf, 'tfhd');
  if (tfhd == null || tfhd.end - tfhd.body < 8) {
    throw const FormatException('HLS 分片缺少 tfhd');
  }
  final flags = _readU32(bytes, tfhd.body) & 0xffffff;
  final view = ByteData.sublistView(bytes);
  var cursor = tfhd.body + 8;
  var baseOffset = segment.start + moof.start;
  if ((flags & 1) != 0) {
    if (cursor + 8 > tfhd.end) throw const FormatException('tfhd 偏移不完整');
    baseOffset = view.getUint64(cursor, Endian.big);
    cursor += 8;
  }
  if ((flags & 2) != 0) cursor += 4;
  var defaultDuration = defaults.duration;
  var defaultSize = defaults.size;
  if ((flags & 8) != 0) {
    if (cursor + 4 > tfhd.end) throw const FormatException('tfhd 时长不完整');
    defaultDuration = _readU32(bytes, cursor);
    cursor += 4;
  }
  if ((flags & 16) != 0) {
    if (cursor + 4 > tfhd.end) throw const FormatException('tfhd 大小不完整');
    defaultSize = _readU32(bytes, cursor);
  }

  var sampleOffset = segment.start + mdat.body;
  final mdatStart = sampleOffset;
  final mdatEnd = min(segment.end + 1, segment.start + mdat.end);
  final samples = <_Sample>[];

  for (final trun in _children(bytes, traf).where((b) => b.type == 'trun')) {
    if (trun.end - trun.body < 8) throw const FormatException('trun 不完整');
    final trunFlags = _readU32(bytes, trun.body) & 0xffffff;
    final count = _readU32(bytes, trun.body + 4);
    var p = trun.body + 8;
    if ((trunFlags & 1) != 0) {
      if (p + 4 > trun.end) throw const FormatException('trun 偏移不完整');
      sampleOffset = baseOffset + view.getInt32(p, Endian.big);
      p += 4;
    }
    if ((trunFlags & 4) != 0) p += 4;
    var entryBytes = 0;
    for (final bit in const [0x100, 0x200, 0x400, 0x800]) {
      if ((trunFlags & bit) != 0) entryBytes += 4;
    }
    if (count > 65536 || p + count * entryBytes > trun.end) {
      throw const FormatException('trun 样本表无效');
    }
    for (var i = 0; i < count; i++, p += entryBytes) {
      final duration =
          (trunFlags & 0x100) != 0 ? _readU32(bytes, p) : defaultDuration;
      final size =
          (trunFlags & 0x200) != 0
              ? _readU32(bytes, p + ((trunFlags & 0x100) != 0 ? 4 : 0))
              : defaultSize;
      if (size <= 0 ||
          size > _maxInitBytes ||
          sampleOffset < mdatStart ||
          sampleOffset + size > mdatEnd) {
        throw const FormatException('HLS 样本超出分片范围');
      }
      samples.add(
        _Sample(
          offset: sampleOffset,
          size: size,
          duration: duration,
          keyUri: segment.keyUri,
        ),
      );
      sampleOffset += size;
    }
  }

  if (samples.isEmpty) throw const FormatException('HLS 分片没有样本');
  final senc = _findChild(bytes, traf, 'senc');
  if (senc != null && (_readU32(bytes, senc.body) & 2) != 0) {
    final parsed = _parseSencSubsamples(view, senc.body + 8, senc.end, samples);
    for (var i = 0; i < parsed.length; i++) {
      samples[i].subsamples = parsed[i];
    }
  }
  return samples;
}

List<List<_Subsample>> _parseSencSubsamples(
  ByteData view,
  int start,
  int end,
  List<_Sample> samples,
) {
  if (start > end || view.getUint32(start - 4, Endian.big) != samples.length) {
    throw const FormatException('senc 与 trun 样本数不一致');
  }
  for (final ivSize in const [0, 8, 16]) {
    var cursor = start;
    final parsed = <List<_Subsample>>[];
    for (final sample in samples) {
      cursor += ivSize;
      if (cursor + 2 > end) break;
      final subCount = view.getUint16(cursor, Endian.big);
      cursor += 2;
      if (cursor + subCount * 6 > end) break;
      var total = 0;
      final list = <_Subsample>[];
      for (var i = 0; i < subCount; i++, cursor += 6) {
        final clear = view.getUint16(cursor, Endian.big);
        final protected = view.getUint32(cursor + 2, Endian.big);
        total += clear + protected;
        list.add(_Subsample(clear: clear, protected: protected));
      }
      if (total > sample.size) break;
      parsed.add(list);
    }
    if (cursor == end && parsed.length == samples.length) return parsed;
  }
  throw const FormatException('senc 子样本信息解析失败');
}

Uint8List _buildWavHeader(_AlacTrack track) {
  final frameBytes = track.config.channels * _floatBytes;
  final dataBytes = track.pcmStarts.last * frameBytes;
  if (dataBytes <= 0 || dataBytes + 36 > 0xffffffff) {
    throw const FormatException('ALAC 音轨长度超出 WAV 容器限制');
  }
  final out = Uint8List(_wavHeaderBytes);
  final view = ByteData.sublistView(out);
  out.setAll(0, ascii.encode('RIFF'));
  view.setUint32(4, dataBytes + 36, Endian.little);
  out.setAll(8, ascii.encode('WAVEfmt '));
  view.setUint32(16, 16, Endian.little);
  view.setUint16(20, 3, Endian.little); // IEEE float
  view.setUint16(22, track.config.channels, Endian.little);
  view.setUint32(24, track.config.sampleRate, Endian.little);
  view.setUint32(28, track.config.sampleRate * frameBytes, Endian.little);
  view.setUint16(32, frameBytes, Endian.little);
  view.setUint16(34, 32, Endian.little);
  out.setAll(36, ascii.encode('data'));
  view.setUint32(40, dataBytes, Endian.little);
  return out;
}

int _upperBound(List<int> sorted, int target) {
  var low = 0;
  var high = sorted.length - 2;
  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (sorted[mid] <= target) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

Future<List<R>> _mapConcurrent<T, R>(
  List<T> items,
  int concurrency,
  Future<R> Function(T item) worker,
) async {
  final results = List<R?>.filled(items.length, null);
  var nextIndex = 0;
  final workerCount = min(concurrency, items.length);
  await Future.wait(
    List.generate(workerCount, (_) async {
      while (true) {
        final index = nextIndex++;
        if (index >= items.length) return;
        results[index] = await worker(items[index]);
      }
    }),
  );
  return [for (final item in results) item as R];
}
