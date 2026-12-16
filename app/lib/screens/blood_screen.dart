import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../state/blood.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'blood_request_form.dart';

/// Blood requests anyone can see, without who asked. Donors offer; the person who
/// asked accepts, and only then do the two see each other's name and phone.
class BloodScreen extends StatefulWidget {
  const BloodScreen({super.key, required this.active});
  final bool active;
  @override
  State<BloodScreen> createState() => _BloodScreenState();
}

class _BloodScreenState extends State<BloodScreen> {
  int _view = 0; // 0 requests, 1 mine, 2 my offers
  bool _onlyMine = false; // only requests she can donate to

  late final BloodController _blood;

  @override
  void initState() {
    super.initState();
    _blood = context.read<BloodController>(); // also needed in dispose, when context can't be used
    if (widget.active) WidgetsBinding.instance.addPostFrameCallback((_) => _blood.setVisible(true));
  }

  @override
  void didUpdateWidget(BloodScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _blood.setVisible(widget.active);
  }

  @override
  void dispose() {
    _blood.setVisible(false); // stop the 1-minute refresh
    super.dispose();
  }

  Future<void> _newRequest() async {
    final created = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const BloodRequestForm()));
    if (created == true && mounted) setState(() => _view = 1);
  }

  @override
  Widget build(BuildContext context) {
    final blood = context.watch<BloodController>();
    final user = context.watch<Session>().user;
    final feed = blood.sorted(_onlyMine ? blood.feed.where((r) => r.canDonate).toList() : blood.feed);
    final lists = [feed, blood.mine, blood.offered];
    final list = lists[_view];

    return Scaffold(
      appBar: AppBar(title: const Text('Blood'), actions: [
        IconButton(tooltip: 'Refresh', onPressed: blood.loading ? null : () => blood.load(), icon: const Icon(Icons.refresh)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.sos,
        foregroundColor: Colors.white,
        onPressed: _newRequest,
        icon: const Icon(Icons.bloodtype),
        label: const Text('Request blood'),
      ),
      body: RefreshIndicator(
        onRefresh: () => blood.load(),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 100), children: [
          if (user != null) _DonorCard(user: user),
          const SizedBox(height: 14),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 0, label: Text('Requests${blood.loaded ? ' (${blood.feed.length})' : ''}')),
              ButtonSegment(
                value: 1,
                label: Badge(
                  isLabelVisible: blood.pendingOffers > 0,
                  label: Text('${blood.pendingOffers}'),
                  child: const Padding(padding: EdgeInsets.only(right: 6), child: Text('Mine')),
                ),
              ),
              const ButtonSegment(value: 2, label: Text('My offers')),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
          if (_view == 0) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('All'), selected: !_onlyMine, onSelected: (_) => setState(() => _onlyMine = false)),
              ChoiceChip(
                label: Text(user?.bloodGroup == null ? 'I can donate' : 'I can donate (${user!.bloodGroup})'),
                selected: _onlyMine,
                onSelected: (_) => setState(() => _onlyMine = true),
              ),
            ]),
          ],
          const SizedBox(height: 12),
          if (blood.error != null && !blood.loaded)
            Notice(icon: Icons.cloud_off, text: blood.error!, tone: Tone.danger)
          else if (!blood.loaded)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else if (list.isEmpty)
            _Empty(view: _view, onlyMine: _onlyMine, onNew: _newRequest)
          else
            for (final r in list) ...[
              RequestCard(request: r, showOffers: _view == 1),
              const SizedBox(height: 12),
            ],
        ]),
      ),
    );
  }
}

class _DonorCard extends StatelessWidget {
  const _DonorCard({required this.user});
  final User user;

  Future<void> _pickGroup(BuildContext context) async {
    final g = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Your blood group', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Shown to nobody. Used to tell you which requests you can help with.',
                style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 16),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final b in bloodGroups)
                ChoiceChip(
                  label: Text(b, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  selected: user.bloodGroup == b,
                  onSelected: (_) => Navigator.pop(context, b),
                ),
            ]),
          ]),
        ),
      ),
    );
    if (g == null || !context.mounted) return;
    await _save(context, group: g, donor: true);
  }

  Future<void> _save(BuildContext context, {String? group, required bool donor}) async {
    try {
      await context.read<Session>().updateBlood(group: group, donor: donor);
      if (context.mounted) context.read<BloodController>().load(quiet: true);
    } on ApiException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = user.bloodGroup;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            BloodBadge(g ?? '?', size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g == null ? 'Add your blood group' : 'Your blood group: $g',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text(g == null ? 'So you can see who you can help' : 'Can give to ${_recipients(g)}',
                    style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              ]),
            ),
            TextButton(onPressed: () => _pickGroup(context), child: Text(g == null ? 'Add' : 'Change')),
          ]),
          if (g != null)
            SwitchListTile(
              contentPadding: const EdgeInsets.only(right: 8),
              value: user.bloodDonor,
              onChanged: (v) => _save(context, group: g, donor: v),
              title: const Text('Notify me when someone needs my blood', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Within 30 km, urgent within 100 km, critical from anywhere. '
                  'Your name and number stay hidden until you offer and they accept.'),
            ),
        ]),
      ),
    );
  }

  static String _recipients(String g) =>
      bloodGroups.where((r) => donorsFor[r]!.contains(g)).join(', ');
}

class _Empty extends StatelessWidget {
  const _Empty({required this.view, required this.onlyMine, required this.onNew});
  final int view;
  final bool onlyMine;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final (icon, title, text) = switch (view) {
      0 => (
          Icons.volunteer_activism_outlined,
          onlyMine ? 'No one needs your blood group right now' : 'No open blood requests',
          'New requests appear here, most urgent first. Turn on notifications above to hear about them.'
        ),
      1 => (Icons.bloodtype_outlined, 'You have no requests', 'Need blood for yourself or someone in hospital? Post a request; your name and number stay private.'),
      _ => (Icons.favorite_border, 'No offers yet', 'When you offer to donate, it shows here with the contact once they accept.'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 32, 12, 12),
      child: Column(children: [
        Icon(icon, size: 48, color: AppColors.muted),
        const SizedBox(height: 12),
        Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
        if (view == 1) ...[
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: onNew, icon: const Icon(Icons.add), label: const Text('Request blood')),
        ],
      ]),
    );
  }
}

/// Blood group in a red drop-like badge.
class BloodBadge extends StatelessWidget {
  const BloodBadge(this.group, {super.key, this.size = 54});
  final String group;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.sos, borderRadius: BorderRadius.circular(size * .32)),
        child: Text(group,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * (group.length > 2 ? .3 : .36))),
      );
}

class UrgencyChip extends StatelessWidget {
  const UrgencyChip(this.urgency, {super.key});
  final String urgency;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = switch (urgency) {
      'critical' => ('CRITICAL', Colors.white, AppColors.sos),
      'urgent' => ('Urgent', AppColors.warn, AppColors.warnTint),
      _ => ('Planned', AppColors.muted, AppColors.line),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: .3)),
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _day(DateTime d) => '${d.day} ${_months[d.month - 1]}';

class RequestCard extends StatefulWidget {
  const RequestCard({super.key, required this.request, this.showOffers = false});
  final BloodRequest request;
  final bool showOffers;
  @override
  State<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<RequestCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmOffer(BloodController blood) async {
    final r = widget.request;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.volunteer_activism, color: AppColors.sos, size: 36),
        title: Text('Offer to donate ${r.bloodGroup}?'),
        content: const Text(
            'They will see only your blood group. If they accept, you both see each other\'s name and phone number '
            'so you can arrange the donation.\n\nOnly offer if you are well, over 18, and have not donated in the last 3 months.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Offer to donate')),
        ],
      ),
    );
    if (ok == true) await _run(() => blood.offer(r));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final blood = context.read<BloodController>();
    final user = context.read<Session>().user;
    final km = blood.distanceKm(r);
    final where = [
      if (r.district != null) r.district!,
      if (km != null) km < 1 ? 'under 1 km' : '${km.toStringAsFixed(km < 10 ? 1 : 0)} km away',
      timeAgo(r.createdAt),
    ].join(' · ');

    return Card(
      shape: r.urgency == 'critical' && r.open
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.sos, width: 1.5))
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            BloodBadge(r.bloodGroup),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  UrgencyChip(r.urgency),
                  const SizedBox(width: 8),
                  Text('${r.units} unit${r.units == 1 ? '' : 's'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (!r.open) ...[
                    const Spacer(),
                    Text(r.status == 'fulfilled' ? 'Got blood ✓' : 'Cancelled',
                        style: TextStyle(color: r.status == 'fulfilled' ? AppColors.safe : AppColors.muted, fontWeight: FontWeight.w700)),
                  ],
                ]),
                const SizedBox(height: 6),
                Text(r.hospital, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text(where, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                if (r.neededBy != null) ...[
                  const SizedBox(height: 4),
                  Text('Needed by ${_day(r.neededBy!)}',
                      style: const TextStyle(color: AppColors.sosDeep, fontWeight: FontWeight.w600, fontSize: 13)),
                ],
              ]),
            ),
          ]),
          if (r.note != null) ...[
            const SizedBox(height: 10),
            Text(r.note!, style: Theme.of(context).textTheme.bodyMedium),
          ],
          const SizedBox(height: 10),
          if (r.mine)
            _MineFooter(request: r, showOffers: widget.showOffers, busy: _busy, run: _run)
          else
            _DonorFooter(
              request: r,
              userGroup: user?.bloodGroup,
              busy: _busy,
              onOffer: () => _confirmOffer(blood),
              onWithdraw: () => _run(() => blood.withdraw(r)),
            ),
        ]),
      ),
    );
  }
}

class _DonorFooter extends StatelessWidget {
  const _DonorFooter({required this.request, required this.userGroup, required this.busy, required this.onOffer, required this.onWithdraw});
  final BloodRequest request;
  final String? userGroup;
  final bool busy;
  final VoidCallback onOffer, onWithdraw;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final offers = r.offers == 0 ? 'No donor yet' : '${r.offers} donor${r.offers == 1 ? '' : 's'} offered';
    if (r.myOffer == 'accepted' && r.contactPhone != null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.safeTint, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('They accepted your offer', style: TextStyle(color: AppColors.safe, fontWeight: FontWeight.w700)),
              Text('Contact ${r.contactName}: ${r.contactPhone}'),
            ]),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.safe, minimumSize: const Size(0, 44)),
            onPressed: () => launchUrl(Uri(scheme: 'tel', path: r.contactPhone)),
            icon: const Icon(Icons.call, size: 18),
            label: const Text('Call'),
          ),
        ]),
      );
    }
    if (r.myOffer == 'pending') {
      return Row(children: [
        const Icon(Icons.hourglass_top, size: 18, color: AppColors.warn),
        const SizedBox(width: 6),
        const Expanded(child: Text('You offered · waiting for them to accept', style: TextStyle(fontWeight: FontWeight.w600))),
        TextButton(onPressed: busy ? null : onWithdraw, child: const Text('Withdraw')),
      ]);
    }
    if (r.myOffer == 'declined') {
      return const Text('They found another donor. Thank you for offering.', style: TextStyle(color: AppColors.muted));
    }
    if (!r.open) return Text(offers, style: const TextStyle(color: AppColors.muted));
    return Row(children: [
      Expanded(
        child: Text(
          r.canDonate
              ? offers
              : userGroup == null
                  ? 'Add your blood group above to offer'
                  : '$userGroup can\'t be given to ${r.bloodGroup} · $offers',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      ),
      if (r.canDonate)
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.sos, minimumSize: const Size(0, 44)),
          onPressed: busy ? null : onOffer,
          icon: const Icon(Icons.volunteer_activism, size: 18),
          label: const Text('I can donate'),
        ),
    ]);
  }
}

class _MineFooter extends StatelessWidget {
  const _MineFooter({required this.request, required this.showOffers, required this.busy, required this.run});
  final BloodRequest request;
  final bool showOffers, busy;
  final Future<void> Function(Future<void> Function()) run;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final blood = context.read<BloodController>();
    final offers = r.offerList;
    if (!showOffers) {
      return Text(
        r.offers == 0 ? 'Your request · no donor yet' : 'Your request · ${r.offers} donor${r.offers == 1 ? '' : 's'} offered — see Mine',
        style: const TextStyle(color: AppColors.sosDeep, fontWeight: FontWeight.w600),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 8),
      if (offers.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(r.open ? 'No donor yet. Matching donors are being notified.' : 'No donors offered.',
              style: const TextStyle(color: AppColors.muted)),
        ),
      for (final o in offers)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            BloodBadge(o.donorGroup, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.status == 'accepted' ? o.donorName ?? 'Donor' : 'A ${o.donorGroup} donor',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  switch (o.status) {
                    'accepted' => o.donorPhone ?? '',
                    'declined' => 'Declined',
                    _ => 'Offered ${timeAgo(o.createdAt)} · name and number hidden until you accept',
                  },
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ]),
            ),
            if (o.status == 'accepted' && o.donorPhone != null)
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: AppColors.safe),
                tooltip: 'Call',
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: o.donorPhone)),
                icon: const Icon(Icons.call),
              )
            else if (o.status == 'pending' && r.open) ...[
              TextButton(onPressed: busy ? null : () => run(() => blood.decline(o)), child: const Text('Decline')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.safe, minimumSize: const Size(0, 40)),
                onPressed: busy ? null : () => run(() => blood.accept(o)),
                child: const Text('Accept'),
              ),
            ],
          ]),
        ),
      if (r.open) ...[
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: busy ? null : () => run(() => blood.close(r, fulfilled: false)),
              child: const Text('Cancel request'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.safe),
              onPressed: busy ? null : () => run(() => blood.close(r, fulfilled: true)),
              child: const Text('Got blood ✓'),
            ),
          ),
        ]),
      ],
    ]);
  }
}
