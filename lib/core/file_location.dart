import 'dart:io';

import 'package:flutter/services.dart';

Future<void> revealFileLocation(
  File file, {
  MethodChannel channel = const MethodChannel('rengar_music/app_update'),
}) => channel.invokeMethod<void>('revealFile', {'path': file.absolute.path});
