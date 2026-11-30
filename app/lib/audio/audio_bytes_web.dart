import 'dart:typed_data';

import 'package:http/http.dart' as http;

// The web recorder ignores the path and returns a blob: URL on stop.
Future<String> newRecordingPath(String ext) async => '';

Future<Uint8List> readRecording(String blobUrl) async =>
    (await http.get(Uri.parse(blobUrl))).bodyBytes;
