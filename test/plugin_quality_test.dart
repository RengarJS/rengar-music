import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/music_models.dart';

void main() {
  Map<String, Object> manifest(Object qualities) => {
    'apiVersion': 1,
    'id': 'test',
    'name': 'test',
    'version': '1',
    'providers': [
      {
        'id': 'p',
        'name': 'P',
        'capabilities': ['music.resolve'],
        'qualities': qualities,
      },
    ],
  };

  test('插件音质名称随音源保存，不能缺失或重复', () {
    final provider = PluginManifest.fromJson(
      manifest([
        {'id': 'flac', 'name': '平台无损', 'sourceId': 'lossless'},
        {'id': '320k', 'name': '平台高品'},
      ]),
    ).providers.single;
    expect(provider.qualities, ['flac', '320k']);
    final source = MusicSource(
      id: '1',
      name: 'test',
      version: '1',
      author: '',
      pluginId: 'test',
      platforms: [provider],
    );
    expect(
      MusicSource.fromJson(source.toJson()).platforms.single.qualityNames,
      {'flac': '平台无损', '320k': '平台高品'},
    );
    expect(
      MusicSource.fromJson(source.toJson()).platforms.single.qualitySourceIds,
      {'flac': 'lossless'},
    );
    for (final invalid in [null, ' ', 12]) {
      expect(
        () => PluginManifest.fromJson(
          manifest([
            {'id': 'sq', 'name': '无损', 'sourceId': invalid},
          ]),
        ),
        throwsFormatException,
      );
    }
    expect(
      () => PluginManifest.fromJson(manifest(['flac'])),
      throwsFormatException,
    );
    expect(
      () => PluginManifest.fromJson(
        manifest([
          {'id': 'flac'},
        ]),
      ),
      throwsFormatException,
    );
    expect(
      () => PluginManifest.fromJson(
        manifest([
          {'id': 'flac', 'name': 'A'},
          {'id': 'flac', 'name': 'B'},
        ]),
      ),
      throwsFormatException,
    );
  });
}
