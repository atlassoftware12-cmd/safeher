import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Live location sharing without raising an alarm, e.g. for a taxi ride home.
class ShareScreen extends StatefulWidget {
  const ShareScreen({super.key});
  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  static const _options = [15, 30, 60, 120, 240];
  int _minutes = 60;
  bool _busy = false;
  late final Timer _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(int m) => m < 60 ? '$m min' : '${m ~/ 60} hour${m >= 120 ? 's' : ''}';

  @override
  Widget build(BuildContext context) {
    final sos = context.watch<SosController>();
    final contacts = context.watch<Session>().contacts;
    final share = sos.share;

    return Scaffold(
      appBar: AppBar(title: const Text('Share live location')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
          if (share == null) ...[
            const Text(
              'Your trusted contacts get a link by SMS and can follow you on a map in any browser. '
              'Nothing is shown after the time runs out or when you stop.',
              style: TextStyle(color: AppColors.muted, fontSize: 15, height: 1.45),
            ),
            const SizedBox(height: 24),
            const SectionLabel('Share for'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in _options)
                ChoiceChip(
                  label: Text(_label(m)),
                  selected: _minutes == m,
                  onSelected: (_) => setState(() => _minutes = m),
                ),
            ]),
            const SizedBox(height: 24),
            const SectionLabel('Will be sent to'),
            if (contacts.isEmpty)
              const Notice(icon: Icons.person_add_alt, text: 'Add a trusted contact first.')
            else
              Card(
                child: Column(children: [
                  for (final (i, c) in contacts.indexed) ...[
                    if (i > 0) const Divider(indent: 72),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      leading: Avatar(c.initials, color: AppColors.shareTint, fg: AppColors.share),
                      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(c.phone),
                    ),
                  ],
                ]),
              ),
            const SizedBox(height: 28),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.share),
              onPressed: _busy || contacts.isEmpty ? null : () => _run(() => sos.startShare(_minutes)),
              icon: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Icon(Icons.share_location),
              label: Text('Start sharing for ${_label(_minutes)}'),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: AppColors.share, borderRadius: BorderRadius.circular(radius)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.share_location, color: Colors.white),
                  SizedBox(width: 8),
                  Text('Sharing live', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 10),
                Text(
                  'Until ${formatTime(share.expiresAt!)} · '
                  '${formatDuration(share.expiresAt!.difference(DateTime.now()))} left',
                  style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 15),
                ),
                if (sos.lastUploadAt != null) ...[
                  const SizedBox(height: 4),
                  Text('Last update sent ${timeAgo(sos.lastUploadAt!)}',
                      style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 15)),
                ],
              ]),
            ),
            if (sos.serverProblem != null) ...[
              const SizedBox(height: 12),
              Notice(icon: Icons.sync_problem, text: 'Updates queued: ${sos.serverProblem}'),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: share.shareUrl));
                showInfo(context, 'Link copied. Paste it in any chat to share with others.');
              },
              icon: const Icon(Icons.link),
              label: const Text('Copy link'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : () => _run(sos.endShare),
              child: const Text('Stop sharing'),
            ),
          ],
        ]),
      ),
    );
  }
}
