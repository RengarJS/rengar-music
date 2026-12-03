import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/quality_display.dart';

void main() {
  test('常见音质按平台显示', () {
    expect(getQualityDisplayName('128k', platformId: 'tx'), '标准品质');
    expect(getQualityDisplayName('320k', platformId: 'tx'), 'HQ高品质');
    expect(getQualityDisplayName('flac', platformId: 'tx'), 'SQ无损品质');
    expect(getQualityDisplayName('320k', platformId: 'wy'), '极高');
    expect(getQualityDisplayName('320k', platformId: 'kg'), '高品');
    expect(getQualityDisplayName('128k', platformId: 'kw'), '高品');
    expect(getQualityDisplayName('320k', platformId: 'kw'), '超品');
    expect(getQualityDisplayName('320k', platformId: 'mg'), '高品质');
    expect(getQualityDisplayName('128k', platformId: 'qs'), '标准');
    expect(getQualityDisplayName('320k', platformId: 'qs'), '极高');
    expect(getQualityDisplayName('flac', platformId: 'qs'), '无损');
  });

  test('插件定义的高音质档位不推断品牌名称且互相区分', () {
    for (final platform in ['tx', 'wy', 'kg', 'kw', 'mg', 'qs']) {
      expect(
        getQualityDisplayName('flac24bit', platformId: platform),
        '24-bit无损',
      );
      expect(getQualityDisplayName('hires', platformId: platform), 'Hi-Res');
      expect(getQualityDisplayName('atmos', platformId: platform), '全景声');
      expect(getQualityDisplayName('atmos_plus', platformId: platform), '全景增强');
      expect(getQualityDisplayName('master', platformId: platform), '母带');
    }
  });

  test('其他码率可区分，未知标识原样展示', () {
    expect(getQualityDisplayName('192k', platformId: 'qs'), '192k');
    expect(getQualityDisplayName('256k', platformId: 'qs'), '256k');
    expect(getQualityDisplayName('128k', platformId: 'test'), '标准');
    expect(getQualityDisplayName('flac', platformId: 'test'), '无损');
    expect(getQualityDisplayName('320k'), '超高');
    expect(getQualityDisplayName('32k', platformId: 'qs'), '32k');
    expect(getQualityDisplayName('自定义音质', platformId: 'tx'), '自定义音质');
    expect(getQualityDisplayName(''), '');
    expect(getQualityDisplayName(null), '');
  });
}
