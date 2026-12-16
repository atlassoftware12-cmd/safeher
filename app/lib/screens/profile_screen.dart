import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/push.dart';
import '../state/prefs.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with WidgetsBindingObserver {
  Map<String, bool> _perms = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPerms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _checkPerms(); // back from system settings
  }

  Future<void> _checkPerms() async {
    final loc = await Geolocator.checkPermission();
    final p = {
      'location': loc == LocationPermission.always || loc == LocationPermission.whileInUse,
      'sms': await Permission.sms.isGranted,
      'notifications': await Permission.notification.isGranted,
    };
    if (mounted) setState(() => _perms = p);
  }

  Future<void> _request(Permission p) async {
    final s = await p.request();
    if (s.isPermanentlyDenied) await openAppSettings();
    _checkPerms();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final prefs = context.watch<Prefs>();
    final user = session.user;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile & settings')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        if (user != null)
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              leading: Avatar(user.fullName.trim()[0].toUpperCase(), color: AppColors.ink, fg: Colors.white),
              title: Text(user.fullName, style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text([user.phone, if (user.email != null) user.email!].join('\n')),
              isThreeLine: user.email != null,
              trailing: IconButton(
                tooltip: 'Edit profile',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _EditProfile()),
              ),
            ),
          ),
        const SizedBox(height: 24),
        const SectionLabel('SOS'),
        Card(
          child: SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            value: prefs.shakeEnabled,
            onChanged: prefs.setShake,
            title: const Text('Shake to send SOS', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Shake the phone hard 3 times while SafeHer is open. You still get 5 seconds to cancel.'),
          ),
        ),
        const SizedBox(height: 24),
        const SectionLabel('Permissions SOS relies on'),
        Card(
          child: Column(children: [
            _PermRow('Location', 'Puts your position in alerts', _perms['location'],
                () => _request(Permission.locationWhenInUse)),
            const Divider(indent: 16),
            _PermRow('SMS', 'Texts contacts from your SIM, even without internet', _perms['sms'],
                () => _request(Permission.sms)),
            const Divider(indent: 16),
            _PermRow('Notifications', 'Shows alerts from people who trust you', _perms['notifications'],
                () => _request(Permission.notification)),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
          PushService.available
              ? 'Push alerts are set up on this phone.'
              : 'Push alerts are not set up in this build (no Firebase config). SOS uses SMS.',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 24),
        const SectionLabel('About'),
        Text('Server: ${Config.apiBaseUrl}', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        const SizedBox(height: 32),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.sos, side: const BorderSide(color: AppColors.sos)),
          onPressed: () async {
            if (context.read<SosController>().sosActive) {
              showInfo(context, 'End your SOS before signing out.');
              return;
            }
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Sign out?'),
                content: const Text('SOS will not work on this phone until you sign in again.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay signed in')),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: AppColors.sos),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            );
            if (ok == true && context.mounted) {
              Navigator.of(context).popUntil((r) => r.isFirst);
              await session.logout();
            }
          },
          child: const Text('Sign out'),
        ),
      ]),
    );
  }
}

class _PermRow extends StatelessWidget {
  const _PermRow(this.title, this.why, this.granted, this.onGrant);
  final String title, why;
  final bool? granted;
  final VoidCallback onGrant;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(why),
        trailing: granted == null
            ? null
            : granted!
                ? const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(Icons.check_circle, color: AppColors.safe),
                  )
                : TextButton(onPressed: onGrant, child: const Text('Allow', style: TextStyle(color: AppColors.sos, fontWeight: FontWeight.w700))),
      );
}

class _EditProfile extends StatefulWidget {
  const _EditProfile();
  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: context.read<Session>().user?.fullName);
  late final _email = TextEditingController(text: context.read<Session>().user?.email);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<Session>().updateProfile(fullName: _name.text.trim(), email: _email.text.trim());
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Edit profile', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 20),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Full name', helperText: 'Contacts see this name in your alerts'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter your name' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email (optional)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Notice(icon: Icons.error_outline, text: _error!, tone: Tone.danger),
              ],
              const SizedBox(height: 24),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
            ]),
          ),
        ),
      ),
    );
  }
}
