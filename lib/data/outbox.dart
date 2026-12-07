import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

enum PendingState {
  /// Saved on the phone, not yet accepted by the server.
  sending,

  /// The server gave a definite answer that the courier or the office must act on.
  needsAttention,
}

/// A "Delivered" tap that has to reach the server. It holds no personal data:
/// only the delivery id, the cash and the time.
class PendingCompletion {
  PendingCompletion({
    required this.deliveryId,
    required this.cashPence,
    required this.deliveredAt,
    required this.idempotencyKey,
    required this.createdAt,
    this.state = PendingState.sending,
    this.problem,
    this.expectedPence,
    this.attempts = 0,
  });

  final int deliveryId;
  final int cashPence;
  final DateTime deliveredAt;

  /// Generated once when the courier taps, reused for every retry, so the server
  /// records the delivery once however many times we have to send it.
  final String idempotencyKey;
  final DateTime createdAt;
  PendingState state;

  /// cash_mismatch, already_delivered, reassigned, conflict, not_found, rejected
  String? problem;
  int? expectedPence;
  int attempts;

  Map<String, Object?> toJson() => {
        'deliveryId': deliveryId,
        'cashPence': cashPence,
        'deliveredAt': deliveredAt.toUtc().toIso8601String(),
        'idempotencyKey': idempotencyKey,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'state': state.name,
        'problem': problem,
        'expectedPence': expectedPence,
        'attempts': attempts,
      };

  factory PendingCompletion.fromJson(Map<String, Object?> j) => PendingCompletion(
        deliveryId: j['deliveryId'] as int,
        cashPence: j['cashPence'] as int,
        deliveredAt: DateTime.parse(j['deliveredAt'] as String),
        idempotencyKey: j['idempotencyKey'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        state: PendingState.values.byName(j['state'] as String),
        problem: j['problem'] as String?,
        expectedPence: j['expectedPence'] as int?,
        attempts: (j['attempts'] as int?) ?? 0,
      );
}

/// Pending completions, written to the phone's storage before we try to send
/// them, so closing the app or losing signal in a lift cannot lose a delivery.
class Outbox {
  Outbox(this._prefs);

  static const _key = 'outbox.v1';
  final SharedPreferences _prefs;

  List<PendingCompletion> load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          PendingCompletion.fromJson((j as Map).cast<String, Object?>())
      ];
    } on Object {
      // Never silently drop a stored delivery: keep the raw text for support.
      _prefs.setString('$_key.unreadable.${DateTime.now().millisecondsSinceEpoch}', raw);
      return [];
    }
  }

  Future<void> save(List<PendingCompletion> items) =>
      _prefs.setString(_key, jsonEncode([for (final i in items) i.toJson()]));
}

final _random = Random.secure();

String newIdempotencyKey() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
