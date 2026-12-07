import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate, HttpException, SocketException;

import 'package:http/http.dart' as http;

import '../models/delivery.dart';
import '../models/money.dart';

enum ApiFailure {
  /// No signal, DNS failure, connection refused.
  offline,

  /// We sent the request but got no answer in time. For a POST the server may
  /// still have recorded it.
  timeout,

  /// 429 or 503: the server asked us to come back later.
  busy,
  unauthorized,

  /// Anything we did not expect (5xx, malformed JSON...).
  server,
}

class ApiException implements Exception {
  ApiException(this.failure, [this.detail, this.retryAfter]);

  final ApiFailure failure;
  final String? detail;
  final Duration? retryAfter;

  @override
  String toString() => 'ApiException($failure${detail == null ? '' : ': $detail'})';
}

/// The answer to POST /deliveries/:id/complete, reduced to what the app must do.
sealed class CompleteOutcome {
  const CompleteOutcome();
}

class Completed extends CompleteOutcome {
  const Completed(this.deliveredAt);
  final DateTime? deliveredAt;
}

/// 422 cash_mismatch: the server expects a different amount.
class CashMismatch extends CompleteOutcome {
  const CashMismatch(this.expectedPence);
  final int? expectedPence;
}

/// 409 already_delivered with a key we have not used before: someone else
/// (or an earlier install) marked it delivered, so our cash was not recorded.
class AlreadyDelivered extends CompleteOutcome {
  const AlreadyDelivered();
}

/// 409 reassigned, or any other 409.
class Conflict extends CompleteOutcome {
  const Conflict(this.code, this.message);
  final String? code;
  final String? message;
}

/// 404, or 422 that is not about cash.
class Rejected extends CompleteOutcome {
  const Rejected(this.statusCode, this.code);
  final int statusCode;
  final String? code;
}

/// Not delivered to the server yet; try again later with the same key.
class TryLater extends CompleteOutcome {
  const TryLater(this.failure, [this.retryAfter]);
  final ApiFailure failure;
  final Duration? retryAfter;
}

class CourierApi {
  CourierApi({
    required this.client,
    required this.baseUrl,
    required this.token,
    // The live platform sometimes takes 20s to answer on a busy day.
    this.timeout = const Duration(seconds: 30),
    this.pageSize = 25,
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future<void>.delayed;

  final http.Client client;
  final Uri baseUrl;
  final String token;
  final Duration timeout;
  final int pageSize;
  final Future<void> Function(Duration) _sleep;

  /// Server time minus phone time, learned from the `Date` header. Some couriers'
  /// phones have the wrong date; we correct `deliveredAt` with this.
  Duration? clockOffset;

  DateTime correctedNow() => DateTime.now().toUtc().add(clockOffset ?? Duration.zero);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };

  /// All of today's deliveries: follows `next` until the last page.
  /// A busy answer on one page is retried a few times so the courier is not
  /// left with a partial list.
  Future<List<Delivery>> fetchAllDeliveries() async {
    final byId = <int, Delivery>{};
    final order = <int>[];
    Object? after;
    for (var page = 0; page < 40; page++) {
      final json = await _getWithRetry('/deliveries', {
        'limit': '$pageSize',
        if (after != null) 'after': '$after',
      });
      final items = json['items'];
      if (items is! List) throw ApiException(ApiFailure.server, 'no items');
      for (final raw in items) {
        if (raw is! Map || raw['id'] is! num) continue;
        final d = Delivery.fromJson(raw.cast<String, Object?>());
        if (!byId.containsKey(d.id)) order.add(d.id);
        byId[d.id] = d;
      }
      final next = json['next'];
      if (next == null || next == after || items.isEmpty) break;
      after = next;
    }
    return [for (final id in order) byId[id]!];
  }

  Future<Delivery?> fetchDelivery(int id) async {
    try {
      final json = await _getWithRetry('/deliveries/$id', const {});
      return Delivery.fromJson(json);
    } on _NotFound {
      return null;
    }
  }

  Future<Map<String, Object?>> _getWithRetry(String path, Map<String, String> query) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await _get(path, query);
      } on ApiException catch (e) {
        final canRetry = e.failure == ApiFailure.busy || e.failure == ApiFailure.timeout;
        if (!canRetry || attempt >= 2) rethrow;
        await _sleep(_cap(e.retryAfter ?? Duration(seconds: 2 << attempt)));
      }
    }
  }

  Future<Map<String, Object?>> _get(String path, Map<String, String> query) async {
    final uri = baseUrl.replace(path: path, queryParameters: query.isEmpty ? null : query);
    final res = await _send(() => client.get(uri, headers: _headers));
    if (res.statusCode == 404) throw _NotFound();
    _throwForStatus(res);
    final body = _decode(res);
    if (body is! Map) throw ApiException(ApiFailure.server, 'unexpected body');
    return body.cast<String, Object?>();
  }

  /// Sends one completion. Never retries on its own: the outbox decides when to
  /// try again, always with the same idempotency key.
  Future<CompleteOutcome> complete({
    required int deliveryId,
    required int cashPence,
    required DateTime deliveredAt,
    required String idempotencyKey,
  }) async {
    final uri = baseUrl.replace(path: '/deliveries/$deliveryId/complete');
    final http.Response res;
    try {
      res = await _send(() => client.post(
            uri,
            headers: {
              ..._headers,
              'Content-Type': 'application/json',
              'Idempotency-Key': idempotencyKey,
            },
            body: jsonEncode({
              'cashCollected': poundsForApi(cashPence),
              'deliveredAt': deliveredAt.toUtc().toIso8601String(),
            }),
          ));
    } on ApiException catch (e) {
      return TryLater(e.failure, e.retryAfter);
    }

    final body = _tryDecode(res);
    final code = body is Map ? body['code'] as String? : null;
    switch (res.statusCode) {
      case 200:
      case 201:
        return Completed(body is Map ? parseApiTime(body['deliveredAt']) : null);
      case 401:
      case 403:
        return const TryLater(ApiFailure.unauthorized);
      case 404:
        return Rejected(404, code);
      case 409:
        if (code == 'already_delivered') return const AlreadyDelivered();
        return Conflict(code, body is Map ? body['message'] as String? : null);
      case 422:
        if (code == 'cash_mismatch') {
          return CashMismatch(body is Map ? penceFromApi(body['expected']) : null);
        }
        return Rejected(422, code);
      case 429:
      case 503:
        return TryLater(ApiFailure.busy, _retryAfter(res));
      default:
        return const TryLater(ApiFailure.server);
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response res;
    try {
      res = await request().timeout(timeout);
    } on TimeoutException {
      throw ApiException(ApiFailure.timeout);
    } on SocketException catch (e) {
      throw ApiException(ApiFailure.offline, e.message);
    } on http.ClientException catch (e) {
      throw ApiException(ApiFailure.offline, e.message);
    }
    _learnClock(res);
    return res;
  }

  void _throwForStatus(http.Response res) {
    final s = res.statusCode;
    if (s >= 200 && s < 300) return;
    if (s == 401 || s == 403) throw ApiException(ApiFailure.unauthorized);
    if (s == 429 || s == 503) throw ApiException(ApiFailure.busy, null, _retryAfter(res));
    throw ApiException(ApiFailure.server, 'HTTP $s');
  }

  void _learnClock(http.Response res) {
    final date = res.headers['date'];
    if (date == null) return;
    try {
      clockOffset = HttpDate.parse(date).difference(DateTime.now().toUtc());
    } on FormatException {
      // Ignore a header we cannot read.
    } on HttpException {
      // Same.
    }
  }

  Duration? _retryAfter(http.Response res) {
    final seconds = int.tryParse(res.headers['retry-after'] ?? '');
    return seconds == null ? null : Duration(seconds: seconds);
  }

  Object? _decode(http.Response res) {
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw ApiException(ApiFailure.server, 'not JSON');
    }
  }

  Object? _tryDecode(http.Response res) {
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  static Duration _cap(Duration d) => d > const Duration(seconds: 15) ? const Duration(seconds: 15) : d;
}

class _NotFound implements Exception {}
