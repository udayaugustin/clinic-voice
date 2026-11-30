import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  final int status;
  final String message;
  final Json body;
  ApiException(this.status, this.message, this.body);
  @override
  String toString() => message;
}

class Api extends ChangeNotifier {
  String baseUrl = 'http://localhost:4000';
  Json? user;
  Json? health;

  String? get userId => user?['id'] as String?;
  String get role => (user?['role'] ?? '') as String;
  bool get isDemo => health?['mode'] == 'demo';

  void setBaseUrl(String url) {
    baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    notifyListeners();
  }

  void login(Json u) {
    user = u;
    notifyListeners();
  }

  void logout() {
    user = null;
    notifyListeners();
  }

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: q);

  Map<String, String> get _headers => {
    'content-type': 'application/json',
    'x-user-id': ?userId,
  };

  dynamic _decode(http.Response r) {
    final body = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 400) {
      final b = body is Map<String, dynamic> ? body : <String, dynamic>{};
      throw ApiException(
        r.statusCode,
        (b['error'] ?? 'HTTP ${r.statusCode}').toString(),
        b,
      );
    }
    return body;
  }

  Future<dynamic> get(String path, [Map<String, String>? q]) async =>
      _decode(await http.get(_u(path, q), headers: _headers));

  Future<dynamic> post(String path, [Object? body]) async => _decode(
    await http.post(_u(path), headers: _headers, body: jsonEncode(body ?? {})),
  );

  Future<dynamic> patch(String path, Object body) async => _decode(
    await http.patch(_u(path), headers: _headers, body: jsonEncode(body)),
  );

  Future<Json> loadHealth() async {
    health = (await get('/health')) as Json;
    notifyListeners();
    return health!;
  }

  Future<List<Json>> users() async => List<Json>.from(await get('/users'));

  Future<List<Json>> patients(String q) async =>
      List<Json>.from(await get('/patients', {'q': q}));

  Future<Json> createEncounter(Json body) async =>
      (await post('/encounters', body)) as Json;

  Future<List<Json>> encounters([String? status]) async => List<Json>.from(
    await get('/encounters', status == null ? null : {'status': status}),
  );

  Future<Json> encounter(String id) async =>
      (await get('/encounters/$id')) as Json;

  Future<Json> uploadTurn(
    String encounterId,
    Uint8List bytes,
    String filename,
    String speakerRole,
    String language,
  ) async {
    final req =
        http.MultipartRequest('POST', _u('/encounters/$encounterId/turns'))
          ..headers['x-user-id'] = userId ?? ''
          ..fields['speaker_role'] = speakerRole
          ..fields['language'] = language
          ..files.add(
            http.MultipartFile.fromBytes('audio', bytes, filename: filename),
          );
    final streamed = await req.send();
    return _decode(await http.Response.fromStream(streamed)) as Json;
  }

  Future<Json> textTurn(String encounterId, Json body) async =>
      (await post('/encounters/$encounterId/turns/text', body)) as Json;

  Future<Json> demoScript(String encounterId) async =>
      (await post('/encounters/$encounterId/demo-script')) as Json;

  Future<Json> finish(String encounterId) async =>
      (await post('/encounters/$encounterId/finish')) as Json;

  Future<Uint8List> turnAudio(String turnId) async {
    final r = await http.get(
      _u('/turns/$turnId/audio'),
      headers: {'x-user-id': userId ?? ''},
    );
    if (r.statusCode >= 400) {
      throw ApiException(r.statusCode, 'Audio not available', {});
    }
    return r.bodyBytes;
  }

  Future<Json> patchTurn(String id, Json body) async =>
      (await patch('/turns/$id', body)) as Json;

  Future<Json> patchItem(String id, Json body) async =>
      (await patch('/items/$id', body)) as Json;

  Future<Json> addItem(String encounterId, Json body) async =>
      (await post('/encounters/$encounterId/items', body)) as Json;

  Future<Json> approve(String encounterId, bool simulateBillingFailure) async =>
      (await post('/encounters/$encounterId/approve', {
            'simulate_billing_failure': simulateBillingFailure,
          }))
          as Json;

  Future<Json> retryAction(String id) async =>
      (await post('/actions/${Uri.encodeComponent(id)}/retry')) as Json;

  Future<Json> queue() async => (await get('/queue')) as Json;

  Future<List<Json>> slots(String date) async =>
      List<Json>.from(await get('/slots', {'date': date}));

  Future<Json> book(String followupId, String slot) async =>
      (await post('/followups/$followupId/book', {'slot': slot})) as Json;

  Future<Json> patchLine(String id, Json body) async =>
      (await patch('/invoice-lines/$id', body)) as Json;

  Future<Json> issueInvoice(String id) async =>
      (await post('/invoices/$id/issue')) as Json;
}
