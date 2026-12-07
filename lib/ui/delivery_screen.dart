import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/delivery_store.dart';
import '../data/outbox.dart';
import '../models/delivery.dart';
import '../models/money.dart';
import 'complete_sheet.dart';
import 'deliveries_screen.dart' show PaymentChip, StatusChip;
import 'messages.dart';
import 'store_scope.dart';
import 'theme.dart';

class DeliveryScreen extends StatefulWidget {
  const DeliveryScreen({super.key, required this.deliveryId});
  final int deliveryId;

  @override
  State<DeliveryScreen> createState() => _DeliveryScreenState();
}

class _DeliveryScreenState extends State<DeliveryScreen> {
  bool _detailLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_detailLoaded) {
      _detailLoaded = true;
      // Cash due and notes only come with the detail. The list data is enough
      // to work with if this fails (no signal).
      StoreScope.of(context).loadDetail(widget.deliveryId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final d = store.byId(widget.deliveryId);
    if (d == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This delivery is no longer on your list.')),
      );
    }
    final theme = Theme.of(context);
    final pending = store.pendingFor(d.id);
    final status = store.shownStatus(d);

    return Scaffold(
      appBar: AppBar(title: Text(_time(d))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text(d.address.line1, style: theme.textTheme.headlineSmall),
            Text(d.address.area, style: theme.textTheme.titleMedium),
            if (d.address.landmark != null) ...[
              const SizedBox(height: 6),
              Row(children: [
                const Icon(Icons.place_outlined, size: 20),
                const SizedBox(width: 6),
                Expanded(child: Text(d.address.landmark!, style: theme.textTheme.bodyLarge)),
              ]),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 6, children: [PaymentChip(delivery: d), StatusChip(status: status)]),
            const SizedBox(height: 20),
            _DueBox(delivery: d),
            const SizedBox(height: 16),
            _Row(label: 'Customer', value: d.customerName),
            _Row(label: 'Items', value: '${d.itemCount}'),
            if (d.notes != null) _Row(label: 'Notes', value: d.notes!),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              key: const Key('callButton'),
              onPressed: d.phone == null ? null : () => _call(context, d.phone!),
              icon: const Icon(Icons.call),
              label: Text(d.phone == null ? 'No phone number' : 'Call customer'),
            ),
            if (d.phone == null)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('We have no number for this customer. Call the office if you need to reach them.'),
              ),
            const SizedBox(height: 12),
            if (pending != null && pending.state == PendingState.needsAttention)
              _ProblemBox(pending: pending, store: store)
            else if (pending != null)
              _InfoBox(
                color: KerbwiseColors.warn,
                text: 'Marked delivered with ${formatPence(pending.cashPence)}. Saved on this phone; '
                    'it will be sent when you have signal.',
              )
            else if (d.canComplete)
              FilledButton.icon(
                key: const Key('deliveredButton'),
                onPressed: () async {
                  final saved = await showCompleteSheet(context, store, d);
                  if (saved && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Saved as delivered. If you have no signal it will be sent later.'),
                    ));
                    Navigator.of(context).pop();
                  }
                },
                icon: const Icon(Icons.check),
                label: const Text('Delivered'),
              )
            else if (d.isOpen)
              const _InfoBox(
                color: KerbwiseColors.bad,
                text: 'We cannot tell what to collect for this delivery. Call the office before handing it over.',
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _call(BuildContext context, String phone) async {
    final ok = await launchUrl(Uri(scheme: 'tel', path: phone));
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open the phone app. The number is $phone.')));
    }
  }
}

class _DueBox extends StatelessWidget {
  const _DueBox({required this.delivery});
  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final d = delivery;
    final theme = Theme.of(context);
    final (title, sub, color) = switch (d.paymentMode) {
      PaymentMode.cash when d.expectedCashPence != null =>
        ('Collect ${formatPence(d.expectedCashPence!)}', 'Cash at the door', KerbwiseColors.accent),
      PaymentMode.paid => ('Nothing to collect', 'Paid online. Do not take money.', KerbwiseColors.good),
      _ => ('Amount unknown', 'Call the office before handing over', KerbwiseColors.bad),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(border: Border.all(color: color, width: 2), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: theme.textTheme.headlineSmall?.copyWith(color: color)),
        Text(sub, style: theme.textTheme.bodyLarge),
      ]),
    );
  }
}

class _ProblemBox extends StatelessWidget {
  const _ProblemBox({required this.pending, required this.store});
  final PendingCompletion pending;
  final DeliveryStore store;

  @override
  Widget build(BuildContext context) => _InfoBox(
        color: KerbwiseColors.bad,
        title: problemTitle(pending),
        text: problemText(pending),
        action: FilledButton(
          onPressed: () => store.dismissProblem(pending.deliveryId),
          child: Text(problemAction(pending)),
        ),
      );
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.color, required this.text, this.title, this.action});
  final Color color;
  final String text;
  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          border: Border.all(color: color, width: 1.5),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color)),
          Text(text, style: Theme.of(context).textTheme.bodyLarge),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ]),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 96, child: Text(label, style: const TextStyle(color: KerbwiseColors.muted))),
          Expanded(child: Text(value, style: Theme.of(context).textTheme.bodyLarge)),
        ]),
      );
}

String _time(Delivery d) {
  final s = d.scheduledAt?.toLocal();
  if (s == null) return 'Delivery';
  return 'Due ${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}';
}
