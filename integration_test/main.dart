import 'package:integration_test/integration_test.dart';

import 'ceru_runtime_test.dart' as ceru_runtime_test;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  ceru_runtime_test.main();
}
