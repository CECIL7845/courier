import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:courier/api/courier_api.dart';
import 'package:courier/data/delivery_store.dart';
import 'package:courier/data/outbox.dart';
import 'package:courier/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

// Delivery 7 is cash, £262.50. Delivery 6 is paid online (see deliveries.json).
const cashId = 7;
const paidId = 6;

Future<DeliveryStore> newStore(FakeCourierServer server) async {
  final prefs = await SharedPreferences.getInstance();
  final store = DeliveryStore(
    api: CourierApi(
      client: server.client,
      baseUrl: Uri.parse('http://test'),
      token: 'courier-demo-token',
      sleep: (_) async {},
    ),
    prefs: prefs,
  );
  await store.start();
  return store;
}

/// Opens the app, taps a delivery and then its Delivered button.
Future<void> openDeliveredSheet(WidgetTester tester, DeliveryStore store, String address) async {
  // A small Android phone: 360 x 740 logical pixels.
  tester.view.physicalSize = const Size(1080, 2220);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(CourierApp(store: store));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text(address), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text(address));
  await tester.pumpAndSettle();
  await tester.tap(find.text(address));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('deliveredButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('deliveredButton')));
  await tester.pumpAndSettle();
}

void main() {
  late FakeCourierServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = FakeCourierServer();
  });

  group('marking a delivery delivered', () {
    testWidgets('a wrong cash amount is refused with a clear message and nothing is sent', (tester) async {
      final store = await tester.runAsync(() => newStore(server));
      await openDeliveredSheet(tester, store!, '30 Rye Lane');

      await tester.enterText(find.byKey(const Key('cashField')), '260');
      await tester.tap(find.byKey(const Key('confirmDelivered')));
      await tester.pumpAndSettle();

      expect(find.textContaining('This delivery is £262.50 in cash. You entered £260.00'), findsOneWidget);
      expect(find.textContaining('£2.50 short'), findsOneWidget);
      expect(server.completeRequests, isEmpty);
      expect(store.pendingFor(cashId), isNull);
      store.dispose();
    });

    testWidgets('the right cash marks it delivered', (tester) async {
      final store = await tester.runAsync(() => newStore(server));
      await openDeliveredSheet(tester, store!, '30 Rye Lane');

      await tester.enterText(find.byKey(const Key('cashField')), '262.50');
      await tester.tap(find.byKey(const Key('confirmDelivered')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(server.completeRequests.length, 1);
      expect(server.completeRequests.single.id, cashId);
      expect(server.completeRequests.single.body['cashCollected'], 262.5);
      expect(store.byId(cashId)!.status.name, 'delivered');
      expect(store.pending, isEmpty);
      store.dispose();
    });

    testWidgets('a paid delivery asks for no cash and sends cashCollected 0', (tester) async {
      final store = await tester.runAsync(() => newStore(server));
      await openDeliveredSheet(tester, store!, '27 Mare Street');

      expect(find.byKey(const Key('cashField')), findsNothing);
      expect(find.text('Paid online. Do not take any money.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirmDelivered')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(server.completeRequests.single.id, paidId);
      expect(server.completeRequests.single.body['cashCollected'], 0);
      store.dispose();
    });
  });

  test('a double tap sends one request', () async {
    final store = await newStore(server);
    final d = store.byId(cashId)!;

    // Two taps arrive before the first one has finished saving.
    final results = await Future.wait([store.markDelivered(d, 26250), store.markDelivered(d, 26250)]);
    await store.sync();

    expect(results.whereType<MarkSaved>().length, 1);
    expect(store.pending, isEmpty);
    expect(server.completeRequests.length, 1);
    store.dispose();
  });

  group('marking delivered without signal', () {
    test('it is kept on the phone and sent later with the same idempotency key', () async {
      var store = await newStore(server);
      server.offline = true;

      final result = await store.markDelivered(store.byId(cashId)!, 26250);
      expect(result, isA<MarkSaved>());
      await store.sync(); // fails: no signal
      expect(store.pendingFor(cashId)!.state, PendingState.sending);
      final key = store.pendingFor(cashId)!.idempotencyKey;

      // The courier closes the app in the lift. A new store reads the same phone storage.
      store.dispose();
      server.offline = false;
      store = await newStore(server);
      await store.sync();

      expect(server.completeRequests.where((r) => r.id == cashId).length, 1);
      expect(server.completeRequests.last.headers['Idempotency-Key'], key);
      expect(store.pending, isEmpty);
      expect(store.byId(cashId)!.status.name, 'delivered');
      store.dispose();
    });

    test('when the answer is lost the retry reuses the key, so the server records it once', () async {
      final store = await newStore(server);
      server.dropNextCompleteAnswer = true; // recorded on the server, answer lost

      await store.markDelivered(store.byId(cashId)!, 26250);
      await store.sync(); // waits for the first attempt, whose answer is lost
      expect(store.pendingFor(cashId)!.state, PendingState.sending);

      await store.sync();
      expect(server.completeRequests.length, 2);
      expect(server.completeRequests[0].headers['Idempotency-Key'],
          server.completeRequests[1].headers['Idempotency-Key']);
      expect(store.pending, isEmpty, reason: 'the retry got 200, not 409 already_delivered');
      store.dispose();
    });

    test('a 422 cash_mismatch from the server is shown to the courier, not dropped', () async {
      final store = await newStore(server);
      server.nextCompleteResponse = http.Response('{"code":"cash_mismatch","expected":270}', 422);

      await store.markDelivered(store.byId(cashId)!, 26250);
      await store.sync();

      final p = store.pendingFor(cashId)!;
      expect(p.state, PendingState.needsAttention);
      expect(p.problem, 'cash_mismatch');
      expect(p.expectedPence, 27000);
      expect(store.shownStatus(store.byId(cashId)!), ShownStatus.needsAttention);
      store.dispose();
    });

    test('a phone with the wrong date still sends the real delivery time', () async {
      // The server's Date header says 3 days later than this phone's clock.
      final serverNow = DateTime.now().toUtc().add(const Duration(days: 3));
      final sent = <Map<String, Object?>>[];
      final client = MockClient((req) async {
        final headers = {'date': HttpDate.format(serverNow), 'content-type': 'application/json'};
        if (req.method == 'POST') {
          sent.add(jsonDecode(req.body) as Map<String, Object?>);
          return http.Response('{"id":7,"status":"delivered"}', 200, headers: headers);
        }
        return server.client.get(req.url, headers: req.headers).then(
            (r) => http.Response(r.body, r.statusCode, headers: headers));
      });
      final store = DeliveryStore(
        api: CourierApi(client: client, baseUrl: Uri.parse('http://test'), token: 'courier-demo-token'),
        prefs: await SharedPreferences.getInstance(),
      );
      await store.start();
      await store.markDelivered(store.byId(cashId)!, 26250);
      await store.sync();

      final deliveredAt = DateTime.parse(sent.single['deliveredAt'] as String);
      expect(deliveredAt.difference(serverNow).inSeconds.abs(), lessThan(5));
      store.dispose();
    });

    test('a 503 keeps the delivery waiting instead of reporting an error', () async {
      final store = await newStore(server);
      server.nextCompleteResponse = http.Response('{"code":"unavailable"}', 503);

      await store.markDelivered(store.byId(paidId)!, 0);
      await store.sync();

      expect(store.pendingFor(paidId)!.state, PendingState.sending);
      await store.sync();
      expect(store.pending, isEmpty);
      store.dispose();
    });
  });
}
