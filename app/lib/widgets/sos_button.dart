import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The one button that matters. Large target, slow calm pulse so it reads as "ready"
/// rather than "alarm"; disabled look when SOS can't be sent yet.
class SosButton extends StatefulWidget {
  const SosButton({super.key, required this.onPressed, this.enabled = true, this.size = 220});
  final VoidCallback onPressed;
  final bool enabled;
  final double size;

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  bool _down = false;

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(SosButton old) {
    super.didUpdateWidget(old);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduce = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (widget.enabled && !reduce) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final color = widget.enabled ? AppColors.sos : const Color(0xFFC9BFC2);
    return Semantics(
      button: true,
      label: 'Send SOS alert',
      enabled: widget.enabled,
      child: SizedBox(
        width: s * 1.32, height: s * 1.32,
        child: Stack(alignment: Alignment.center, children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, _) => CustomPaint(size: Size.square(s * 1.32), painter: _Rings(_pulse.value, color, widget.enabled)),
          ),
          GestureDetector(
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onPressed,
            child: AnimatedScale(
              scale: _down ? .95 : 1,
              duration: const Duration(milliseconds: 120),
              child: Container(
                width: s, height: s,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-.25, -.35), radius: .9,
                    colors: widget.enabled ? [const Color(0xFFE3284A), AppColors.sos, AppColors.sosDeep] : [color, color, color],
                  ),
                  boxShadow: widget.enabled
                      ? [BoxShadow(color: AppColors.sos.withValues(alpha: .35), blurRadius: 32, offset: const Offset(0, 14))]
                      : null,
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('SOS', style: TextStyle(color: Colors.white, fontSize: s * .24, fontWeight: FontWeight.w800, letterSpacing: 2)),
                  const SizedBox(height: 2),
                  Text(widget.enabled ? 'Tap for help' : 'Set up first',
                      style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 14, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Rings extends CustomPainter {
  _Rings(this.t, this.color, this.active);
  final double t;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final base = size.width / 1.32 / 2;
    canvas.drawCircle(c, base * 1.13, Paint()..color = color.withValues(alpha: .10));
    if (!active) return;
    for (var i = 0; i < 2; i++) {
      final p = (t + i * .5) % 1.0;
      final r = base + (size.width / 2 - base) * p;
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: .22 * (1 - p) * (1 - p)));
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.t != t || old.active != active || old.color != color;
}
