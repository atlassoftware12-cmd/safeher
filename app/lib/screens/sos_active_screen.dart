import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SosActiveScreen extends StatefulWidget {
  const SosActiveScreen({super.key});
  @override
  State<SosActiveScreen> createState() => _SosActiveScreenState();
}

class _SosActiveScreenState extends State<SosActiveScreen> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  bool _ending = false;

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _imSafe() async {
    final tell = await showModalBottomSheet<bool>(context: context, builder: (_) => const _SafeSheet());
    if (tell == null || !mounted) return;
    setState(() => _ending = true);
    try {
      await context.read<SosController>().endSos(tellContacts: tell);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _ending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sos = context.watch<SosController>();
    final contacts = context.read<Session>().contacts;
    final police = context.read<Session>().police;
    if (!sos.sosActive) {
      return Scaffold(body: Center(child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('SOS ended. Go back'))));
    }
    final started = sos.sosStartedAt ?? DateTime.now();
    final fix = sos.lastFix;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Container(
              color: AppColors.sos,
              padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconButton(
                    tooltip: 'Back to home (SOS stays on)',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                  const Spacer(),
                  const _LiveDot(),
                  const SizedBox(width: 8),
                  const Text('LIVE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                ]),
                const SizedBox(height: 12),
                const Text('SOS is active', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'Started ${formatTime(started)} · ${formatDuration(DateTime.now().difference(started))} ago'
                  '${switch (sos.sosTrigger) { 'shake' => ' · by shake', 'power' => ' · by power button', 'timer' => ' · check-in missed', _ => '' }}',
                  style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 15),
                ),
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(child: _HeaderStat(
                    label: 'Location',
                    value: fix == null ? 'Locating…' : '±${fix.accuracy.round()} m',
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: _HeaderStat(
                    label: 'Last sent',
                    value: sos.lastUploadAt == null ? (sos.sos == null ? 'Waiting' : 'Starting') : timeAgo(sos.lastUploadAt!),
                  )),
                ]),
              ]),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            sliver: SliverList.list(children: [
              if (sos.sosPending && sos.serverProblem != null) ...[
                Notice(
                  icon: Icons.cloud_off_outlined,
                  text: 'Server unreachable: alert sent by SMS with your last location. Retrying live tracking every 15 s.',
                ),
                const SizedBox(height: 16),
              ] else if (sos.sos != null && sos.serverProblem != null) ...[
                Notice(icon: Icons.sync_problem, text: 'Location updates are queued: ${sos.serverProblem}'),
                const SizedBox(height: 16),
              ],
              if (fix == null) ...[
                const Notice(icon: Icons.location_off_outlined,
                    text: 'No GPS fix yet. Step near a window or outside if you can. Contacts can still call you.'),
                const SizedBox(height: 16),
              ],
              _RecordingCard(sos: sos),
              const SizedBox(height: 16),
              const SectionLabel('Who has been alerted'),
              if (sos.deliveries.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(left: 4, bottom: 4),
                  child: Text('Sending results show here as each SMS goes out.',
                      style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.4)),
                )
              else
                Card(
                  child: Column(children: [
                    for (final (i, d) in sos.deliveries.indexed) ...[
                      if (i > 0) const Divider(indent: 72),
                      _DeliveryRow(d, onCall: () => sos.call(d.contact.phone, name: d.contact.name)),
                    ],
                  ]),
                ),
              if (contacts.any((c) => c.isSafeHerUser))
                const Padding(
                  padding: EdgeInsets.only(top: 8, left: 4),
                  child: Text('Contacts who use SafeHer also get a push notification.',
                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF128C4A)),
                onPressed: () async {
                  if (!await sos.shareOnWhatsApp() && context.mounted) {
                    showInfo(context, 'WhatsApp is not installed on this phone.');
                  }
                },
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Also send on WhatsApp'),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 4, bottom: 12),
                child: Text('Pick your contacts or a family group in WhatsApp, then tap send.',
                    style: TextStyle(color: AppColors.muted, fontSize: 13)),
              ),
              if (sos.sos != null) ...[
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: sos.sos!.shareUrl));
                    showInfo(context, 'Tracking link copied');
                  },
                  icon: const Icon(Icons.link),
                  label: const Text('Copy live tracking link'),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: sos.sirenOn ? Colors.white : AppColors.sosDeep,
                  backgroundColor: sos.sirenOn ? AppColors.sosDeep : null,
                  side: const BorderSide(color: AppColors.sosDeep),
                ),
                onPressed: () => sos.setSiren(!sos.sirenOn),
                icon: Icon(sos.sirenOn ? Icons.volume_off : Icons.campaign_outlined),
                label: Text(sos.sirenOn ? 'Stop siren' : 'Police siren + "Help!" voice'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.sosDeep),
                onPressed: () => sos.call(police.number, name: police.label),
                icon: const Icon(Icons.local_police_outlined),
                label: Text('Call ${police.label} · ${police.number}'),
              ),
              const SizedBox(height: 28),
              SizedBox(
                height: 60,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.safe,
                      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  onPressed: _ending ? null : _imSafe,
                  icon: _ending
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : const Icon(Icons.verified_user_outlined),
                  label: const Text("I'm safe now"),
                ),
              ),
              const SizedBox(height: 8),
              const Text('Ending the alert stops sharing your location.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 13)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _HeaderStat extends StatelessWidget {
  const _HeaderStat({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _DeliveryRow extends StatelessWidget {
  const _DeliveryRow(this.d, {required this.onCall});
  final LocalDelivery d;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final call = d.channel == 'call';
    final (icon, color, text) = switch (d.state) {
      SendState.sent when call => (Icons.call_made, AppColors.safe, d.detail ?? 'Called'),
      SendState.sending => (null, AppColors.muted, 'Sending SMS…'),
      SendState.sent => (Icons.check_circle, AppColors.safe, 'SMS sent'),
      SendState.failed => (Icons.error, AppColors.sos, 'SMS failed · ${d.detail ?? ''}'),
      SendState.skipped => (Icons.info, AppColors.warn, d.detail ?? 'Not sent'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(children: [
        Avatar(d.contact.initials),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.contact.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 2),
            Row(children: [
              if (icon == null)
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Flexible(child: Text(text, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w500))),
            ]),
          ]),
        ),
        IconButton.filledTonal(
          tooltip: 'Call ${d.contact.name}',
          onPressed: onCall,
          style: IconButton.styleFrom(backgroundColor: AppColors.safeTint, foregroundColor: AppColors.safe, minimumSize: const Size(48, 48)),
          icon: const Icon(Icons.call),
        ),
      ]),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .35, end: 1.0).animate(_c),
        child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
      );
}

class _SafeSheet extends StatefulWidget {
  const _SafeSheet();
  @override
  State<_SafeSheet> createState() => _SafeSheetState();
}

class _SafeSheetState extends State<_SafeSheet> {
  bool _tell = true;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('End SOS?', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Your live location will stop being shared.', style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _tell,
            onChanged: (v) => setState(() => _tell = v ?? true),
            title: const Text('Text my contacts that I\'m safe'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.safe),
            onPressed: () => Navigator.pop(context, _tell),
            child: const Text("Yes, I'm safe"),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Keep SOS on')),
        ]),
      ),
    );
  }
}

class _RecordingCard extends StatelessWidget {
  const _RecordingCard({required this.sos});
  final SosController sos;

  @override
  Widget build(BuildContext context) {
    final on = sos.recording;
    final text = on
        ? 'Recording sound · contacts get a link to listen after 10 s'
        : 'Sound is not being recorded';
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        leading: Icon(on ? Icons.mic : Icons.mic_off_outlined, color: on ? AppColors.sos : AppColors.muted),
        title: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        subtitle: const Text('Sent over the internet as it records, even with SafeHer closed. '
            'Kept on your phone as evidence. Quiet during phone calls (Android rule).',
            style: TextStyle(fontSize: 12)),
        trailing: TextButton(
          onPressed: () async {
            if (on) {
              await sos.stopRecording();
            } else {
              await sos.startRecording();
              if (!sos.recording && context.mounted) {
                showInfo(context, 'Allow the microphone in Profile & settings → Permissions & setup.');
              }
            }
          },
          child: Text(on ? 'Stop' : 'Record', style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}
