import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/sos_controller.dart';

/// Full-screen emergency siren: police-style wail plus a loud "Help! Help! Call the
/// police!" voice at full alarm volume (even on silent), and a flashing red / blue screen
/// to be seen in the dark. Closing the screen stops it, unless an SOS is active.
class SirenScreen extends StatefulWidget {
  const SirenScreen({super.key});
  @override
  State<SirenScreen> createState() => _SirenScreenState();
}

class _SirenScreenState extends State<SirenScreen> {
  late final SosController _sos = context.read<SosController>();
  late final Timer _flash = Timer.periodic(const Duration(milliseconds: 350), (_) => setState(() => _red = !_red));
  bool _red = true;

  @override
  void initState() {
    super.initState();
    _sos.setSiren(true);
    _flash;
  }

  @override
  void dispose() {
    _flash.cancel();
    if (!_sos.sosActive) _sos.setSiren(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bg = _red ? const Color(0xFFD0021B) : const Color(0xFF1046D6);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const Spacer(),
              const Icon(Icons.campaign, color: Colors.white, size: 96),
              const SizedBox(height: 16),
              const Text('HELP!', style: TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w900, letterSpacing: 4)),
              const SizedBox(height: 8),
              const Text('Siren is sounding', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 64,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black,
                      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  onPressed: () {
                    _sos.setSiren(false);
                    Navigator.pop(context);
                  },
                  child: const Text('Stop siren'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
