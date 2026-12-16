import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/session.dart';
import '../theme.dart';

class TipsScreen extends StatelessWidget {
  const TipsScreen({super.key});

  static const _sections = <(String, IconData, List<String>)>[
    ('Before you go out', Icons.route_outlined, [
      'Tell someone where you are going and when you expect to be back. Use "Share live location" for the trip.',
      'Keep your phone charged and carry a small power bank on long days.',
      'Save your trusted contacts in SafeHer and check they know they are on your list.',
      'Know the emergency numbers: {police}. All helplines are under Home → Helplines.',
    ]),
    ('On the street', Icons.directions_walk, [
      'Walk confidently on well-lit, busy roads. Avoid shortcuts through empty areas at night.',
      'Keep one ear free of headphones so you can hear what is around you.',
      'If you feel followed, cross the street, change pace, or walk into a shop or busy place.',
      'Trust your instincts. Leaving a situation that feels wrong is always the right call.',
    ]),
    ('Taxis and public transport', Icons.local_taxi_outlined, [
      'Check the vehicle number and driver before getting in, and send it to someone you trust.',
      'Sit in the back seat and keep your bag with you.',
      'Share your live location for the ride and end it once you arrive.',
      'On buses, sit near the driver or other women, and get off at a busy stop if you are uneasy.',
    ]),
    ('If something happens', Icons.emergency_outlined, [
      'Tap SOS. Your contacts get your location by SMS even without mobile data.',
      'Move towards people and light. Shout clearly: "Call the police!" so others act.',
      'Call {police} as soon as it is safe to talk.',
      'Afterwards, write down what happened, times, and descriptions while you remember them.',
    ]),
    ('Online safety', Icons.lock_outline, [
      'Do not share your live location publicly on social media; share it only with people you trust.',
      'Meet people you know only online in public places, and tell a friend first.',
      'Use a screen lock and do not share your SafeHer password.',
    ]),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.read<Session>().police;
    final police = '${p.label} ${p.number}';
    return Scaffold(
      appBar: AppBar(title: const Text('Safety tips')),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        itemCount: _sections.length,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final (title, icon, tips) = _sections[i];
          return Card(
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: i == 0,
                tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                leading: Container(
                  width: 40, height: 40,
                  decoration: BoxDecoration(color: AppColors.sosTint, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: AppColors.sosDeep, size: 22),
                ),
                title: Text(title, style: Theme.of(context).textTheme.titleMedium),
                children: [
                  for (final t in tips)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 8, right: 12),
                          child: SizedBox(width: 6, height: 6, child: DecoratedBox(
                              decoration: BoxDecoration(color: AppColors.sos, shape: BoxShape.circle))),
                        ),
                        Expanded(child: Text(t.replaceAll('{police}', police), style: Theme.of(context).textTheme.bodyLarge)),
                      ]),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
