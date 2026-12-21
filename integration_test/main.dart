import 'package:integration_test/integration_test.dart';

import 'audio_stream_playback_test.dart' as audio_stream_playback_test;
import 'ceru_runtime_test.dart' as ceru_runtime_test;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  ceru_runtime_test.main();
  audio_stream_playback_test.main();
}
