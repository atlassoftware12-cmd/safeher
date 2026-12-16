import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../config.dart';
import '../data/places.dart';
import '../services/location.dart';
import '../state/session.dart';
import '../state/sos_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/place_fields.dart';

class ContactsScreen extends StatelessWidget {
  const ContactsScreen({super.key});

  void _edit(BuildContext context, [Contact? c]) => showModalBottomSheet(
        context: context, isScrollControlled: true, builder: (_) => ContactForm(contact: c));

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final contacts = session.contacts;
    final full = contacts.length >= Config.maxContacts;

    return Scaffold(
      appBar: AppBar(title: const Text('Trusted contacts')),
      floatingActionButton: contacts.isEmpty || full
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.ink, foregroundColor: Colors.white,
              onPressed: () => _edit(context),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add contact'),
            ),
      body: RefreshIndicator(
        onRefresh: () => session.loadContacts().catchError((e) {
          if (context.mounted) showError(context, e);
        }),
        child: !session.contactsLoaded
            ? const Center(child: CircularProgressIndicator())
            : contacts.isEmpty
                ? ListView(padding: const EdgeInsets.all(24), children: [
                    const SizedBox(height: 40),
                    Container(
                      width: 72, height: 72, alignment: Alignment.center,
                      decoration: BoxDecoration(color: AppColors.sosTint, borderRadius: BorderRadius.circular(22)),
                      child: const Icon(Icons.people_outline, size: 36, color: AppColors.sosDeep),
                    ),
                    const SizedBox(height: 20),
                    Text('Who should we alert?', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Text(
                      'Add up to ${Config.maxContacts} people you trust. When you press SOS they get an SMS with your live location.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, height: 1.45),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(onPressed: () => _edit(context), icon: const Icon(Icons.person_add_alt), label: const Text('Add your first contact')),
                  ])
                : ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 100), children: [
                    Text('${contacts.length} of ${Config.maxContacts}. They are alerted in this order on SOS.',
                        style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                    const SizedBox(height: 12),
                    Card(
                      child: Column(children: [
                        for (final (i, c) in contacts.indexed) ...[
                          if (i > 0) const Divider(indent: 72),
                          _ContactTile(c, onEdit: () => _edit(context, c)),
                        ],
                      ]),
                    ),
                    if (full) ...[
                      const SizedBox(height: 12),
                      const Notice(icon: Icons.info_outline, text: 'You have the maximum of ${Config.maxContacts} contacts. Remove one to add another.'),
                    ],
                  ]),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile(this.c, {required this.onEdit});
  final Contact c;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(children: [
          Avatar(c.initials),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text([if (c.relation != null) c.relation!, c.phone].join(' · '),
                  style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              if (c.isSafeHerUser) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: AppColors.safeTint, borderRadius: BorderRadius.circular(6)),
                  child: const Text('On SafeHer · gets push alerts',
                      style: TextStyle(color: AppColors.safe, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ],
            ]),
          ),
          IconButton(
            tooltip: 'Call ${c.name}',
            icon: const Icon(Icons.call_outlined, color: AppColors.safe),
            onPressed: () => context.read<SosController>().call(c.phone),
          ),
        ]),
      ),
    );
  }
}

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, this.contact});
  final Contact? contact;
  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.contact?.name);
  // A saved number (+9779841…) is split into its country code and the rest.
  late final (Country, String) _split = widget.contact == null
      ? (context.read<Session>().country, '')
      : splitPhone(widget.contact!.phone, context.read<Session>().country);
  late Country _dial = _split.$1;
  late final _phone = TextEditingController(text: _split.$2);
  late final _relation = TextEditingController(text: widget.contact?.relation);
  bool _busy = false;
  String? _error;

  static const _relations = ['Mother', 'Father', 'Sister', 'Brother', 'Partner', 'Friend'];

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<Session>().saveContact(
            id: widget.contact?.id, name: _name.text.trim(), phone: withDialCode(_phone.text, _dial), relation: _relation.text.trim());
      if (mounted) Navigator.pop(context);
      // Ask now, while calm, so permission dialogs never appear in an emergency.
      if (!await Permission.sms.isGranted) await Permission.sms.request();
      await LocationService.ensureAccess();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final c = widget.contact!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${c.name}?'),
        content: const Text('They will no longer be alerted when you press SOS.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.sos),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Remove ${c.name.split(' ').first}'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<Session>().deleteContact(c.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.contact != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Form(
            key: _form,
            autovalidateMode: AutovalidateMode.onUnfocus,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(editing ? 'Edit contact' : 'Add trusted contact', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 20),
              TextFormField(
                controller: _name,
                autofocus: !editing,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
              ),
              const SizedBox(height: 14),
              PhoneField(controller: _phone, country: _dial, onCountry: (c) => setState(() => _dial = c)),
              const SizedBox(height: 14),
              TextFormField(
                controller: _relation,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Relationship (optional)'),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in _relations)
                  ChoiceChip(
                    label: Text(r),
                    selected: _relation.text == r,
                    onSelected: (_) => setState(() => _relation.text = r),
                  ),
              ]),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Notice(icon: Icons.error_outline, text: _error!, tone: Tone.danger),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : Text(editing ? 'Save changes' : 'Add contact'),
              ),
              if (editing) ...[
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.sos, minimumSize: const Size.fromHeight(48)),
                  onPressed: _busy ? null : _delete,
                  child: const Text('Remove contact'),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
