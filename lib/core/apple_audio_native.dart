import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

@Native<Pointer<Void> Function(Pointer<Uint8>, Uint32)>(
  symbol: 'rengar_temari_create',
)
external Pointer<Void> _temariCreate(Pointer<Uint8> json, int length);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32)>(
  symbol: 'rengar_temari_decrypt',
)
external int _temariDecrypt(
  Pointer<Void> handle,
  Pointer<Uint8> data,
  int length,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'rengar_temari_destroy')
external void _temariDestroy(Pointer<Void> handle);

@Native<Pointer<Void> Function(Uint32, Uint32, Uint32, Uint32)>(
  symbol: 'rengar_alac_create',
)
external Pointer<Void> _alacCreate(
  int frameLength,
  int bitDepth,
  int channels,
  int sampleRate,
);

@Native<
  Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Float>, Uint32)
>(symbol: 'rengar_alac_decode')
external int _alacDecode(
  Pointer<Void> handle,
  Pointer<Uint8> packet,
  int packetLength,
  Pointer<Float> outPcm,
  int maxFloats,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'rengar_alac_destroy')
external void _alacDestroy(Pointer<Void> handle);

abstract interface class TemariDecryptor {
  Uint8List decrypt(Uint8List data);
  void close();
}

abstract interface class AlacPacketDecoder {
  Float32List decodePacket(Uint8List packet);
  void close();
}

class NativeTemariDecryptor implements TemariDecryptor {
  NativeTemariDecryptor._(this._handle);

  factory NativeTemariDecryptor.fromTemplate(Object template) {
    final encoded = utf8.encode(jsonEncode(template));
    final ptr = malloc<Uint8>(encoded.length);
    try {
      ptr.asTypedList(encoded.length).setAll(0, encoded);
      final handle = _temariCreate(ptr, encoded.length);
      if (handle == nullptr) {
        throw const FormatException('Temari 解密模板无效');
      }
      return NativeTemariDecryptor._(handle);
    } finally {
      malloc.free(ptr);
    }
  }

  Pointer<Void> _handle;
  Pointer<Uint8> _scratch = nullptr;
  int _scratchCapacity = 0;

  @override
  Uint8List decrypt(Uint8List data) {
    if (_handle == nullptr) {
      throw const FormatException('Temari 模板已关闭');
    }
    final result = Uint8List.fromList(data);
    final aligned = data.length & ~15;
    if (aligned == 0) return result;
    if (_scratchCapacity < aligned) {
      if (_scratch != nullptr) malloc.free(_scratch);
      _scratch = malloc<Uint8>(aligned);
      _scratchCapacity = aligned;
    }
    final native = _scratch.asTypedList(aligned);
    native.setRange(0, aligned, data);
    final rc = _temariDecrypt(_handle, _scratch, aligned);
    if (rc != 0) {
      throw FormatException('Temari 样本解密失败 ($rc)');
    }
    result.setRange(0, aligned, native);
    return result;
  }

  @override
  void close() {
    if (_scratch != nullptr) {
      malloc.free(_scratch);
      _scratch = nullptr;
      _scratchCapacity = 0;
    }
    if (_handle != nullptr) {
      _temariDestroy(_handle);
      _handle = nullptr;
    }
  }
}

class NativeAlacDecoder implements AlacPacketDecoder {
  NativeAlacDecoder({
    required this.frameLength,
    required this.bitDepth,
    required this.channels,
    required this.sampleRate,
  }) : _maxFloats = frameLength * channels {
    final handle = _alacCreate(frameLength, bitDepth, channels, sampleRate);
    if (handle == nullptr) {
      throw const FormatException('ALAC 解码器初始化失败');
    }
    _handle = handle;
    _outBuf = malloc<Float>(_maxFloats);
  }

  final int frameLength;
  final int bitDepth;
  final int channels;
  final int sampleRate;
  final int _maxFloats;

  Pointer<Void> _handle = nullptr;
  Pointer<Uint8> _inBuf = nullptr;
  int _inCapacity = 0;
  Pointer<Float> _outBuf = nullptr;

  @override
  Float32List decodePacket(Uint8List packet) {
    if (_handle == nullptr) {
      throw const FormatException('ALAC 解码器已关闭');
    }
    if (packet.isEmpty) {
      throw const FormatException('ALAC 样本为空');
    }
    if (_inCapacity < packet.length) {
      if (_inBuf != nullptr) malloc.free(_inBuf);
      _inBuf = malloc<Uint8>(packet.length);
      _inCapacity = packet.length;
    }
    _inBuf.asTypedList(packet.length).setAll(0, packet);
    final frames = _alacDecode(
      _handle,
      _inBuf,
      packet.length,
      _outBuf,
      _maxFloats,
    );
    if (frames <= 0 || frames > frameLength) {
      throw FormatException('ALAC 样本解码失败 ($frames)');
    }
    final count = frames * channels;
    return Float32List.fromList(_outBuf.asTypedList(count));
  }

  @override
  void close() {
    if (_inBuf != nullptr) {
      malloc.free(_inBuf);
      _inBuf = nullptr;
      _inCapacity = 0;
    }
    if (_outBuf != nullptr) {
      malloc.free(_outBuf);
      _outBuf = nullptr;
    }
    if (_handle != nullptr) {
      _alacDestroy(_handle);
      _handle = nullptr;
    }
  }
}
