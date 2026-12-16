import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import 'sos_active_screen.dart';

bool _countdownOpen = false;

/// Tap (or shake) -> 5 s countdown that can be cancelled -> SOS is sent.
/// The countdown is what makes one-tap SOS safe from pocket taps and false shakes.
Future<void> startSosFlow(BuildContext context, {required String trigger}) async {
  final sos = context.read<SosController>();
  final nav = Navigator.of(context);
  if (sos.sosActive) {
    nav.push(MaterialPageRoute(builder: (_) => const SosActiveScreen()));
    return;
  }
  if (_countdownOpen) return;
  if (context.read<Session>().contacts.isEmpty) {
    await showModalBottomSheet(context: context, builder: (_) => const _NoContactsSheet());
    return;
  }
  _countdownOpen = true;
  final go = await nav.push<bool>(PageRouteBuilder(
    opaque: true,
    pageBuilder: (_, _, _) => CountdownScreen(trigger: trigger),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
  _countdownOpen = false;
  if (go == true) {
    unawaited(sos.triggerSos(trigger: trigger));
    nav.push(MaterialPageRoute(builder: (_) => const SosActiveScreen()));
  }
}

class CountdownScreen extends StatefulWidget {
  const CountdownScreen({super.key, required this.trigger});
  final String trigger;
  @override
  State<CountdownScreen> createState() => _CountdownScreenState();
}

class _CountdownScreenState extends State<CountdownScreen> with SingleTickerProviderStateMixin {
  late final _ctl = AnimationController(vsync: this, duration: const Duration(seconds: Config.sosCountdown))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) Navigator.of(context).pop(true);
    })
    ..forward();
  int _lastSecond = Config.sosCountdown;

  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
    _ctl.addListener(() {
      final left = (Config.sosCountdown * (1 - _ctl.value)).ceil();
      if (left != _lastSecond) {
        _lastSecond = left;
        HapticFeedback.heavyImpact();
      }
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.read<Session>().contacts.length;
    return Scaffold(
      backgroundColor: AppColors.sos,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(children: [
            Text(switch (widget.trigger) { 'shake' => 'Shake detected', 'power' => 'Power button pressed', _ => 'Sending SOS' },
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Text('Your location will be sent to $n trusted contact${n == 1 ? '' : 's'}.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 16)),
            const Spacer(),
            AnimatedBuilder(
              animation: _ctl,
              builder: (_, _) {
                final left = (Config.sosCountdown * (1 - _ctl.value)).ceil();
                return SizedBox(
                  width: 220, height: 220,
                  child: Stack(fit: StackFit.expand, children: [
                    CircularProgressIndicator(
                      value: 1 - _ctl.value, strokeWidth: 10, strokeCap: StrokeCap.round,
                      color: Colors.white, backgroundColor: Colors.white.withValues(alpha: .2),
                    ),
                    Center(
                      child: Semantics(
                        liveRegion: true,
                        label: 'Sending in $left seconds',
                        child: Text('$left', style: const TextStyle(color: Colors.white, fontSize: 96, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ]),
                );
              },
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 64,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.sosDeep,
                    textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
              child: const Text('Send now', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _NoContactsSheet extends StatelessWidget {
  const _NoContactsSheet();
  @override
  Widget build(BuildContext context) {
    final police = context.read<Session>().police;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add a trusted contact first', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('SOS needs at least one person to alert. Meanwhile you can call the police directly.',
              style: TextStyle(color: AppColors.muted, height: 1.45)),
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.sos),
            onPressed: () {
              Navigator.pop(context);
              context.read<SosController>().call(police.number, name: police.label);
            },
            icon: const Icon(Icons.local_police_outlined),
            label: Text('Call ${police.label} (${police.number})'),
          ),
        ]),
      ),
    );
  }
}
