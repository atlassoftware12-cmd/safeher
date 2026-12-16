import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../services/location.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.active});
  final bool active;
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Alert>? _alerts;
  Object? _error;
  bool _loadingMore = false;
  bool _hasMore = true;

  Api get _api => context.read<Session>().api;

  @override
  void didUpdateWidget(HistoryScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _load(); // refresh each time the tab is opened
  }

  Future<void> _load() async {
    try {
      final list = await _api.get('/alerts?limit=30') as List;
      setState(() {
        _alerts = [for (final j in list) Alert.fromJson(j)];
        _hasMore = list.length == 30;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = e);
    }
  }

  Future<void> _more() async {
    if (_loadingMore || !_hasMore || _alerts == null || _alerts!.isEmpty) return;
    _loadingMore = true;
    try {
      final before = Uri.encodeQueryComponent(_alerts!.last.startedAt.toUtc().toIso8601String());
      final list = await _api.get('/alerts?limit=30&before=$before') as List;
      setState(() {
        _alerts!.addAll([for (final j in list) Alert.fromJson(j)]);
        _hasMore = list.length == 30;
      });
    } catch (_) {
    } finally {
      _loadingMore = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final alerts = _alerts;
    Widget body;
    if (alerts == null && _error == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (alerts == null) {
      body = ListView(padding: const EdgeInsets.all(20), children: [
        Notice(icon: Icons.cloud_off_outlined, text: _error.toString(), action: 'Retry', onAction: _load),
      ]);
    } else if (alerts.isEmpty) {
      body = ListView(padding: const EdgeInsets.all(24), children: const [
        SizedBox(height: 60),
        Icon(Icons.history, size: 48, color: AppColors.muted),
        SizedBox(height: 16),
        Text('No alerts yet', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        SizedBox(height: 6),
        Text('SOS alerts and location shares you send will be listed here.',
            textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
      ]);
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 300) _more();
          return false;
        },
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          itemCount: alerts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) => _AlertCard(alerts[i]),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Alert history')),
      body: RefreshIndicator(onRefresh: _load, child: body),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard(this.a);
  final Alert a;

  @override
  Widget build(BuildContext context) {
    final sms = a.deliveries.where((d) => d.channel == 'sms');
    final smsOk = sms.where((d) => d.status == 'sent').length;
    final push = a.deliveries.where((d) => d.channel == 'push' && d.status == 'sent').length;
    final end = a.endedAt;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _AlertDetail(a)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(color: a.isSos ? AppColors.sosTint : AppColors.shareTint, borderRadius: BorderRadius.circular(12)),
              child: Icon(a.isSos ? Icons.sos : Icons.share_location, color: a.isSos ? AppColors.sosDeep : AppColors.share),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(a.isSos ? 'SOS alert${a.trigger == 'shake' ? ' · shake' : ''}' : 'Live location share',
                      style: Theme.of(context).textTheme.titleMedium)),
                  _StatusPill(active: a.isActive),
                ]),
                const SizedBox(height: 4),
                Text(formatDate(a.startedAt), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 8),
                Text(
                  [
                    if (end != null) 'Lasted ${formatDuration(end.difference(a.startedAt))}',
                    if (sms.isNotEmpty) 'SMS $smsOk/${sms.length}',
                    if (push > 0) 'Push $push',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.active});
  final bool active;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: active ? AppColors.sosTint : AppColors.safeTint, borderRadius: BorderRadius.circular(6)),
        child: Text(active ? 'Active' : 'Ended',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: active ? AppColors.sosDeep : AppColors.safe)),
      );
}

class _AlertDetail extends StatelessWidget {
  const _AlertDetail(this.a);
  final Alert a;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false, initialChildSize: .7, maxChildSize: .92,
      builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(24, 0, 24, 32), children: [
        Text(a.isSos ? 'SOS alert' : 'Live location share', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text('${formatDate(a.startedAt)}${a.endedAt != null ? ' to ${formatTime(a.endedAt!)}' : ' · still active'}',
            style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 20),
        if (a.lastLat != null) ...[
          const SectionLabel('Last known location'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.place_outlined, color: AppColors.sos),
              title: Text('${a.lastLat!.toStringAsFixed(5)}, ${a.lastLng!.toStringAsFixed(5)}'),
              subtitle: Text([
                if (a.lastAccuracy != null) '±${a.lastAccuracy!.round()} m',
                if (a.lastLocationAt != null) formatTime(a.lastLocationAt!),
              ].join(' · ')),
              trailing: const Icon(Icons.open_in_new, size: 20),
              onTap: () => launchUrl(Uri.parse(LocationService.mapsLink(a.lastLat!, a.lastLng!)),
                  mode: LaunchMode.externalApplication),
            ),
          ),
          const SizedBox(height: 20),
        ],
        const SectionLabel('Notifications'),
        if (a.deliveries.isEmpty)
          const Text('No notifications were recorded for this alert.', style: TextStyle(color: AppColors.muted))
        else
          Card(
            child: Column(children: [
              for (final (i, d) in a.deliveries.indexed) ...[
                if (i > 0) const Divider(indent: 56),
                ListTile(
                  leading: Icon(
                    switch (d.channel) { 'sms' => Icons.sms_outlined, 'push' => Icons.notifications_outlined, _ => Icons.call_outlined },
                    color: AppColors.muted,
                  ),
                  title: Text(d.contactName, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${d.channel.toUpperCase()} · ${formatTime(d.createdAt)}${d.detail != null ? '\n${d.detail}' : ''}'),
                  isThreeLine: d.detail != null,
                  trailing: Text(
                    d.status[0].toUpperCase() + d.status.substring(1),
                    style: TextStyle(fontWeight: FontWeight.w700, color: switch (d.status) {
                      'sent' => AppColors.safe, 'failed' => AppColors.sos, _ => AppColors.warn,
                    }),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );
  }
}
