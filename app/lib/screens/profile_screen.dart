import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../data/places.dart';
import '../services/native.dart';
import '../services/push.dart';
import '../state/prefs.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/place_fields.dart';
import 'permissions_screen.dart';
import 'recordings_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with WidgetsBindingObserver {
  bool? _allGranted;
  bool? _guardRunning;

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

  /// The service starts / stops a moment after a switch changes; then show its real state.
  Future<void> _toggle(Future<void> Function(bool) set, bool v) async {
    await set(v);
    await Future.delayed(const Duration(milliseconds: 900));
    _checkPerms();
  }

  Future<void> _checkPerms() async {
    var all = true;
    for (final p in [Permission.locationWhenInUse, Permission.sms, Permission.phone, Permission.notification, Permission.microphone]) {
      all = all && await p.isGranted;
    }
    final running = await Native.guardRunning();
    if (mounted) {
      setState(() {
        _allGranted = all;
        _guardRunning = running;
      });
    }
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
              subtitle: Text([
                user.phone,
                if (user.email != null) user.email!,
                '${countryByCode(user.country).flag} ${[if (user.district != null) user.district!, countryByCode(user.country).name].join(', ')}',
              ].join('\n')),
              isThreeLine: true,
              trailing: IconButton(
                tooltip: 'Edit profile',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _EditProfile()),
              ),
            ),
          ),
        const SizedBox(height: 24),
        const SectionLabel('Ways to send SOS'),
        Card(
          child: Column(children: [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              value: prefs.shakeEnabled,
              onChanged: (v) => _toggle(prefs.setShake, v),
              title: const Text('Shake the phone 5 times', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Works with SafeHer closed and the screen off. Uses some extra battery.'),
            ),
            const Divider(indent: 16),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              value: prefs.powerEnabled,
              onChanged: (v) => _toggle(prefs.setPower, v),
              title: const Text('Press the power button 4 times', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Quickly, within 3 seconds, even from the lock screen.'),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
          _guardRunning == null
              ? ''
              : _guardRunning!
                  ? 'Background protection is running (you will see a "SafeHer is ready" notification).'
                  : prefs.shakeEnabled || prefs.powerEnabled
                      ? 'Background protection is not running yet. Open "Permissions & setup" and allow everything.'
                      : 'Background protection is off.',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 24),
        const SectionLabel('After the SMS'),
        Card(
          child: Column(children: [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              value: prefs.autoCall,
              onChanged: prefs.setAutoCall,
              title: const Text('Call a contact automatically', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('The call starts by itself, no tap needed.'),
            ),
            if (prefs.autoCall && session.contacts.isNotEmpty) ...[
              const Divider(indent: 16),
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                title: const Text('Who to call', style: TextStyle(fontWeight: FontWeight.w600)),
                trailing: DropdownButton<String>(
                  value: context.read<SosController>().autoCallContact?.id,
                  underline: const SizedBox.shrink(),
                  onChanged: (id) => prefs.setAutoCallContact(id),
                  items: [
                    for (final c in session.contacts) DropdownMenuItem(value: c.id, child: Text(c.name)),
                  ],
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 24),
        const SectionLabel('Siren'),
        Card(
          child: SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            value: prefs.autoSiren,
            onChanged: prefs.setAutoSiren,
            title: const Text('Sound the siren automatically with SOS', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Police siren and a loud "Help! Help!" voice, even on silent. Leave off if '
                'staying hidden could be safer; you can always start it from the SOS screen.'),
          ),
        ),
        const SizedBox(height: 24),
        const SectionLabel('Audio recording'),
        Card(
          child: Column(children: [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              value: prefs.recordAudio,
              onChanged: prefs.setRecordAudio,
              title: const Text('Record sound during SOS', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Up to 15 minutes. After 10 s your contacts get an SMS link to listen, then a new clip every minute; '
                  'the server deletes it when you tap I\'m safe. Your phone keeps a copy.'),
            ),
            const Divider(indent: 16),
            ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('My recordings', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Play, save to Downloads, or delete'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecordingsScreen())),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        const SectionLabel('Permissions'),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            leading: Icon(_allGranted == true ? Icons.verified_user : Icons.gpp_maybe_outlined,
                color: _allGranted == true ? AppColors.safe : AppColors.sos),
            title: const Text('Permissions & setup', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(_allGranted == true
                ? 'Everything SOS needs is allowed'
                : 'Some permissions are missing: SOS may open the messaging app or dialer instead of sending by itself'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const PermissionsScreen()));
              _checkPerms();
            },
          ),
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
        const SizedBox(height: 16),
        const Center(
          child: Text('SafeHer ${Config.appVersion}', style: TextStyle(color: AppColors.muted, fontSize: 12)),
        ),
      ]),
    );
  }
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
  late Country _country = countryByCode(context.read<Session>().user?.country);
  late District? _district = districtByName(context.read<Session>().user?.district);
  late final _region = TextEditingController(
      text: context.read<Session>().user?.country == 'NP' ? '' : context.read<Session>().user?.district);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _region.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<Session>().updateProfile(
        fullName: _name.text.trim(),
        email: _email.text.trim(),
        country: _country.code,
        district: _country.code == 'NP' ? _district?.name : _region.text.trim(),
      );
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
        child: SingleChildScrollView(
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
              const SizedBox(height: 14),
              CountryField(initial: _country, onChanged: (c) => setState(() => _country = c ?? _country)),
              const SizedBox(height: 14),
              if (_country.code == 'NP')
                DistrictField(key: const ValueKey('np-district'), initial: _district, onChanged: (d) => _district = d)
              else
                TextFormField(
                  key: ValueKey('region-${_country.code}'),
                  controller: _region,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'State / province (optional)'),
                ),
              const SizedBox(height: 6),
              const Text('Sets the emergency numbers and the phone code SafeHer uses.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13)),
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
