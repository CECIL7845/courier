/// Money is held as whole pence so that comparing what a courier collected with
/// what is due never suffers from floating point rounding (0.1 + 0.2 != 0.3).
library;

/// Reads an amount sent by the API. The calm API sends numbers; on the live
/// platform Instagram orders arrive as strings such as "110.00".
/// Returns null when the value is missing or not a sensible amount.
int? penceFromApi(Object? value) {
  if (value is num) {
    if (value.isNaN || value.isInfinite || value < 0) return null;
    return (value * 100).round();
  }
  if (value is String) return parsePence(value);
  return null;
}

final _amount = RegExp(r'^(\d{1,6})(?:\.(\d{1,2}))?$');

/// Parses an amount typed by a courier or sent as text: "40", "40.5", "40.50",
/// "£40.50", " 40.50 ". A comma is accepted as the decimal point ("40,50")
/// because some phone keyboards only offer a comma.
/// Returns null for anything else (letters, three decimals, negatives).
int? parsePence(String input) {
  var s = input.trim().replaceAll('£', '').replaceAll(' ', '');
  if (!s.contains('.') && s.contains(',')) s = s.replaceAll(',', '.');
  final m = _amount.firstMatch(s);
  if (m == null) return null;
  final pounds = int.parse(m.group(1)!);
  final fraction = m.group(2) ?? '0';
  final pence = int.parse(fraction.padRight(2, '0'));
  return pounds * 100 + pence;
}

/// £40.00, £1,234.50
String formatPence(int pence) {
  final pounds = (pence ~/ 100).toString();
  final withCommas = pounds.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '£$withCommas.${(pence % 100).toString().padLeft(2, '0')}';
}

/// The number the API expects in `cashCollected` (pounds, up to 2 decimals).
num poundsForApi(int pence) =>
    pence % 100 == 0 ? pence ~/ 100 : double.parse((pence / 100).toStringAsFixed(2));
