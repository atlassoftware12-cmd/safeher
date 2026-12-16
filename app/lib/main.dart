import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'api/api.dart';
import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/shell.dart';
import 'services/push.dart';
import 'state/blood.dart';
import 'state/prefs.dart';
import 'state/session.dart';
import 'state/sos_controller.dart';
import 'theme.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await PushService.init();
  await Config.load();

  final api = Api()..warmUp();
  final session = Session(api);
  final prefs = Prefs();
  await prefs.load();
  session.restore();

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: session),
      ChangeNotifierProvider.value(value: prefs),
      ChangeNotifierProvider(create: (_) => SosController(api, session, prefs)),
      ChangeNotifierProvider(create: (_) => BloodController(api, session)),
    ],
    child: const SafeHerApp(),
  ));
}

class SafeHerApp extends StatelessWidget {
  const SafeHerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.select<Session, SessionStatus>((s) => s.status);
    return MaterialApp(
      title: 'SafeHer',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: switch (status) {
        SessionStatus.loading => const Scaffold(body: Center(child: Wordmark(size: 30))),
        SessionStatus.signedOut => const AuthScreen(),
        SessionStatus.signedIn => const Shell(),
      },
    );
  }
}
