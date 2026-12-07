import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api/courier_api.dart';
import 'data/delivery_store.dart';
import 'ui/deliveries_screen.dart';
import 'ui/store_scope.dart';
import 'ui/theme.dart';

/// 10.0.2.2 is the computer running the mock, as seen from the Android emulator.
/// On a real phone pass your computer's address:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.20:4000
const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:4000');

/// The demo token from the API notes. A real build would get a per-courier
/// token at sign-in instead of shipping one in the APK.
const apiToken = String.fromEnvironment('API_TOKEN', defaultValue: 'courier-demo-token');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final store = DeliveryStore(
    api: CourierApi(client: http.Client(), baseUrl: Uri.parse(apiBaseUrl), token: apiToken),
    prefs: prefs,
  );
  runApp(CourierApp(store: store));
  store.start();
}

class CourierApp extends StatefulWidget {
  const CourierApp({super.key, required this.store});
  final DeliveryStore store;

  @override
  State<CourierApp> createState() => _CourierAppState();
}

class _CourierAppState extends State<CourierApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.store.onResume();
  }

  @override
  Widget build(BuildContext context) => StoreScope(
        store: widget.store,
        child: MaterialApp(
          title: 'Kerbwise Courier',
          theme: buildTheme(),
          home: const DeliveriesScreen(),
        ),
      );
}
