import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/places.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/place_fields.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _region = TextEditingController(); // state / region outside Nepal
  Country _country = nepal; // where she lives
  Country _dial = nepal; // her phone number's code (follows the country unless changed)
  bool _dialChosen = false;
  District? _district;
  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _password, _region]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final s = context.read<Session>();
    try {
      final phone = withDialCode(_phone.text, _dial);
      if (_register) {
        await s.register(_name.text.trim(), phone, _password.text, _email.text.trim(),
            country: _country.code,
            district: _country.code == 'NP' ? _district?.name : _region.text.trim());
      } else {
        await s.login(phone, _password.text);
      }
      // Signed in: let Android's password manager (Google Password Manager) offer to save
      // the number and password, so it can fill them in next time, also on a new phone.
      TextInput.finishAutofillContext(shouldSave: true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                  child: Form(
                  key: _form,
                  autovalidateMode: AutovalidateMode.onUnfocus,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Align(alignment: Alignment.centerLeft, child: Wordmark(size: 26)),
                    const SizedBox(height: 36),
                    Text(_register ? 'Create your account' : 'Welcome back', style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    Text(
                      _register
                          ? 'Your phone number lets trusted contacts who use SafeHer get your alerts instantly.'
                          : 'Sign in with the phone number you registered with.',
                      style: const TextStyle(color: AppColors.muted, fontSize: 15, height: 1.45),
                    ),
                    const SizedBox(height: 28),
                    if (_register) ...[
                      TextFormField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        decoration: const InputDecoration(labelText: 'Full name'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter your name' : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_register) ...[
                      CountryField(
                        initial: _country,
                        onChanged: (c) => setState(() {
                          if (c == null) return;
                          _country = c;
                          if (!_dialChosen) _dial = c;
                        }),
                      ),
                      const SizedBox(height: 14),
                      if (_country.code == 'NP')
                        DistrictField(key: const ValueKey('np-district'), initial: _district, onChanged: (d) => _district = d)
                      else
                        TextFormField(
                          key: ValueKey('region-${_country.code}'),
                          controller: _region,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(labelText: 'State / province (optional)'),
                        ),
                      const SizedBox(height: 14),
                    ],
                    PhoneField(
                      controller: _phone,
                      missingMessage: 'Enter your phone number',
                      autofillHints: const [AutofillHints.username, AutofillHints.telephoneNumberNational],
                      country: _dial,
                      onCountry: (c) => setState(() {
                        _dial = c;
                        _dialChosen = true;
                      }),
                    ),
                    if (_register) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Email (optional)'),
                        validator: (v) => (v != null && v.isNotEmpty && !RegExp(r'^\S+@\S+\.\S+$').hasMatch(v)) ? 'Check this email address' : null,
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _password,
                      obscureText: !_showPassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: 'Password',
                        helperText: _register ? 'At least 8 characters' : null,
                        suffixIcon: IconButton(
                          tooltip: _showPassword ? 'Hide password' : 'Show password',
                          icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                          onPressed: () => setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty)
                          ? 'Enter your password'
                          : (_register && v.length < 8 ? 'Use at least 8 characters' : null),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Notice(icon: Icons.error_outline, text: _error!, tone: Tone.danger),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                          : Text(_register ? 'Create account' : 'Sign in'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() {
                        _register = !_register;
                        _error = null;
                      }),
                      child: Text(_register ? 'I already have an account' : 'New to SafeHer? Create an account'),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
