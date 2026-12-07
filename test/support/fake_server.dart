import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// An in-memory stand-in for the courier API, built from the same
/// deliveries.json the calm server serves. Tests can make it drop the network,
/// hang, or answer as the live platform does.
class FakeCourierServer {
  FakeCourierServer() {
    final json = jsonDecode(File('test/fixtures/deliveries.json').readAsStringSync()) as Map;
    for (final d in json['deliveries'] as List) {
      final m = Map<String, Object?>.from(d as Map);
      deliveries[m['id'] as int] = m;
    }
  }

  final deliveries = <int, Map<String, Object?>>{};

  /// Every POST /complete received, with its headers and body.
  final completeRequests = <({int id, Map<String, String> headers, Map<String, Object?> body})>[];

  /// Idempotency keys already processed, with the answer we gave.
  final _keys = <String, String>{};

  /// When true every request fails as if there were no signal.
  bool offline = false;

  /// When set, the next POST /complete is recorded by the server but the
  /// answer never arrives (the courier's connection drops mid-request).
  bool dropNextCompleteAnswer = false;

  /// Override the answer for the next POST /complete.
  http.Response? nextCompleteResponse;

  late final http.Client client = MockClient(_handle);

  Future<http.Response> _handle(http.Request req) async {
    if (offline) throw http.ClientException('Failed host lookup');
    if (req.headers['Authorization'] != 'Bearer courier-demo-token') {
      return http.Response('{"code":"unauthorized"}', 401);
    }
    final path = req.url.path;
    if (req.method == 'GET' && path == '/deliveries') {
      final limit = int.parse(req.url.queryParameters['limit'] ?? '20').clamp(1, 25);
      final after = int.tryParse(req.url.queryParameters['after'] ?? '') ?? 0;
      final all = deliveries.values.toList();
      final page = all.skip(after).take(limit).toList();
      final next = after + limit < all.length ? after + limit : null;
      return _json({'items': page, 'next': next});
    }
    final detail = RegExp(r'^/deliveries/(\d+)$').firstMatch(path);
    if (req.method == 'GET' && detail != null) {
      final d = deliveries[int.parse(detail.group(1)!)];
      if (d == null) return http.Response('{"code":"not_found"}', 404);
      final amount = d['amount'] is String ? double.parse(d['amount'] as String) : d['amount'] as num;
      return _json({...d, 'cashDue': d['paymentMode'] == 'cash' ? amount : 0, 'notes': ''});
    }
    final complete = RegExp(r'^/deliveries/(\d+)/complete$').firstMatch(path);
    if (req.method == 'POST' && complete != null) {
      final id = int.parse(complete.group(1)!);
      final body = jsonDecode(req.body) as Map<String, Object?>;
      completeRequests.add((id: id, headers: req.headers, body: body));
      final override = nextCompleteResponse;
      if (override != null) {
        nextCompleteResponse = null;
        return override;
      }
      final response = _complete(id, body, req.headers['Idempotency-Key']);
      if (dropNextCompleteAnswer) {
        dropNextCompleteAnswer = false;
        throw TimeoutException('no answer');
      }
      return response;
    }
    return http.Response('{"code":"not_found"}', 404);
  }

  http.Response _complete(int id, Map<String, Object?> body, String? key) {
    if (key != null && _keys.containsKey(key)) return _json(jsonDecode(_keys[key]!));
    final d = deliveries[id];
    if (d == null) return http.Response('{"code":"not_found"}', 404);
    if (d['status'] == 'delivered') {
      return http.Response(jsonEncode({'code': 'already_delivered'}), 409);
    }
    final amount = d['amount'] is String ? double.parse(d['amount'] as String) : (d['amount'] as num).toDouble();
    final expected = d['paymentMode'] == 'cash' ? amount : 0.0;
    final cash = body['cashCollected'];
    if (cash is! num) return http.Response('{"code":"invalid","field":"cashCollected"}', 422);
    if ((cash * 100).round() != (expected * 100).round()) {
      return http.Response(jsonEncode({'code': 'cash_mismatch', 'expected': expected}), 422);
    }
    d['status'] = 'delivered';
    final answer = {
      'id': id,
      'status': 'delivered',
      'deliveredAt': body['deliveredAt'] ?? DateTime.now().toUtc().toIso8601String(),
      'receivedAt': DateTime.now().toUtc().toIso8601String(),
    };
    if (key != null) _keys[key] = jsonEncode(answer);
    return _json(answer);
  }

  http.Response _json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json', 'date': HttpDate.format(DateTime.now().toUtc())},
      );
}
