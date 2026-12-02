import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/quality_display.dart';

void main() {
  test('QQ音乐使用官方音质文案', () {
    expect(getQualityDisplayName('128k', platformId: 'tx'), '标准品质');
    expect(getQualityDisplayName('320k', platformId: 'tx'), 'HQ高品质');
    expect(getQualityDisplayName('flac', platformId: 'tx'), 'SQ无损品质');
    expect(
      getQualityDisplayName('hires', platformId: 'tx'),
      'Hi-Res无损品质',
    );
    expect(getQualityDisplayName('atmos', platformId: 'tx'), '杜比全景声');
    expect(
      getQualityDisplayName('atmos_plus', platformId: 'tx'),
      '臻品全景声',
    );
    expect(getQualityDisplayName('master', platformId: 'tx'), '臻品母带');
  });

  test('网易云、酷狗、酷我使用各自的官方文案', () {
    expect(getQualityDisplayName('320k', platformId: 'wy'), '极高');
    expect(getQualityDisplayName('flac', platformId: 'wy'), '无损');
    expect(getQualityDisplayName('atmos', platformId: 'wy'), '高清环绕声');
    expect(getQualityDisplayName('master', platformId: 'wy'), '超清母带');

    expect(getQualityDisplayName('320k', platformId: 'kg'), '高品');
    expect(getQualityDisplayName('hires', platformId: 'kg'), 'Hi-Res');
    expect(getQualityDisplayName('atmos', platformId: 'kg'), '蝰蛇全景声2.0');
    expect(getQualityDisplayName('master', platformId: 'kg'), '蝰蛇超清2.0');

    expect(getQualityDisplayName('128k', platformId: 'kw'), '高品');
    expect(getQualityDisplayName('320k', platformId: 'kw'), '超品');
    expect(
      getQualityDisplayName('flac24bit', platformId: 'kw'),
      'Hi-Res无损',
    );
  });

  test('咪咕、汽水使用各自的官方文案', () {
    expect(getQualityDisplayName('320k', platformId: 'mg'), '高品质');
    expect(getQualityDisplayName('flac24bit', platformId: 'mg'), '至臻');

    expect(getQualityDisplayName('128k', platformId: 'qs'), '标准');
    expect(getQualityDisplayName('320k', platformId: 'qs'), '极高');
    expect(getQualityDisplayName('flac', platformId: 'qs'), '无损');
  });

  test('未知平台回退通用文案，未知音质原样展示', () {
    expect(getQualityDisplayName('128k', platformId: 'test'), '标准');
    expect(getQualityDisplayName('flac', platformId: 'test'), '无损');
    expect(getQualityDisplayName('320k'), '超高');
    expect(getQualityDisplayName('32k', platformId: 'qs'), '32k');
    expect(getQualityDisplayName('自定义音质', platformId: 'tx'), '自定义音质');
    expect(getQualityDisplayName(''), '');
    expect(getQualityDisplayName(null), '');
  });
}
