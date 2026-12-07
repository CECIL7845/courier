import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/delivery_store.dart';
import '../models/delivery.dart';
import '../models/money.dart';
import 'messages.dart';
import 'theme.dart';

/// Asks for the cash (or a confirmation for a paid order) and records the
/// delivery. Returns true when it was saved.
Future<bool> showCompleteSheet(BuildContext context, DeliveryStore store, Delivery d) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => CompleteSheet(store: store, delivery: d),
  );
  return saved ?? false;
}

class CompleteSheet extends StatefulWidget {
  const CompleteSheet({super.key, required this.store, required this.delivery});
  final DeliveryStore store;
  final Delivery delivery;

  @override
  State<CompleteSheet> createState() => _CompleteSheetState();
}

class _CompleteSheetState extends State<CompleteSheet> {
  final _cash = TextEditingController();
  String? _error;
  bool _submitting = false;

  bool get _isCash => widget.delivery.paymentMode == PaymentMode.cash;

  @override
  void dispose() {
    _cash.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    // Set before any await: a second tap while this one is running does nothing.
    if (_submitting) return;
    final int cash;
    if (_isCash) {
      final text = _cash.text.trim();
      if (text.isEmpty) {
        setState(() => _error = 'Enter the cash you collected.');
        return;
      }
      final parsed = parsePence(text);
      if (parsed == null) {
        setState(() => _error = 'Enter the amount in pounds and pence, like 40.50.');
        return;
      }
      cash = parsed;
    } else {
      cash = 0;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    final result = await widget.store.markDelivered(widget.delivery, cash);
    if (!mounted) return;
    switch (result) {
      case MarkSaved():
      case MarkIgnored():
        Navigator.of(context).pop(result is MarkSaved);
      case MarkWrongCash(:final expectedPence):
        setState(() {
          _submitting = false;
          _error = wrongCashText(entered: cash, expected: expectedPence);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.delivery;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Hand over the parcel', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            if (_isCash) ...[
              Text('Collect ${formatPence(d.expectedCashPence!)} in cash, then enter what you collected.',
                  style: theme.textTheme.bodyLarge),
              const SizedBox(height: 16),
              TextField(
                key: const Key('cashField'),
                controller: _cash,
                autofocus: true,
                enabled: !_submitting,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,£ ]'))],
                style: theme.textTheme.headlineSmall,
                decoration: InputDecoration(
                  labelText: 'Cash collected',
                  prefixText: '£ ',
                ),
                onSubmitted: (_) => _confirm(),
              ),
            ] else
              Text('Paid online. Do not take any money.', style: theme.textTheme.bodyLarge),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('cashError'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: KerbwiseColors.bad.withValues(alpha: 0.08),
                  border: Border.all(color: KerbwiseColors.bad, width: 1.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(_error!, style: const TextStyle(color: KerbwiseColors.bad, fontWeight: FontWeight.w700)),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('confirmDelivered'),
              onPressed: _submitting ? null : _confirm,
              child: Text(_submitting
                  ? 'Saving…'
                  : _isCash
                      ? 'Confirm cash and mark delivered'
                      : 'Mark delivered'),
            ),
          ],
        ),
      ),
    );
  }
}
