import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../theme.dart';

/// Brand mark: a shield drawn in code, so there is no stock artwork to license.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22, this.light = false});
  final double size;
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      ShieldMark(size: size * 1.15, color: light ? Colors.white : AppColors.sos),
      SizedBox(width: size * .35),
      Text.rich(TextSpan(children: [
        TextSpan(text: 'Safe', style: TextStyle(fontWeight: FontWeight.w800, color: light ? Colors.white : AppColors.ink)),
        TextSpan(text: 'Her', style: TextStyle(fontWeight: FontWeight.w800, color: light ? Colors.white : AppColors.sos)),
      ]), style: TextStyle(fontSize: size, letterSpacing: -.3)),
    ]);
  }
}

class ShieldMark extends StatelessWidget {
  const ShieldMark({super.key, required this.size, required this.color});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size * .86, size), painter: _ShieldPainter(color));
}

class _ShieldPainter extends CustomPainter {
  _ShieldPainter(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final shield = Path()
      ..moveTo(w * .5, 0)
      ..lineTo(w, h * .16)
      ..lineTo(w, h * .48)
      ..cubicTo(w, h * .76, w * .76, h * .92, w * .5, h)
      ..cubicTo(w * .24, h * .92, 0, h * .76, 0, h * .48)
      ..lineTo(0, h * .16)
      ..close();
    c.drawPath(shield, Paint()..color = color);
    final tick = Path()
      ..moveTo(w * .28, h * .5)
      ..lineTo(w * .45, h * .66)
      ..lineTo(w * .74, h * .36);
    c.drawPath(tick, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .11
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_ShieldPainter old) => old.color != color;
}

class Avatar extends StatelessWidget {
  const Avatar(this.initials, {super.key, this.size = 44, this.color = AppColors.sosTint, this.fg = AppColors.sosDeep});
  final String initials;
  final double size;
  final Color color, fg;
  @override
  Widget build(BuildContext context) => Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * .32)),
        child: Text(initials, style: TextStyle(fontWeight: FontWeight.w700, color: fg, fontSize: size * .36)),
      );
}

/// Inline notice: what's wrong and what to do about it.
class Notice extends StatelessWidget {
  const Notice({super.key, required this.icon, required this.text, this.tone = Tone.warn, this.action, this.onAction});
  final IconData icon;
  final String text;
  final Tone tone;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      Tone.warn => (AppColors.warnTint, AppColors.warn),
      Tone.danger => (AppColors.sosTint, AppColors.sosDeep),
      Tone.ok => (AppColors.safeTint, AppColors.safe),
      Tone.share => (AppColors.shareTint, AppColors.share),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius)),
      child: Row(children: [
        Icon(icon, color: fg, size: 22),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w500, height: 1.35))),
        if (action != null)
          TextButton(onPressed: onAction, style: TextButton.styleFrom(foregroundColor: fg),
              child: Text(action!, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]),
    );
  }
}

enum Tone { warn, danger, ok, share }

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .8, color: AppColors.muted)),
      );
}

void showError(BuildContext context, Object e) {
  final msg = e is ApiException ? e.message : 'Something went wrong. Please try again.';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return formatDate(t);
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

String formatDate(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}, ${formatTime(t)}';

String formatDuration(Duration d) {
  if (d.inMinutes < 1) return '${d.inSeconds}s';
  if (d.inHours < 1) return '${d.inMinutes} min';
  return '${d.inHours} h ${d.inMinutes % 60} min';
}
