import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/native.dart';
import '../theme.dart';

/// Set up a fake incoming call: a polite excuse to leave an uncomfortable situation.
class FakeCallSetupScreen extends StatefulWidget {
  const FakeCallSetupScreen({super.key});
  @override
  State<FakeCallSetupScreen> createState() => _FakeCallSetupScreenState();
}

class _FakeCallSetupScreenState extends State<FakeCallSetupScreen> {
  final _name = TextEditingController(text: 'Mom');
  int _delay = 10;
  Timer? _timer;
  DateTime? _at;

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _schedule() {
    final name = _name.text.trim().isEmpty ? 'Mom' : _name.text.trim();
    _timer?.cancel();
    if (_delay == 0) {
      _ring(name);
      return;
    }
    setState(() => _at = DateTime.now().add(Duration(seconds: _delay)));
    _timer = Timer(Duration(seconds: _delay), () => _ring(name));
  }

  Future<void> _ring(String name) async {
    if (!mounted) return;
    setState(() => _at = null);
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: true,
      pageBuilder: (_, _, _) => FakeCallScreen(caller: name),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fake call')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        const Text(
          'Your phone rings with a call from the name you choose, with your real ringtone. '
          'Answer it and talk, and you have a reason to leave.',
          style: TextStyle(color: AppColors.muted, fontSize: 15, height: 1.45),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Caller name'),
        ),
        const SizedBox(height: 20),
        Text('Ring', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (s, label) in const [(0, 'Now'), (10, 'In 10 s'), (30, 'In 30 s'), (60, 'In 1 min'), (300, 'In 5 min')])
            ChoiceChip(label: Text(label), selected: _delay == s, onSelected: (_) => setState(() => _delay = s)),
        ]),
        const SizedBox(height: 24),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.safe),
            onPressed: _schedule,
            icon: const Icon(Icons.phone_callback_outlined),
            label: Text(_at == null ? 'Start fake call' : 'Restart timer'),
          ),
        ),
        if (_at != null) ...[
          const SizedBox(height: 16),
          Text(
            'Ringing at ${TimeOfDay.fromDateTime(_at!).format(context)}. You can lock the phone: '
            'keep SafeHer open (not swiped away) until it rings.',
            style: const TextStyle(color: AppColors.muted, fontSize: 13, height: 1.4),
          ),
          TextButton(
            onPressed: () {
              _timer?.cancel();
              setState(() => _at = null);
            },
            child: const Text('Cancel fake call'),
          ),
        ],
      ]),
    );
  }
}

/// The ringing / in-call screen.
class FakeCallScreen extends StatefulWidget {
  const FakeCallScreen({super.key, required this.caller});
  final String caller;
  @override
  State<FakeCallScreen> createState() => _FakeCallScreenState();
}

class _FakeCallScreenState extends State<FakeCallScreen> {
  DateTime? _answeredAt;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    Native.showOverLock(true);
    Native.fakeRing(true);
  }

  @override
  void dispose() {
    _tick?.cancel();
    Native.fakeRing(false);
    Native.showOverLock(false);
    super.dispose();
  }

  void _answer() {
    Native.fakeRing(false);
    HapticFeedback.mediumImpact();
    setState(() => _answeredAt = DateTime.now());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  Widget build(BuildContext context) {
    final answered = _answeredAt != null;
    final d = answered ? DateTime.now().difference(_answeredAt!) : Duration.zero;
    final time = '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: const Color(0xFF15171C),
          body: SafeArea(
            child: Column(children: [
              const SizedBox(height: 72),
              CircleAvatar(
                radius: 48,
                backgroundColor: const Color(0xFF2C3038),
                child: Text(widget.caller.characters.first.toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w500)),
              ),
              const SizedBox(height: 20),
              Text(widget.caller, style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w400)),
              const SizedBox(height: 8),
              Text(answered ? time : 'Mobile · incoming call',
                  style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 16)),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(48, 0, 48, 56),
                child: answered
                    ? Center(child: _RoundButton(color: const Color(0xFFE5484D), icon: Icons.call_end, label: 'End',
                        onTap: () => Navigator.pop(context)))
                    : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        _RoundButton(color: const Color(0xFFE5484D), icon: Icons.call_end, label: 'Decline',
                            onTap: () => Navigator.pop(context)),
                        _RoundButton(color: const Color(0xFF30A46C), icon: Icons.call, label: 'Answer', onTap: _answer),
                      ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.color, required this.icon, required this.label, required this.onTap});
  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 72, height: 72, child: Icon(icon, color: Colors.white, size: 32)),
          ),
        ),
        const SizedBox(height: 10),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
      ]);
}
