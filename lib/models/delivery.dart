import 'money.dart';

enum PaymentMode { cash, paid, unknown }

enum DeliveryStatus { assigned, out, delivered, failed, unknown }

class Address {
  const Address({required this.line1, required this.area, this.landmark});

  final String line1;
  final String area;
  final String? landmark;

  factory Address.fromJson(Object? json) {
    final j = json is Map ? json : const {};
    final landmark = _str(j['landmark']);
    return Address(
      line1: _str(j['line1']) ?? '',
      area: _str(j['area']) ?? '',
      landmark: (landmark == null || landmark.isEmpty) ? null : landmark,
    );
  }

  Map<String, Object?> toJson() =>
      {'line1': line1, 'area': area, if (landmark != null) 'landmark': landmark};
}

class Delivery {
  const Delivery({
    required this.id,
    required this.customerName,
    required this.phone,
    required this.address,
    required this.itemCount,
    required this.amountPence,
    required this.paymentMode,
    required this.status,
    required this.scheduledAt,
    required this.channel,
    this.cashDuePence,
    this.notes,
  });

  final int id;
  final String customerName;

  /// Null on the live platform for some customers (seen on Instagram orders).
  final String? phone;
  final Address address;
  final int itemCount;

  /// Null when the API sent an amount we could not read. Such a delivery can be
  /// seen but not completed, so we never guess what cash to collect.
  final int? amountPence;
  final PaymentMode paymentMode;
  final DeliveryStatus status;

  /// Null when the time could not be read.
  final DateTime? scheduledAt;
  final String channel;

  /// Only present on GET /deliveries/:id.
  final int? cashDuePence;
  final String? notes;

  /// The cash the courier must collect, or null when we cannot be sure.
  int? get expectedCashPence {
    switch (paymentMode) {
      case PaymentMode.paid:
        return 0;
      case PaymentMode.cash:
        return cashDuePence ?? amountPence;
      case PaymentMode.unknown:
        return null;
    }
  }

  bool get isOpen =>
      status == DeliveryStatus.assigned || status == DeliveryStatus.out;

  /// A delivery can be completed in the app only when we know exactly what is due.
  bool get canComplete => isOpen && expectedCashPence != null;

  factory Delivery.fromJson(Map<String, Object?> j) {
    return Delivery(
      id: (j['id'] as num).toInt(),
      customerName: _str(j['customerName']) ?? 'Customer',
      phone: _nonEmpty(_str(j['phone'])),
      address: Address.fromJson(j['address']),
      itemCount: (j['items'] is num) ? (j['items'] as num).toInt() : 0,
      amountPence: penceFromApi(j['amount']),
      paymentMode: switch (j['paymentMode']) {
        'cash' => PaymentMode.cash,
        'paid' => PaymentMode.paid,
        _ => PaymentMode.unknown,
      },
      status: switch (j['status']) {
        'assigned' => DeliveryStatus.assigned,
        'out' => DeliveryStatus.out,
        'delivered' => DeliveryStatus.delivered,
        'failed' => DeliveryStatus.failed,
        _ => DeliveryStatus.unknown,
      },
      scheduledAt: parseApiTime(j['scheduledAt']),
      channel: _str(j['channel']) ?? '',
      cashDuePence: j.containsKey('cashDue') ? penceFromApi(j['cashDue']) : null,
      notes: _nonEmpty(_str(j['notes'])),
    );
  }

  /// What we keep on the phone between launches. The customer's phone number
  /// and the delivery notes (gate codes) are deliberately left out: phones get
  /// lost and couriers leave.
  Map<String, Object?> toCacheJson() => {
        'id': id,
        'customerName': customerName,
        'address': address.toJson(),
        'items': itemCount,
        'amount': amountPence == null ? null : amountPence! / 100,
        'paymentMode': paymentMode.name,
        'status': status.name,
        'scheduledAt': scheduledAt?.toUtc().toIso8601String(),
        'channel': channel,
      };

  Delivery copyWith({DeliveryStatus? status}) => Delivery(
        id: id,
        customerName: customerName,
        phone: phone,
        address: address,
        itemCount: itemCount,
        amountPence: amountPence,
        paymentMode: paymentMode,
        status: status ?? this.status,
        scheduledAt: scheduledAt,
        channel: channel,
        cashDuePence: cashDuePence,
        notes: notes,
      );
}

/// Times should be ISO 8601 with a zone. Some live orders arrive without one
/// ("2026-12-07T11:30:00"); Dart then reads them as the phone's local time,
/// which for London couriers is London time. See DECISIONS.md.
DateTime? parseApiTime(Object? value) {
  if (value is! String) return null;
  return DateTime.tryParse(value);
}

String? _str(Object? v) => v is String ? v : v?.toString();
String? _nonEmpty(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
