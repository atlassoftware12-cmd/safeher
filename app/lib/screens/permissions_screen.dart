import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../state/prefs.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// One permission SOS relies on, and why.
class _Need {
  const _Need(this.permission, this.title, this.why, {this.icon = Icons.check, this.required = true, this.after});
  final Permission permission;
  final String title, why;
  final IconData icon;
  final bool required;
  /// Only askable once this one is granted (Android asks for "all the time" location second).
  final Permission? after;
}

const _needs = [
  _Need(Permission.locationWhenInUse, 'Location', 'Puts where you are in every SOS.', icon: Icons.location_on_outlined),
  _Need(Permission.locationAlways, 'Location all the time',
      'Lets shake / power-button SOS include your location while SafeHer is closed. Choose "Allow all the time".',
      icon: Icons.my_location, after: Permission.locationWhenInUse),
  _Need(Permission.sms, 'SMS', 'Texts your contacts directly from your SIM: no messaging app, no internet needed.',
      icon: Icons.sms_outlined),
  _Need(Permission.phone, 'Phone calls', 'Calls your chosen contact automatically after an SOS.', icon: Icons.call_outlined),
  _Need(Permission.microphone, 'Microphone',
      'Records the sound around you during an SOS, as evidence and so your contacts can hear what is happening.',
      icon: Icons.mic_none),
  _Need(Permission.notification, 'Notifications', 'Shows the SOS countdown (with Cancel) and alerts from people who trust you.',
      icon: Icons.notifications_outlined),
  _Need(Permission.ignoreBatteryOptimizations, 'Run in background',
      'Stops Android from closing SafeHer to save battery, so shake SOS keeps working.',
      icon: Icons.battery_charging_full_outlined),
  _Need(Permission.systemAlertWindow, 'Open over other apps',
      'After a closed-app SOS, opens SafeHer over the lock screen to start live tracking at once.',
      icon: Icons.open_in_new, required: false),
];

/// Asks for everything SOS needs in one go, at first launch (also reachable from settings),
/// so no permission box ever appears during an emergency.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, this.firstRun = false});
  final bool firstRun;
  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  Map<Permission, PermissionStatus> _status = {};
  bool _busy = false;
  bool _askedSms = false, _askedPhone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh(); // back from system settings
  }

  Future<void> _refresh() async {
    final m = {for (final n in _needs) n.permission: await n.permission.status};
    if (mounted) setState(() => _status = m);
  }

  bool _granted(Permission p) => _status[p]?.isGranted ?? false;

  Future<void> _ask(_Need n) async {
    if (n.after != null && !_granted(n.after!)) {
      await n.after!.request();
    }
    final s = await n.permission.request();
    if (n.permission == Permission.sms) _askedSms = true;
    if (n.permission == Permission.phone) _askedPhone = true;
    if (s.isPermanentlyDenied && n.permission != Permission.sms && n.permission != Permission.phone) {
      await openAppSettings();
    }
    await _refresh();
  }

  Future<void> _allowAll() async {
    setState(() => _busy = true);
    try {
      for (final n in _needs) {
        if (_granted(n.permission)) continue;
        await _ask(n);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _done() async {
    await context.read<Prefs>().setSetupDone();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<Prefs>();
    final missing = _needs.where((n) => n.required && _status.isNotEmpty && !_granted(n.permission)).toList();
    final blocked = (_askedSms && !_granted(Permission.sms)) || (_askedPhone && !_granted(Permission.phone));

    return PopScope(
      canPop: !widget.firstRun,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Set up SOS'),
          automaticallyImplyLeading: !widget.firstRun,
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          const Text(
            'Allow these now, while you are calm, so that in an emergency SafeHer can text and call for you '
            'without asking anything, even when the app is closed.',
            style: TextStyle(color: AppColors.muted, fontSize: 15, height: 1.45),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.sos),
              onPressed: _busy || (missing.isEmpty && _status.isNotEmpty) ? null : _allowAll,
              icon: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Icon(missing.isEmpty && _status.isNotEmpty ? Icons.check : Icons.verified_user_outlined),
              label: Text(missing.isEmpty && _status.isNotEmpty ? 'Everything needed is allowed' : 'Allow all'),
            ),
          ),
          if (blocked) ...[
            const SizedBox(height: 16),
            Notice(
              icon: Icons.lock_outline, tone: Tone.danger,
              text: 'Android blocked SMS or calls because SafeHer was installed from a file, not the Play Store. '
                  'Open App info, tap ⋮ (top right) → "Allow restricted settings", confirm, then come back and tap Allow again.',
              action: 'App info', onAction: openAppSettings,
            ),
          ],
          const SizedBox(height: 20),
          const SectionLabel('Permissions'),
          Card(
            child: Column(children: [
              for (final (i, n) in _needs.indexed) ...[
                if (i > 0) const Divider(indent: 56),
                _Tile(need: n, status: _status[n.permission], onAllow: () => _ask(n)),
              ],
            ]),
          ),
          const SizedBox(height: 24),
          const SectionLabel('Ways to send SOS'),
          Card(
            child: Column(children: [
              SwitchListTile(
                value: prefs.shakeEnabled,
                onChanged: prefs.setShake,
                title: const Text('Shake the phone 3 times', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Works with SafeHer closed and the screen off. Uses some extra battery.'),
              ),
              const Divider(indent: 16),
              SwitchListTile(
                value: prefs.powerEnabled,
                onChanged: prefs.setPower,
                title: const Text('Press the power button 4 times', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Quickly, within 3 seconds. Works from the lock screen, from your pocket.'),
              ),
              const Divider(indent: 16),
              SwitchListTile(
                value: prefs.recordAudio,
                onChanged: prefs.setRecordAudio,
                title: const Text('Record sound during SOS', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Up to 15 minutes, in one-minute clips your contacts can play.'),
              ),              const Divider(indent: 16),
              SwitchListTile(
                value: prefs.autoCall,
                onChanged: prefs.setAutoCall,
                title: const Text('Call a contact automatically', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Right after the SMS go out. Choose who in Profile & settings.'),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          const Text(
            'You always get 5 seconds to cancel. With SafeHer closed, the countdown shows as a notification '
            'and the phone vibrates every second.',
            style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 28),
          if (widget.firstRun)
            OutlinedButton(
              onPressed: _done,
              child: Text(missing.isEmpty ? 'Continue' : 'Continue without ${missing.length == 1 ? 'it' : 'them'}'),
            ),
        ]),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.need, required this.status, required this.onAllow});
  final _Need need;
  final PermissionStatus? status;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    final granted = status?.isGranted ?? false;
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      leading: Icon(need.icon, color: granted ? AppColors.safe : AppColors.muted),
      title: Text(need.required ? need.title : '${need.title} (optional)', style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(need.why),
      trailing: status == null
          ? null
          : granted
              ? const Padding(padding: EdgeInsets.only(right: 12), child: Icon(Icons.check_circle, color: AppColors.safe))
              : TextButton(
                  onPressed: onAllow,
                  child: const Text('Allow', style: TextStyle(color: AppColors.sos, fontWeight: FontWeight.w700)),
                ),
    );
  }
}
