import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/native.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Check in when I get there": if she hasn't tapped "I'm safe" by the time she chose,
/// SOS goes to her contacts automatically (after a 30 s countdown she can cancel).
/// The timer runs in the Android background service, so closing the app doesn't stop it.
class CheckInScreen extends StatefulWidget {
  const CheckInScreen({super.key});
  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> with WidgetsBindingObserver {
  static const _choices = [15, 30, 45, 60, 90, 120];
  int _minutes = 30;
  DateTime? _due;
  bool _loaded = false, _busy = false;
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) {
    if (_due != null && mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Native.checkInChanged.addListener(_load);
    _load();
    _tick;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Native.checkInChanged.removeListener(_load);
    _tick.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final d = await Native.checkInDeadline();
    if (mounted) {
      setState(() {
        _due = d;
        _loaded = true;
      });
    }
  }

  Future<void> _run(Future<DateTime?> Function() action) async {
    setState(() => _busy = true);
    try {
      final d = await action();
      if (mounted) setState(() => _due = d);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasContacts = context.watch<Session>().contacts.isNotEmpty;
    final due = _due;
    final left = due?.difference(DateTime.now());

    return Scaffold(
      appBar: AppBar(title: const Text('Check-in timer')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
              const Text(
                'Walking home, in a taxi, or on a date? Set a time. If you haven\'t tapped "I\'m safe" by then, '
                'SafeHer texts your contacts your location and calls one of them, even if the app is closed.',
                style: TextStyle(color: AppColors.muted, fontSize: 15, height: 1.45),
              ),
              const SizedBox(height: 20),
              if (!hasContacts)
                const Notice(icon: Icons.person_add_alt, text: 'Add a trusted contact first, so the timer has someone to alert.')
              else if (due == null) ...[
                const SectionLabel('Check in within'),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final m in _choices)
                    ChoiceChip(
                      label: Text(m < 60 ? '$m min' : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}'),
                      selected: _minutes == m,
                      onSelected: (_) => setState(() => _minutes = m),
                    ),
                ]),
                const SizedBox(height: 24),
                SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _run(() => Native.startCheckIn(_minutes)),
                    icon: const Icon(Icons.timer_outlined),
                    label: Text('Start: check in by ${formatTime(DateTime.now().add(Duration(minutes: _minutes)))}'),
                  ),
                ),
              ] else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(children: [
                      const Text('Check in by', style: TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 4),
                      Text(formatTime(due), style: Theme.of(context).textTheme.headlineMedium),
                      const SizedBox(height: 8),
                      Text(
                        left!.isNegative ? 'Time is up: SOS countdown running' : '${formatDuration(left)} left',
                        style: TextStyle(
                            color: left.inMinutes < 5 ? AppColors.sos : AppColors.ink, fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.safe,
                        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                              await Native.stopCheckIn();
                              return null;
                            }),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: const Text("I'm safe"),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() {
                            final from = left.isNegative ? DateTime.now() : due;
                            final minutes = from.add(const Duration(minutes: 15)).difference(DateTime.now()).inMinutes + 1;
                            return Native.startCheckIn(minutes);
                          }),
                  icon: const Icon(Icons.more_time),
                  label: const Text('Add 15 minutes'),
                ),
              ],
              const SizedBox(height: 24),
              const Text(
                'You can also tap "I\'m safe" or "+15 min" on the SafeHer notification. When time runs out you get '
                'a 30-second countdown with Cancel before anything is sent.',
                style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.4),
              ),
            ]),
    );
  }
}
