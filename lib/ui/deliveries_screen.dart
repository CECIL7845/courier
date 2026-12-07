import 'package:flutter/material.dart';

import '../data/delivery_store.dart';
import '../models/delivery.dart';
import '../models/money.dart';
import 'delivery_screen.dart';
import 'messages.dart';
import 'store_scope.dart';
import 'theme.dart';

class DeliveriesScreen extends StatelessWidget {
  const DeliveriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Today')),
      body: SafeArea(child: _body(context, store)),
    );
  }

  Widget _body(BuildContext context, DeliveryStore store) {
    if (store.loadState == LoadState.loading && store.deliveries.isEmpty) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Loading your deliveries…'),
        ]),
      );
    }
    if (store.loadState == LoadState.error && store.deliveries.isEmpty) {
      return _Message(
        icon: Icons.cloud_off,
        title: 'Could not load your deliveries',
        text: loadFailureText(store.loadFailure!),
        action: FilledButton(onPressed: store.refresh, child: const Text('Try again')),
      );
    }

    final toDo = <Delivery>[];
    final done = <Delivery>[];
    for (final d in store.deliveries) {
      final s = store.shownStatus(d);
      (s == ShownStatus.toDo || s == ShownStatus.needsAttention ? toDo : done).add(d);
    }
    int byTime(Delivery a, Delivery b) {
      final at = a.scheduledAt, bt = b.scheduledAt;
      if (at == null || bt == null) return a.id.compareTo(b.id);
      return at.compareTo(bt);
    }

    toDo.sort(byTime);
    done.sort(byTime);

    return RefreshIndicator(
      onRefresh: store.refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _Banners(store: store)),
          if (store.deliveries.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: _Message(
                icon: Icons.inbox_outlined,
                title: 'No deliveries today',
                text: 'When the office gives you deliveries they will appear here. '
                    'Pull down to check again.',
              ),
            )
          else ...[
            _header(context, 'To deliver', toDo.length),
            if (toDo.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Text('All done. Nice work.'),
                ),
              ),
            SliverList.separated(
              itemCount: toDo.length,
              itemBuilder: (_, i) => DeliveryTile(delivery: toDo[i]),
              separatorBuilder: (_, _) => const Divider(),
            ),
            _header(context, 'Done', done.length),
            SliverList.separated(
              itemCount: done.length,
              itemBuilder: (_, i) => DeliveryTile(delivery: done[i]),
              separatorBuilder: (_, _) => const Divider(),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String title, int count) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text('$title ($count)', style: Theme.of(context).textTheme.titleLarge),
        ),
      );
}

class _Banners extends StatelessWidget {
  const _Banners({required this.store});
  final DeliveryStore store;

  @override
  Widget build(BuildContext context) {
    final banners = <Widget>[];
    final waiting = store.waitingCount;
    if (waiting > 0) {
      banners.add(_Banner(
        color: KerbwiseColors.warn,
        icon: Icons.schedule_send,
        text: waiting == 1
            ? '1 delivery saved on this phone, waiting to send. It will go when you have signal.'
            : '$waiting deliveries saved on this phone, waiting to send. They will go when you have signal.',
      ));
    }
    if (store.loadFailure != null && store.deliveries.isNotEmpty) {
      banners.add(_Banner(
        color: KerbwiseColors.muted,
        icon: Icons.cloud_off,
        text: '${loadFailureText(store.loadFailure!)}${_updated(store.lastUpdated)}',
      ));
    } else if (store.showingSavedCopy) {
      banners.add(_Banner(
        color: KerbwiseColors.muted,
        icon: Icons.history,
        text: 'Showing the list saved on this phone${_updated(store.lastUpdated)}. Updating…',
      ));
    }
    return Column(children: banners);
  }

  String _updated(DateTime? t) => t == null ? '' : ' Last updated ${_hm(t)}.';
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.icon, required this.text});
  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          border: Border.all(color: color, width: 1.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ]),
      );
}

class DeliveryTile extends StatelessWidget {
  const DeliveryTile({super.key, required this.delivery});
  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final d = delivery;
    final status = store.shownStatus(d);
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => DeliveryScreen(deliveryId: d.id)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 64,
            child: Text(_timeLabel(d), style: theme.textTheme.titleMedium),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.address.line1, style: theme.textTheme.titleMedium),
              Text('${d.address.area} · ${d.customerName}', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                PaymentChip(delivery: d),
                StatusChip(status: status),
                if (_isEarlierDay(d)) const _Chip(label: 'From an earlier day', color: KerbwiseColors.warn),
              ]),
            ]),
          ),
          const Icon(Icons.chevron_right),
        ]),
      ),
    );
  }
}

class PaymentChip extends StatelessWidget {
  const PaymentChip({super.key, required this.delivery});
  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final d = delivery;
    return switch (d.paymentMode) {
      PaymentMode.paid => const _Chip(label: 'Paid online', color: KerbwiseColors.good),
      PaymentMode.cash => _Chip(
          label: d.expectedCashPence == null ? 'Cash: amount unknown' : 'Cash ${formatPence(d.expectedCashPence!)}',
          color: KerbwiseColors.accent,
          filled: true,
        ),
      PaymentMode.unknown => const _Chip(label: 'Payment unknown', color: KerbwiseColors.bad),
    };
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});
  final ShownStatus status;

  @override
  Widget build(BuildContext context) => switch (status) {
        ShownStatus.toDo => const SizedBox.shrink(),
        ShownStatus.waitingToSend =>
          const _Chip(label: 'Delivered · waiting to send', color: KerbwiseColors.warn, icon: Icons.schedule),
        ShownStatus.needsAttention =>
          const _Chip(label: 'Needs attention', color: KerbwiseColors.bad, icon: Icons.error),
        ShownStatus.delivered => const _Chip(label: 'Delivered', color: KerbwiseColors.good, icon: Icons.check),
        ShownStatus.failed => const _Chip(label: 'Failed', color: KerbwiseColors.bad),
        ShownStatus.unknown => const _Chip(label: 'Status unknown', color: KerbwiseColors.muted),
      };
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color, this.icon, this.filled = false});
  final String label;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: filled ? color : color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 4)],
          Flexible(
            child: Text(label,
                style: TextStyle(
                  color: filled ? Colors.white : color,
                  fontWeight: FontWeight.w800,
                )),
          ),
        ]),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text, this.action});
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: KerbwiseColors.muted),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}

String _hm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String _timeLabel(Delivery d) => d.scheduledAt == null ? '--:--' : _hm(d.scheduledAt!);

bool _isEarlierDay(Delivery d) {
  final s = d.scheduledAt?.toLocal();
  if (s == null || !d.isOpen) return false;
  final now = DateTime.now();
  return DateTime(s.year, s.month, s.day).isBefore(DateTime(now.year, now.month, now.day));
}
