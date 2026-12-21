import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';


import '../config.dart';
import '../state/prefs.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/sos_button.dart';
import 'checkin_screen.dart';
import 'fake_call_screen.dart';
import 'helplines_screen.dart';
import 'profile_screen.dart';
import 'share_screen.dart';
import 'siren_screen.dart';
import 'sos_active_screen.dart';
import 'sos_flow.dart';
import 'tips_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onOpenTab});
  final void Function(int tab) onOpenTab;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final sos = context.watch<SosController>();
    final prefs = context.watch<Prefs>();
    final user = session.user;
    final contacts = session.contacts;
    final hasContacts = contacts.isNotEmpty;

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => session.loadContacts().catchError((_) {}),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 24), children: [
          Row(children: [
            const Wordmark(),
            const Spacer(),
            Semantics(
              button: true,
              label: 'Profile and settings',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Avatar(user == null ? '?' : user.fullName.trim()[0].toUpperCase(), size: 40,
                      color: AppColors.ink, fg: Colors.white),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 24),
          Text(user == null ? 'Hello' : 'Hi ${user.firstName}', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            sos.sosActive ? 'Your SOS is active.' : 'In an emergency, tap SOS. You get 5 seconds to cancel.',
            style: const TextStyle(color: AppColors.muted, fontSize: 15),
          ),
          const SizedBox(height: 16),
          if (sos.sosActive)
            Notice(
              icon: Icons.emergency_share, tone: Tone.danger,
              text: 'SOS active · contacts are following your location',
              action: 'Open',
              onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SosActiveScreen())),
            )
          else if (session.contactsLoaded && !hasContacts)
            Notice(
              icon: Icons.person_add_alt, tone: Tone.warn,
              text: 'Add at least one trusted contact so SOS has someone to alert.',
              action: 'Add', onAction: () => onOpenTab(2),
            )
          else if (sos.sharing)
            Notice(
              icon: Icons.share_location, tone: Tone.share,
              text: 'Sharing live location until ${formatTime(sos.share!.expiresAt!)}',
              action: 'Manage',
              onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShareScreen())),
            ),
          if (!sos.sosActive)
            ValueListenableBuilder<String?>(
              valueListenable: Config.updateAvailable,
              builder: (context, latest, _) => latest == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Notice(
                        icon: Icons.system_update, tone: Tone.share,
                        text: 'SafeHer $latest is ready. Your account and contacts stay.',
                        action: 'Update',
                        onAction: () => launchUrl(Uri.parse(Config.downloadPage), mode: LaunchMode.externalApplication),
                      ),
                    ),
            ),
          const SizedBox(height: 8),
          Center(
            child: SosButton(
              enabled: hasContacts || sos.sosActive,
              onPressed: () => startSosFlow(context, trigger: 'button'),
            ),
          ),
          Center(
            child: Text(
              hasContacts
                  ? _summary(contacts.length, prefs)
                  : 'No trusted contacts yet',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ),
          const SizedBox(height: 28),
          Row(children: [
            Expanded(child: _Action(
              icon: Icons.share_location, label: 'Share live\nlocation', color: AppColors.share, tint: AppColors.shareTint,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShareScreen())),
            )),
            const SizedBox(width: 12),
            Expanded(child: _Action(
              icon: Icons.call, label: 'Call a\ncontact', color: AppColors.safe, tint: AppColors.safeTint,
              onTap: () => showModalBottomSheet(context: context, builder: (_) => const _CallSheet()),
            )),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _Action(
              icon: Icons.local_police_outlined, label: 'Call\n${session.police.label} ${session.police.number}',
              color: AppColors.sosDeep, tint: AppColors.sosTint,
              onTap: () => sos.call(session.police.number, name: session.police.label),
            )),
            const SizedBox(width: 12),
            Expanded(child: _Action(
              icon: Icons.campaign_outlined, label: 'Loud\nsiren', color: AppColors.sos, tint: AppColors.sosTint,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SirenScreen())),
            )),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _Action(
              icon: Icons.timer_outlined, label: 'Check-in\ntimer', color: AppColors.share, tint: AppColors.shareTint,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckInScreen())),
            )),
            const SizedBox(width: 12),
            Expanded(child: _Action(
              icon: Icons.phone_callback_outlined, label: 'Fake\ncall', color: AppColors.ink, tint: AppColors.line,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FakeCallSetupScreen())),
            )),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _Action(
              icon: Icons.lightbulb_outline, label: 'Safety\ntips', color: AppColors.warn, tint: AppColors.warnTint,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TipsScreen())),
            )),
            const SizedBox(width: 12),
            Expanded(child: _Action(
              icon: Icons.support_agent, label: 'Helplines\n& nearby', color: AppColors.safe, tint: AppColors.safeTint,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelplinesScreen())),
            )),
          ]),
        ]),
      ),
    );
  }
}

/// e.g. "Alerts 2 contacts by SMS and a call · Shake ×5 or power ×4 works with the app closed"
String _summary(int n, Prefs prefs) {
  final b = StringBuffer('Alerts $n contact${n == 1 ? '' : 's'} by SMS${prefs.autoCall ? ' and a call' : ''}');
  final ways = [if (prefs.shakeEnabled) 'Shake ×5', if (prefs.powerEnabled) 'power ×4'];
  if (ways.isNotEmpty) b.write('\n${ways.join(' or ')} works with the app closed');
  return b.toString();
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.color, required this.tint, required this.onTap});
  final IconData icon;
  final String label;
  final Color color, tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: const BorderSide(color: AppColors.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: color),
            ),
            const SizedBox(height: 14),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, height: 1.3)),
          ]),
        ),
      ),
    );
  }
}

class _CallSheet extends StatelessWidget {
  const _CallSheet();
  @override
  Widget build(BuildContext context) {
    final contacts = context.read<Session>().contacts;
    final police = context.read<Session>().police;
    final sos = context.read<SosController>();
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Call someone', style: Theme.of(context).textTheme.titleLarge),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
          leading: Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: AppColors.sosTint, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.local_police_outlined, color: AppColors.sosDeep),
          ),
          title: Text('${police.label} (${police.number})', style: const TextStyle(fontWeight: FontWeight.w600)),
          trailing: const Icon(Icons.call, color: AppColors.sos),
          onTap: () {
            Navigator.pop(context);
            sos.call(police.number, name: police.label);
          },
        ),
        for (final c in contacts)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            leading: Avatar(c.initials),
            title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(c.relation ?? c.phone),
            trailing: const Icon(Icons.call, color: AppColors.safe),
            onTap: () {
              Navigator.pop(context);
              sos.call(c.phone, name: c.name);
            },
          ),
        const SizedBox(height: 12),
      ]),
    );
  }
}
