/// A per-playback transform. Implementations may retain state between chunks.
abstract interface class PluginAudioTransform {
  Future<List<int>> transform(List<int> bytes);

  /// Returns any final bytes after the input stream ends.
  Future<List<int>> finish();

  Future<void> close();
}
