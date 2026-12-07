import '../api/courier_api.dart';
import '../data/outbox.dart';
import '../models/money.dart';

/// Every sentence a courier can see when something is wrong, in one place.

String loadFailureText(ApiFailure f) => switch (f) {
      ApiFailure.offline => 'No signal. Your list will update when you are back online.',
      ApiFailure.timeout => 'The connection is very slow. Pull down to try again.',
      ApiFailure.busy => 'The system is busy. Pull down to try again in a moment.',
      ApiFailure.unauthorized => 'You are signed out. Call the office.',
      ApiFailure.server => 'Something went wrong on our side. Pull down to try again.',
    };

String wrongCashText({required int entered, required int expected}) {
  final diff = (entered - expected).abs();
  final direction = entered < expected ? 'short' : 'over';
  return 'This delivery is ${formatPence(expected)} in cash. You entered '
      '${formatPence(entered)}, which is ${formatPence(diff)} $direction. '
      'Count the cash again. If the customer cannot pay ${formatPence(expected)}, '
      'do not hand over the parcel: call the office.';
}

String problemTitle(PendingCompletion p) => switch (p.problem) {
      'cash_mismatch' => 'Cash amount not accepted',
      'already_delivered' => 'Already marked delivered',
      'reassigned' => 'Moved to another courier',
      _ => 'Not accepted',
    };

String problemText(PendingCompletion p) => switch (p.problem) {
      'cash_mismatch' => p.expectedPence == null
          ? 'The office has a different amount for this delivery than the '
              '${formatPence(p.cashPence)} you entered. Call the office.'
          : 'The office now has ${formatPence(p.expectedPence!)} for this delivery, '
              'not ${formatPence(p.cashPence)}. Check the cash with the customer and '
              'enter it again, or call the office.',
      'already_delivered' =>
        'Someone had already marked this delivered, so your ${formatPence(p.cashPence)} '
            'was not recorded. Tell the office what you collected.',
      'reassigned' => 'The office gave this delivery to another courier. If you still '
          'have the parcel, call the office before handing it over.',
      _ => 'The system did not accept this delivery. Call the office and tell them '
          'what happened.',
    };

String problemAction(PendingCompletion p) =>
    p.problem == 'cash_mismatch' ? 'Enter cash again' : 'I have told the office';
