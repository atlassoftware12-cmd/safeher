import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/push.dart';
import '../services/shake.dart';
import '../state/prefs.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import 'contacts_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'map_screen.dart';
import 'sos_active_screen.dart';
import 'sos_flow.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  late final ShakeDetector _shake = ShakeDetector(() {
    if (mounted) startSosFlow(context, trigger: 'shake');
  });
  late final Prefs _prefs = context.read<Prefs>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefs.addListener(_syncShake);
    _syncShake();
    _resume();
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

  Future<void> _resume() async {
    final sos = context.read<SosController>();
    await sos.resume();
    if (mounted && sos.sosActive) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SosActiveScreen()));
    }
  }

  void _syncShake() => _prefs.shakeEnabled ? _shake.start() : _shake.stop();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Shake only listens while the app is open, to save battery.
    if (state == AppLifecycleState.resumed) {
      _syncShake();
    } else if (state == AppLifecycleState.paused) {
      _shake.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _prefs.removeListener(_syncShake);
    _shake.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        HomeScreen(onOpenTab: (i) => setState(() => _tab = i)),
        MapScreen(active: _tab == 1),
        const ContactsScreen(),
        HistoryScreen(active: _tab == 3),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Map'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Contacts'),
          NavigationDestination(icon: Icon(Icons.history), selectedIcon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}
