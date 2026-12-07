# Kerbwise Courier

A courier app for Kerbwise, built in **Flutter** (Flutter 3.41, Dart 3.11). It targets Android 7 and newer. The code has an iOS target, but it has not been built or tested on iOS.

A courier sees all of today's deliveries and opens one for the address, what to collect and a button to call the customer. They then mark it delivered. A cash delivery needs the exact cash: a wrong amount is refused with a message that says how far off it is. A paid delivery takes no cash. Each Delivered tap is saved on the phone first and sent when there is signal, so dead zones and double taps cannot lose or duplicate a delivery.

Also in this repository: `DECISIONS.md` (Step 2), `REVIEW.md` and `REPLY.md` (Step 3), and the starter files in `starter/`.

## Run it on an Android emulator

You need Node 18 or newer, Flutter 3.41 or a newer 3.x, and Android Studio with one emulator (any recent Android image).

```sh
# 1. Start the mock API on port 4000. Add --real for the busy-day behaviour.
node starter/courier-server.js

# 2. In another terminal, start an emulator, then run the app.
flutter pub get
flutter emulators                     # lists your emulators
flutter emulators --launch <name>
flutter run
```

The app talks to `http://10.0.2.2:4000`, which is your computer as seen from the emulator.

## Run it on an Android phone

1. On the phone, turn on Developer options and USB debugging. Connect it by USB and accept the prompt; `flutter devices` should list it.
2. Put the phone and the computer on the same Wi-Fi. Find the computer's address (macOS: `ipconfig getifaddr en0`; Windows: `ipconfig`).
3. Start the mock with `node starter/courier-server.js`, and allow Node through the firewall if asked.
4. Run the app, pointing it at your computer:

```sh
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:4000
```

To send someone an APK instead, which is how Kerbwise ships today:

```sh
flutter build apk --release --split-per-abi --dart-define=API_BASE_URL=http://192.168.1.20:4000
# Most phones: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk (about 17 MB)
# Older 32-bit phones: app-armeabi-v7a-release.apk (about 15 MB)
```

This APK is signed with the debug key and talks plain HTTP to the mock. Before a real release it needs three changes:
- the live HTTPS address;
- a Kerbwise signing key;
- `usesCleartextTraffic` removed from `android/app/src/main/AndroidManifest.xml`.

## Tests

```sh
flutter test
flutter analyze
```

There are 14 tests, and all pass. Nine are about marking a delivery delivered and are in `test/mark_delivered_test.dart`:

- a wrong cash amount is refused with a clear message and nothing is sent;
- the right cash marks it delivered;
- a paid delivery asks for no cash and sends `cashCollected: 0`;
- a double tap sends one request;
- with no signal, the delivery is kept on the phone, survives the app being closed, and is sent later with the same idempotency key;
- when the server records a delivery but the answer is lost, the retry reuses the key and the server records it once;
- a `cash_mismatch` from the server is shown to the courier;
- a phone with the wrong date still sends the real delivery time;
- a 503 keeps the delivery waiting instead of reporting an error.

The other five are in `test/api_and_money_test.dart`. They cover money parsing, fetching all 60 deliveries across pages, live-platform data quirks and a busy (429) page.

The tests run against an in-memory fake API built from `test/fixtures/deliveries.json`.

## How it is built

```
lib/
  main.dart                  app start, API address, sends saved deliveries when the app reopens
  api/courier_api.dart       HTTP: paging, retries for reads, completion outcomes, server clock
  models/delivery.dart       Delivery, read tolerantly (string amounts, missing phone, unknown status)
  models/money.dart          money as whole pence; parsing what the courier types
  data/outbox.dart           saved Delivered taps (no personal data) and idempotency keys
  data/delivery_store.dart   list state, cache, sending saved deliveries, retry and backoff
  ui/                        list, delivery, Delivered sheet, messages, theme
test/                        tests and the fake API
starter/                     the files from the brief, including the mock server
docs/screenshots/            the app on an emulator, calm and real API
```

App state lives in one `ChangeNotifier` (`DeliveryStore`), shared through an `InheritedNotifier`. Packages: `http`, `shared_preferences`, `url_launcher`.
