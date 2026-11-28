/// NetEase's image CDN rejects the default Dart HTTP user agent.
Map<String, String>? artworkRequestHeaders(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (host == 'music.126.net' || host.endsWith('.music.126.net')) {
    return const {'User-Agent': 'Mozilla/5.0'};
  }
  return null;
}
