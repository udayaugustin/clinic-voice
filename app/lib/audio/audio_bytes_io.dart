import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String> newRecordingPath(String ext) async {
  final dir = await getTemporaryDirectory();
  return '${dir.path}/turn_${DateTime.now().millisecondsSinceEpoch}.$ext';
}

Future<Uint8List> readRecording(String path) async {
  final f = File(path);
  final bytes = await f.readAsBytes();
  await f.delete().catchError((_) => f);
  return bytes;
}
