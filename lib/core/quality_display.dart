/// 音质标识的显示名。
///
/// 插件清单里使用 `128k` / `flac` 等内部标识，各音乐平台对同一档位的叫法不同，
/// 因此优先按平台 ID 取官方文案；未知平台回退到通用文案，未知标识原样显示。
const Map<String, Map<String, String>> _platformDisplayNames = {
  // QQ 音乐：标准品质 / HQ高品质 / SQ无损品质 / Hi-Res无损品质 / 臻品全景声 / 臻品母带
  'tx': {
    '128k': '标准品质',
    '320k': 'HQ高品质',
    'flac': 'SQ无损品质',
    'flac24bit': '臻品音质2.0',
    'hires': 'Hi-Res无损品质',
    'atmos': '杜比全景声',
    'atmos_plus': '臻品全景声',
    'master': '臻品母带',
  },
  // 网易云音乐：标准 / 极高 / 无损 / Hi-Res / 高清环绕声 / 超清母带
  'wy': {
    '128k': '标准',
    '320k': '极高',
    'flac': '无损',
    'flac24bit': 'Hi-Res',
    'hires': 'Hi-Res',
    'atmos': '高清环绕声',
    'master': '超清母带',
  },
  // 酷狗音乐：标准 / 高品 / 无损 / Hi-Res / 蝰蛇全景声2.0 / 蝰蛇超清2.0
  'kg': {
    '128k': '标准',
    '320k': '高品',
    'flac': '无损',
    'flac24bit': 'Hi-Res',
    'hires': 'Hi-Res',
    'atmos': '蝰蛇全景声2.0',
    'master': '蝰蛇超清2.0',
  },
  // 酷我音乐：高品 / 超品 / 无损 / Hi-Res无损
  'kw': {
    '128k': '高品',
    '320k': '超品',
    'flac': '无损',
    'flac24bit': 'Hi-Res无损',
    'hires': 'Hi-Res无损',
  },
  // 咪咕音乐：标准 / 高品质 / 无损 / 至臻
  'mg': {
    '128k': '标准',
    '320k': '高品质',
    'flac': '无损',
    'flac24bit': '至臻',
    'hires': 'Hi-Res',
  },
  // 汽水音乐：标准 / 较高 / 极高 / 无损 / Hi-Res
  'qs': {
    '128k': '标准',
    '192k': '较高',
    '256k': '较高',
    '320k': '极高',
    'flac': '无损',
    'hires': 'Hi-Res',
  },
};

/// 未知平台使用的通用文案，与桌面端 CeruMusic 的显示名保持一致。
const Map<String, String> _fallbackDisplayNames = {
  'low': '标准',
  'standard': '高品质',
  'high': '超高品质',
  'lossless': '无损',
  '128k': '标准',
  '192k': '高品',
  '320k': '超高',
  'flac': '无损',
  'flac24bit': '超高解析',
  'hires': '高清臻音',
  'atmos': '全景环绕',
  'atmos_plus': '全景增强',
  'master': '超清母带',
};

/// 返回音质标识在指定平台的显示名。
///
/// [platformId] 为插件清单中的平台 ID（如 `tx`、`wy`）；未提供或平台未收录
/// 该音质时使用通用文案，仍未收录则原样显示。
String getQualityDisplayName(String? quality, {String? platformId}) {
  if (quality == null || quality.isEmpty) return '';
  if (platformId != null) {
    final name = _platformDisplayNames[platformId]?[quality];
    if (name != null) return name;
  }
  return _fallbackDisplayNames[quality] ?? quality;
}
