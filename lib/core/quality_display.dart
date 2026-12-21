const Map<String, String> _fallbackDisplayNames = {
  'low': '标准',
  'standard': '高品质',
  'high': '超高品质',
  'lossless': '无损',
  '128k': '标准',
  '192k': '192k',
  '256k': '256k',
  '320k': '超高',
  'flac': '无损',
  'flac24bit': '24-bit无损',
  'hires': 'Hi-Res',
  'atmos': '全景声',
  'atmos_plus': '全景增强',
  'master': '母带',
};

String getQualityDisplayName(String? quality, {String? platformId}) {
  if (quality == null || quality.isEmpty) return '';
  return _fallbackDisplayNames[quality] ?? quality;
}
