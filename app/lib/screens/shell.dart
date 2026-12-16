import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/native.dart';
import '../services/push.dart';
import '../state/blood.dart';
import '../state/guard_sync.dart';
import '../state/prefs.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import 'blood_screen.dart';
import 'contacts_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'map_screen.dart';
import 'permissions_screen.dart';
import 'sos_active_screen.dart';
import 'sos_flow.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  late final GuardSync _guard = GuardSync(context.read<Session>(), context.read<Prefs>(), context.read<SosController>());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _guard; // start syncing settings to the background service
    // Shake / power button are detected by the Android service, open or closed. When the
    // app is on screen it hands the trigger here, so the normal countdown screen runs.
    Native.listen(
      onTrigger: (kind) {
        if (mounted) startSosFlow(context, trigger: kind);
      },
      onNativeSos: _adoptNative,
    );
    _resume();
    Native.openTab.addListener(_openTabFromNotification);
    Native.takeOpenTab().then((t) {
      if (t != null) Native.openTab.value = t;
    });
    Native.bloodCheckNow();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !context.read<Prefs>().setupDone) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PermissionsScreen(firstRun: true)));
      }
    });
    PushService.listen(
      onOpen: (url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      onForeground: (title, body, url) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.warning_amber_rounded, color: AppColors.sos, size: 36),
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () {
                  Navigator.pop(ctx);
                  launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                },
                child: const Text('See location'),
              ),
            ],
          ),
        );
      },
    );
  }

  static const _bloodTab = 2;

  void _openTabFromNotification() {
    if (Native.openTab.value == 'blood' && mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      setState(() => _tab = _bloodTab);
      context.read<BloodController>().load(quiet: true);
    }
    Native.openTab.value = null;
  }

  Future<void> _resume() async {
    final sos = context.read<SosController>();
    await sos.resume();
    if (!mounted) return;
    if (sos.sosActive) {
      _openSosScreen();
    } else {
      await _adoptNative();
    }
  }

  bool _sosScreenOpen = false;
  void _openSosScreen() {
    if (_sosScreenOpen) return;
    _sosScreenOpen = true;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SosActiveScreen()))
        .whenComplete(() => _sosScreenOpen = false);
  }

  /// An SOS sent by the service while the app was closed: show it and start live tracking.
  Future<void> _adoptNative() async {
    final sos = context.read<SosController>();
    final had = sos.sosActive;
    await sos.adoptNativeSos();
    if (mounted && sos.sosActive && !had) _openSosScreen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _guard.resync(); // a permission may have changed in system settings
      _adoptNative();
      Native.bloodCheckNow();
      if (_tab == _bloodTab) context.read<BloodController>().load(quiet: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Native.openTab.removeListener(_openTabFromNotification);
    _guard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pending = context.select<BloodController, int>((b) => b.pendingOffers);
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        HomeScreen(onOpenTab: (i) => setState(() => _tab = i)),
        MapScreen(active: _tab == 1),
        BloodScreen(active: _tab == _bloodTab),
        const ContactsScreen(),
        HistoryScreen(active: _tab == 4),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield), label: 'Home'),
          const NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Map'),
          NavigationDestination(
            icon: Badge(isLabelVisible: pending > 0, label: Text('$pending'), child: const Icon(Icons.bloodtype_outlined)),
            selectedIcon: Badge(isLabelVisible: pending > 0, label: Text('$pending'), child: const Icon(Icons.bloodtype)),
            label: 'Blood',
          ),
          const NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Contacts'),
          const NavigationDestination(icon: Icon(Icons.history), selectedIcon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}
