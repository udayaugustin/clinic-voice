import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

/// True while the server is still verifying a freshly filled form.
bool isFilling(Json enc) =>
    enc['status'] == 'intake_extracting' || enc['status'] == 'extracting';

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

  Future<List<Json>> uploadChunk(
    String encounterId,
    Uint8List bytes,
    String filename,
    int chunk,
    String language,
  ) async {
    final req =
        http.MultipartRequest('POST', _u('/encounters/$encounterId/chunks'))
          ..headers['x-user-id'] = userId ?? ''
          ..fields['chunk'] = '$chunk'
          ..fields['language'] = language
          ..files.add(
            http.MultipartFile.fromBytes('audio', bytes, filename: filename),
          );
    final streamed = await req.send();
    final body = _decode(await http.Response.fromStream(streamed)) as Json;
    return List<Json>.from(body['turns'] ?? const []);
  }

  Future<Json> textTurn(String encounterId, Json body) async =>
      (await post('/encounters/$encounterId/turns/text', body)) as Json;

  Future<Json> demoScript(String encounterId) async =>
      (await post('/encounters/$encounterId/demo-script')) as Json;

  // Form filling calls a language model; give it time but never hang forever.
  static const _fillTimeout = Duration(seconds: 150);

  Future<Json> _fill(String id, String step, String readyStatus) async {
    try {
      return (await post('/encounters/$id/$step/finish').timeout(_fillTimeout))
          as Json;
    } on TimeoutException {
      throw ApiException(
        504,
        'Filling the form is taking too long. Tap Finish to try again.',
        {},
      );
    } on ApiException catch (e) {
      // Already finishing or finished: open the form; it polls until verified.
      if (e.status != 409) rethrow;
      final enc = await encounter(id);
      if (enc['status'] == readyStatus || isFilling(enc)) return enc;
      throw ApiException(
        409,
        'Still filling the form — try again shortly.',
        {},
      );
    }
  }

  Future<Json> intakeFinish(String encounterId) =>
      _fill(encounterId, 'intake', 'intake_review');

  Future<Json> intakeSave(String encounterId, [Json? overrides]) async =>
      (await post('/encounters/$encounterId/intake/save', overrides ?? {}))
          as Json;

  Future<Json> consultStart(String encounterId) async =>
      (await post('/encounters/$encounterId/consult/start')) as Json;

  Future<Json> consultFinish(String encounterId) =>
      _fill(encounterId, 'consult', 'review');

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
