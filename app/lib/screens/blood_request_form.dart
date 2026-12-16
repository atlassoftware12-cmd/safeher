import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../data/places.dart';
import '../services/location.dart';
import '../state/blood.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/place_fields.dart';

/// Post a blood request. Everyone can see it, but not who posted it: her name and
/// the contact number go only to the donor she accepts.
class BloodRequestForm extends StatefulWidget {
  const BloodRequestForm({super.key});
  @override
  State<BloodRequestForm> createState() => _BloodRequestFormState();
}

class _BloodRequestFormState extends State<BloodRequestForm> {
  final _form = GlobalKey<FormState>();
  final _hospital = TextEditingController();
  final _note = TextEditingController();
  final _region = TextEditingController();
  late final _phone = TextEditingController(text: splitPhone(context.read<Session>().user?.phone ?? '', _country).$2);
  late final Country _country = context.read<Session>().country;
  late Country _dial = splitPhone(context.read<Session>().user?.phone ?? '', _country).$1;
  late District? _district = districtByName(context.read<Session>().user?.district);
  String? _group;
  int _units = 1;
  String _urgency = 'urgent';
  DateTime? _neededBy;
  bool _useLocation = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_hospital, _note, _region, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
      initialDate: _neededBy ?? now.add(const Duration(days: 7)),
      helpText: 'Blood needed by',
    );
    if (d != null) setState(() => _neededBy = d);
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (_group == null) {
      setState(() => _error = 'Choose the blood group needed');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final blood = context.read<BloodController>();
    try {
      final pos = _useLocation ? await LocationService.current(timeout: const Duration(seconds: 6)) : null;
      final d = _neededBy;
      await blood.create({
        'blood_group': _group,
        'units': _units,
        'hospital': _hospital.text.trim(),
        'district': _country.code == 'NP' ? _district?.name : _region.text.trim(),
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
        'urgency': _urgency,
        if (d != null) 'needed_by': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        'contact_phone': withDialCode(_phone.text, _dial),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reach = switch (_urgency) {
      'critical' => 'Every matching donor is notified, near or far.',
      'urgent' => 'Matching donors within about 100 km are notified.',
      _ => 'Matching donors within about 30 km are notified.',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Request blood')),
      body: Form(
        key: _form,
        autovalidateMode: AutovalidateMode.onUnfocus,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          const Notice(
            icon: Icons.lock_outline,
            text: 'Everyone can see this request, but not your name or number. '
                'Donors offer; you choose whom to accept, and only then you see each other\'s contact.',
          ),
          const SizedBox(height: 20),
          const SectionLabel('Blood group needed'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final b in bloodGroups)
              ChoiceChip(
                label: SizedBox(width: 34, child: Text(b, textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                selected: _group == b,
                selectedColor: AppColors.sosTint,
                onSelected: (_) => setState(() => _group = b),
              ),
          ]),
          if (_group != null) ...[
            const SizedBox(height: 8),
            Text('Donors who can give: ${donorsFor[_group]!.join(', ')}',
                style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          ],
          const SizedBox(height: 22),
          Row(children: [
            const Expanded(child: Text('Units (bags)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
            IconButton.outlined(
                tooltip: 'Fewer', onPressed: _units > 1 ? () => setState(() => _units--) : null, icon: const Icon(Icons.remove)),
            SizedBox(width: 44, child: Text('$_units', textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
            IconButton.outlined(
                tooltip: 'More', onPressed: _units < 10 ? () => setState(() => _units++) : null, icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 18),
          const SectionLabel('How urgent'),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'normal', label: Text('Planned')),
              ButtonSegment(value: 'urgent', label: Text('Urgent')),
              ButtonSegment(value: 'critical', label: Text('Critical')),
            ],
            selected: {_urgency},
            onSelectionChanged: (s) => setState(() => _urgency = s.first),
          ),
          const SizedBox(height: 6),
          Text(reach, style: TextStyle(color: _urgency == 'critical' ? AppColors.sosDeep : AppColors.muted, fontSize: 13)),
          const SizedBox(height: 18),
          TextFormField(
            controller: _hospital,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Hospital or blood bank', hintText: 'e.g. Koshi Hospital, Biratnagar'),
            validator: (v) => (v == null || v.trim().length < 2) ? 'Where should donors go?' : null,
          ),
          const SizedBox(height: 14),
          if (_country.code == 'NP')
            DistrictField(initial: _district, onChanged: (d) => _district = d)
          else
            TextFormField(
              controller: _region,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'City / region (optional)'),
            ),
          const SizedBox(height: 14),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: Text(_neededBy == null
                ? 'Needed by (optional)'
                : 'Needed by ${_neededBy!.day}/${_neededBy!.month}/${_neededBy!.year}'),
            subtitle: const Text('For planned needs, e.g. the doctor says this month. Otherwise open for 7 days.'),
            trailing: _neededBy == null
                ? const Icon(Icons.chevron_right)
                : IconButton(tooltip: 'Clear date', onPressed: () => setState(() => _neededBy = null), icon: const Icon(Icons.close)),
            onTap: _pickDate,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _note,
            maxLines: 3,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. Surgery tomorrow 8 am, ask at the blood bank counter',
              helperText: 'Don\'t write names or phone numbers here: everyone can read it.',
            ),
          ),
          const SizedBox(height: 10),
          PhoneField(
            controller: _phone,
            country: _dial,
            onCountry: (c) => setState(() => _dial = c),
            label: 'Contact number for donors',
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6, left: 4),
            child: Text('Shown only to donors you accept. Can be a relative at the hospital.',
                style: TextStyle(color: AppColors.muted, fontSize: 13)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _useLocation,
            onChanged: (v) => setState(() => _useLocation = v),
            title: const Text('Use my location to find nearby donors', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Others see only the distance, rounded to about 1 km. Turn off if you are not at the hospital.'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Notice(icon: Icons.error_outline, text: _error!, tone: Tone.danger),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.sos, minimumSize: const Size.fromHeight(56)),
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Icon(Icons.campaign),
            label: Text(_busy ? 'Posting…' : 'Post request'),
          ),
        ]),
      ),
    );
  }
}
