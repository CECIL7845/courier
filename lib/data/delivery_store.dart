import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/courier_api.dart';
import '../models/delivery.dart';
import 'outbox.dart';

enum LoadState { loading, ready, error }

/// What a courier sees for a delivery, combining the server's status with
/// anything still waiting on the phone.
enum ShownStatus { toDo, waitingToSend, needsAttention, delivered, failed, unknown }

sealed class MarkResult {
  const MarkResult();
}

class MarkSaved extends MarkResult {
  const MarkSaved();
}

class MarkWrongCash extends MarkResult {
  const MarkWrongCash(this.expectedPence);
  final int expectedPence;
}

/// Already saved (a second tap) or the delivery cannot be completed in the app.
class MarkIgnored extends MarkResult {
  const MarkIgnored();
}

class DeliveryStore extends ChangeNotifier {
  DeliveryStore({required this.api, required SharedPreferences prefs})
      : _prefs = prefs,
        _outbox = Outbox(prefs);

  final CourierApi api;
  final SharedPreferences _prefs;
  final Outbox _outbox;

  static const _cacheKey = 'deliveries.cache.v1';

  List<Delivery> deliveries = [];
  LoadState loadState = LoadState.loading;
  ApiFailure? loadFailure;
  DateTime? lastUpdated;
  bool showingSavedCopy = false;

  List<PendingCompletion> pending = [];
  bool syncing = false;
  ApiFailure? syncFailure;

  Timer? _retryTimer;
  Duration _backoff = const Duration(seconds: 5);
  bool _disposed = false;

  Future<void> start() async {
    pending = _outbox.load();
    _loadCache();
    notifyListeners();
    await refresh();
  }

  // ---------------------------------------------------------------- list

  Future<void> refresh() async {
    if (deliveries.isEmpty) loadState = LoadState.loading;
    loadFailure = null;
    notifyListeners();
    try {
      final fresh = await api.fetchAllDeliveries();
      deliveries = fresh;
      loadState = LoadState.ready;
      lastUpdated = DateTime.now();
      showingSavedCopy = false;
      _saveCache();
    } on ApiException catch (e) {
      loadFailure = e.failure;
      loadState = deliveries.isEmpty ? LoadState.error : LoadState.ready;
    }
    _notify();
    unawaited(sync());
  }

  /// Fetches the detail (cash due, notes) and merges it into the list.
  Future<Delivery?> loadDetail(int id) async {
    try {
      final d = await api.fetchDelivery(id);
      if (d == null) return null;
      final i = deliveries.indexWhere((x) => x.id == id);
      if (i >= 0) {
        deliveries = [...deliveries]..[i] = d;
        _notify();
      }
      return d;
    } on ApiException {
      return null;
    }
  }

  Delivery? byId(int id) {
    for (final d in deliveries) {
      if (d.id == id) return d;
    }
    return null;
  }

  PendingCompletion? pendingFor(int id) {
    for (final p in pending) {
      if (p.deliveryId == id) return p;
    }
    return null;
  }

  ShownStatus shownStatus(Delivery d) {
    final p = pendingFor(d.id);
    if (p != null) {
      return p.state == PendingState.sending ? ShownStatus.waitingToSend : ShownStatus.needsAttention;
    }
    return switch (d.status) {
      DeliveryStatus.assigned || DeliveryStatus.out => ShownStatus.toDo,
      DeliveryStatus.delivered => ShownStatus.delivered,
      DeliveryStatus.failed => ShownStatus.failed,
      DeliveryStatus.unknown => ShownStatus.unknown,
    };
  }

  int get waitingCount => pending.where((p) => p.state == PendingState.sending).length;

  // ------------------------------------------------------------ delivered

  /// Records that the courier handed over the parcel. Checks the cash, saves
  /// the completion on the phone, then sends it when there is signal.
  /// Safe against double taps: a second call for the same delivery does nothing.
  Future<MarkResult> markDelivered(Delivery d, int cashPence) async {
    if (pendingFor(d.id) != null || !d.canComplete) return const MarkIgnored();
    final expected = d.expectedCashPence!;
    if (cashPence != expected) return MarkWrongCash(expected);

    final entry = PendingCompletion(
      deliveryId: d.id,
      cashPence: cashPence,
      deliveredAt: api.correctedNow(),
      idempotencyKey: newIdempotencyKey(),
      createdAt: DateTime.now().toUtc(),
    );
    // Added in memory before the first await, so a second tap sees it.
    pending = [...pending, entry];
    notifyListeners();
    await _outbox.save(pending);
    unawaited(sync());
    return const MarkSaved();
  }

  Future<void>? _inFlight;

  /// Sends everything waiting, in the order the courier tapped. If a send is
  /// already running, this waits for it rather than starting a second one.
  Future<void> sync() {
    if (_disposed) return Future.value();
    return _inFlight ??= _sync().whenComplete(() => _inFlight = null);
  }

  Future<void> _sync() async {
    syncing = true;
    _retryTimer?.cancel();
    notifyListeners();
    try {
      for (final p in [...pending]) {
        if (p.state != PendingState.sending) continue;
        p.attempts++;
        final outcome = await api.complete(
          deliveryId: p.deliveryId,
          cashPence: p.cashPence,
          deliveredAt: p.deliveredAt,
          idempotencyKey: p.idempotencyKey,
        );
        if (outcome is TryLater) {
          syncFailure = outcome.failure;
          await _outbox.save(pending);
          _scheduleRetry(outcome.retryAfter);
          return;
        }
        _apply(p, outcome);
        await _outbox.save(pending);
        _notify();
      }
      syncFailure = null;
      _backoff = const Duration(seconds: 5);
    } finally {
      syncing = false;
      _notify();
    }
  }

  void _apply(PendingCompletion p, CompleteOutcome outcome) {
    switch (outcome) {
      case Completed():
        pending = pending.where((x) => x != p).toList();
        _setStatus(p.deliveryId, DeliveryStatus.delivered);
      case CashMismatch(:final expectedPence):
        p
          ..state = PendingState.needsAttention
          ..problem = 'cash_mismatch'
          ..expectedPence = expectedPence;
      case AlreadyDelivered():
        p
          ..state = PendingState.needsAttention
          ..problem = 'already_delivered';
        _setStatus(p.deliveryId, DeliveryStatus.delivered);
      case Conflict(:final code):
        p
          ..state = PendingState.needsAttention
          ..problem = code == 'reassigned' ? 'reassigned' : 'conflict';
      case Rejected(:final statusCode):
        p
          ..state = PendingState.needsAttention
          ..problem = statusCode == 404 ? 'not_found' : 'rejected';
      case TryLater():
        break;
    }
  }

  /// The courier has read a problem. For a cash mismatch this lets them enter
  /// the cash again; for the others it clears the message after they have told
  /// the office.
  Future<void> dismissProblem(int deliveryId) async {
    pending = pending.where((p) => p.deliveryId != deliveryId).toList();
    await _outbox.save(pending);
    _notify();
    unawaited(refresh());
  }

  void _setStatus(int id, DeliveryStatus status) {
    final i = deliveries.indexWhere((d) => d.id == id);
    if (i < 0) return;
    deliveries = [...deliveries]..[i] = deliveries[i].copyWith(status: status);
    _saveCache();
  }

  void _scheduleRetry(Duration? retryAfter) {
    if (_disposed) return;
    final wait = retryAfter ?? _backoff;
    _backoff = _backoff * 2 > const Duration(seconds: 60) ? const Duration(seconds: 60) : _backoff * 2;
    _retryTimer?.cancel();
    _retryTimer = Timer(wait, () => unawaited(sync()));
  }

  /// Called when the app comes back to the foreground.
  void onResume() {
    unawaited(sync());
    final last = lastUpdated;
    if (last == null || DateTime.now().difference(last) > const Duration(minutes: 5)) {
      unawaited(refresh());
    }
  }

  // ------------------------------------------------------------- caching

  void _saveCache() {
    _prefs.setString(
        _cacheKey,
        jsonEncode({
          'savedAt': DateTime.now().toIso8601String(),
          'items': [for (final d in deliveries) d.toCacheJson()],
        }));
  }

  /// Shows the last list while we fetch, but only if it was saved today, so a
  /// courier never works from yesterday's list.
  void _loadCache() {
    final raw = _prefs.getString(_cacheKey);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, Object?>;
      final savedAt = DateTime.parse(j['savedAt'] as String);
      final now = DateTime.now();
      if (savedAt.year != now.year || savedAt.month != now.month || savedAt.day != now.day) {
        _prefs.remove(_cacheKey);
        return;
      }
      deliveries = [
        for (final i in j['items'] as List) Delivery.fromJson((i as Map).cast<String, Object?>())
      ];
      lastUpdated = savedAt;
      showingSavedCopy = true;
      loadState = LoadState.ready;
    } on Object {
      _prefs.remove(_cacheKey);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    super.dispose();
  }
}
