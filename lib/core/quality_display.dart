/// 音质标识的显示名。
///
/// 插件清单里使用 `128k` / `flac` 等内部标识，各音乐平台对同一档位的叫法不同，
/// 常见档位优先按平台 ID 显示；插件对高音质标识的映射可能不同，
/// 因此不推断具体的品牌音质。未知标识原样显示。
const Map<String, Map<String, String>> _platformDisplayNames = {
  // QQ 音乐
  'tx': {'128k': '标准品质', '320k': 'HQ高品质', 'flac': 'SQ无损品质'},
  // 网易云音乐
  'wy': {'128k': '标准', '320k': '极高', 'flac': '无损'},
  // 酷狗音乐
  'kg': {'128k': '标准', '320k': '高品', 'flac': '无损'},
  // 酷我音乐
  'kw': {'128k': '高品', '320k': '超品', 'flac': '无损'},
  // 咪咕音乐
  'mg': {'128k': '标准', '320k': '高品质', 'flac': '无损'},
  // 汽水音乐
  'qs': {'128k': '标准', '320k': '极高', 'flac': '无损'},
};

/// 没有可靠平台专属名称时，使用能区分标识的通用文案。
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
