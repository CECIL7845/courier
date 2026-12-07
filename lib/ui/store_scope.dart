import 'package:flutter/widgets.dart';

import '../data/delivery_store.dart';

/// Makes the store available to every screen and rebuilds them when it changes.
class StoreScope extends InheritedNotifier<DeliveryStore> {
  const StoreScope({super.key, required DeliveryStore store, required super.child})
      : super(notifier: store);

  static DeliveryStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
