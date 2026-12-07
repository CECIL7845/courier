import 'package:courier/api/courier_api.dart';
import 'package:courier/models/delivery.dart';
import 'package:courier/models/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_server.dart';

CourierApi apiFor(http.Client client) => CourierApi(
      client: client,
      baseUrl: Uri.parse('http://test'),
      token: 'courier-demo-token',
      sleep: (_) async {},
    );

void main() {
  group('money', () {
    test('courier input is read as pence', () {
      expect(parsePence('40'), 4000);
      expect(parsePence('40.5'), 4050);
      expect(parsePence(' £40.50 '), 4050);
      expect(parsePence('40,50'), 4050);
      expect(parsePence('40.505'), isNull);
      expect(parsePence('forty'), isNull);
      expect(parsePence(''), isNull);
    });

    test('API amounts may be numbers or strings', () {
      expect(penceFromApi(113.25), 11325);
      expect(penceFromApi(0.1 + 0.2), 30);
      expect(penceFromApi('110.00'), 11000);
      expect(penceFromApi(null), isNull);
      expect(formatPence(26250), '£262.50');
      expect(poundsForApi(26250), 262.5);
      expect(poundsForApi(4000), 40);
    });
  });

  group('list', () {
    test('all 60 deliveries are fetched across pages of 25', () async {
      final server = FakeCourierServer();
      final list = await apiFor(server.client).fetchAllDeliveries();
      expect(list.length, 60);
      expect(list.map((d) => d.id).toSet().length, 60);
    });

    test('live-platform quirks do not break the list', () async {
      final client = MockClient((req) async => http.Response(
            '{"items":[{"id":31,"customerName":"A","phone":null,"address":{"line1":"1 X St","area":"Y"},'
            '"items":1,"amount":"110.00","currency":"GBP","paymentMode":"cash","status":"failed",'
            '"scheduledAt":"2026-12-07T11:30:00","channel":"instagram"}],"next":null}',
            200,
          ));
      final d = (await apiFor(client).fetchAllDeliveries()).single;
      expect(d.amountPence, 11000);
      expect(d.phone, isNull);
      expect(d.status, DeliveryStatus.failed);
      expect(d.scheduledAt, isNotNull);
      expect(d.canComplete, isFalse);
    });

    test('a busy page is retried instead of returning half a list', () async {
      final server = FakeCourierServer();
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        if (calls == 2) return http.Response('{"code":"slow_down"}', 429, headers: {'retry-after': '3'});
        return server.client.get(req.url, headers: req.headers);
      });
      final list = await apiFor(client).fetchAllDeliveries();
      expect(list.length, 60);
    });
  });
}
