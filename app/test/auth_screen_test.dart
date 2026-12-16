import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:safeher/api/api.dart';
import 'package:safeher/screens/auth_screen.dart';
import 'package:safeher/state/session.dart';
import 'package:safeher/theme.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Widget app() => ChangeNotifierProvider(
        create: (_) => Session(Api()),
        child: MaterialApp(theme: buildTheme(), home: const AuthScreen()),
      );

  testWidgets('sign in validates before calling the server', (t) async {
    await t.pumpWidget(app());
    expect(find.text('Welcome back'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pump();
    expect(find.text('Enter your phone number'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });

  testWidgets('switches to registration with name and short-password check', (t) async {
    await t.pumpWidget(app());
    await t.ensureVisible(find.text('New to SafeHer? Create an account'));
    await t.tap(find.text('New to SafeHer? Create an account'));
    await t.pump();
    expect(find.text('Create your account'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextFormField, 'Password'), 'short');
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Create account'));
    await t.tap(find.widgetWithText(FilledButton, 'Create account'));
    await t.pump();
    expect(find.text('Enter your name'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
  });
}
