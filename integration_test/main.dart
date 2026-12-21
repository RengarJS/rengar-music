import 'package:integration_test/integration_test.dart';

import 'audio_stream_playback_test.dart' as audio_stream_playback_test;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  audio_stream_playback_test.main();
}
