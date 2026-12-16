import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/places.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Emergency and support numbers for the user's country, searchable, with one tap to
/// call, plus map searches for the nearest police station, hospital and pharmacy.
class HelplinesScreen extends StatefulWidget {
  const HelplinesScreen({super.key});
  @override
  State<HelplinesScreen> createState() => _HelplinesScreenState();
}

class _HelplinesScreenState extends State<HelplinesScreen> {
  String _q = '';

  Future<void> _nearby(String what) async {
    // Last known position is instant; the maps app refines it.
    Position? p;
    try {
      p = await Geolocator.getLastKnownPosition();
    } catch (_) {}
    final geo = Uri.parse(p == null
        ? 'geo:0,0?q=${Uri.encodeComponent(what)}'
        : 'geo:${p.latitude},${p.longitude}?q=${Uri.encodeComponent(what)}');
    if (await canLaunchUrl(geo) && await launchUrl(geo)) return;
    await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(what)}'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final sos = context.read<SosController>();
    final country = session.country;
    final q = _q.trim().toLowerCase();
    final lines = helplinesFor(country.code)
        .where((h) => q.isEmpty || h.name.toLowerCase().contains(q) || h.number.startsWith(q))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Helplines')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        Row(children: [
          Text(country.flag, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              [if (session.user?.district != null) session.user!.district!, country.name].join(', '),
              style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(labelText: 'Search helplines', hintText: 'women, ambulance, 11…', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(children: [
            for (final (i, h) in lines.indexed) ...[
              if (i > 0) const Divider(indent: 16, height: 1),
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                title: Text(h.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: h.note == null ? null : Text(h.note!),
                trailing: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.sosDeep, minimumSize: const Size(0, 44)),
                  onPressed: () => sos.call(h.number, name: h.name),
                  icon: const Icon(Icons.call, size: 18),
                  label: Text(h.number),
                ),
              ),
            ],
            if (lines.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No helpline matches', style: TextStyle(color: AppColors.muted)),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        const SectionLabel('Find the nearest'),
        Card(
          child: Column(children: [
            for (final (i, (label, icon, query)) in const [
              ('Police station', Icons.local_police_outlined, 'police station'),
              ('Hospital', Icons.local_hospital_outlined, 'hospital'),
              ('Pharmacy', Icons.medication_outlined, 'pharmacy'),
            ].indexed) ...[
              if (i > 0) const Divider(indent: 16, height: 1),
              ListTile(
                leading: Icon(icon, color: AppColors.sosDeep),
                title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Opens Maps near where you are'),
                trailing: const Icon(Icons.open_in_new, size: 20),
                onTap: () => _nearby(query),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 16),
        const Text(
          'Living somewhere else? Change your country in Profile → Edit profile to see its numbers.',
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      ]),
    );
  }
}
