import 'package:material_ui/material_ui.dart';

import '../data/places.dart';
import '../theme.dart';

/// A text field that shows matching suggestions while typing ("m" → Morang,
/// Makwanpur, Mahottari…). The typed text must end up matching one suggestion.
class _TypeAhead<T extends Object> extends StatefulWidget {
  const _TypeAhead({
    super.key,
    required this.label,
    required this.search,
    required this.display,
    required this.tileTitle,
    required this.onChanged,
    this.initial,
    this.tileSubtitle,
    this.leading,
    this.helper,
    this.required = true,
    this.missingMessage,
  });

  final String label;
  final List<T> Function(String) search;
  final String Function(T) display;
  final String Function(T) tileTitle;
  final String? Function(T)? tileSubtitle;
  final Widget Function(T)? leading;
  final ValueChanged<T?> onChanged;
  final T? initial;
  final String? helper, missingMessage;
  final bool required;

  @override
  State<_TypeAhead<T>> createState() => _TypeAheadState<T>();
}

class _TypeAheadState<T extends Object> extends State<_TypeAhead<T>> {
  late final _text = TextEditingController(text: widget.initial == null ? '' : widget.display(widget.initial as T));
  final _focus = FocusNode();
  T? _value;

  @override
  void initState() {
    super.initState();
    _value = widget.initial;
    _focus.addListener(() {
      // Leaving the field: accept the typed text when it is an exact or single match.
      if (!_focus.hasFocus) _resolve(pickFirst: true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  T? _exact(String t) {
    final q = t.trim().toLowerCase();
    if (q.isEmpty) return null;
    for (final o in widget.search(t)) {
      if (widget.display(o).toLowerCase() == q) return o;
    }
    return null;
  }

  void _resolve({bool pickFirst = false}) {
    var v = _exact(_text.text);
    if (v == null && pickFirst && _text.text.trim().isNotEmpty) {
      final hits = widget.search(_text.text);
      if (hits.length == 1) v = hits.first;
    }
    if (v != null && _text.text != widget.display(v)) _text.text = widget.display(v);
    if (v != _value) {
      _value = v;
      widget.onChanged(v);
    }
  }

  void _select(T v) {
    _text.text = widget.display(v);
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _value = v;
    widget.onChanged(v);
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<T>(
      textEditingController: _text,
      focusNode: _focus,
      displayStringForOption: widget.display,
      optionsBuilder: (v) => v.text.trim().isEmpty ? const [] : widget.search(v.text).take(40),
      onSelected: _select,
      fieldViewBuilder: (context, controller, focus, onSubmit) => TextFormField(
        controller: controller,
        focusNode: focus,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helper,
          prefixIcon: _value != null && widget.leading != null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
                  child: Center(widthFactor: 1, child: widget.leading!(_value as T)),
                )
              : const Icon(Icons.search),
          prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    _resolve();
                    focus.requestFocus();
                  },
                ),
        ),
        onChanged: (_) => setState(_resolve),
        onFieldSubmitted: (_) {
          final hits = widget.search(controller.text);
          if (hits.isNotEmpty && _exact(controller.text) == null) {
            _select(hits.first);
          } else {
            onSubmit();
          }
        },
        validator: (t) {
          final empty = (t ?? '').trim().isEmpty;
          if (empty) return widget.required ? (widget.missingMessage ?? 'Choose one from the list') : null;
          return _exact(t!) == null ? 'Pick one of the suggestions' : null;
        },
      ),
      optionsViewBuilder: (context, onSelected, options) {
        final list = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 280, maxWidth: MediaQuery.sizeOf(context).width - 48),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 6),
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final o = list[i];
                  final highlighted = AutocompleteHighlightedOption.of(context) == i;
                  final sub = widget.tileSubtitle?.call(o);
                  return ListTile(
                    dense: true,
                    tileColor: highlighted ? AppColors.sosTint : null,
                    leading: widget.leading?.call(o),
                    title: _Highlight(widget.tileTitle(o), _text.text),
                    subtitle: sub == null ? null : Text(sub),
                    onTap: () => onSelected(o),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Bolds the part of [text] that matches what was typed.
class _Highlight extends StatelessWidget {
  const _Highlight(this.text, this.query);
  final String text, query;

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final i = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    if (i < 0) return Text(text);
    return Text.rich(TextSpan(children: [
      TextSpan(text: text.substring(0, i)),
      TextSpan(text: text.substring(i, i + q.length), style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.sosDeep)),
      TextSpan(text: text.substring(i + q.length)),
    ]));
  }
}

class CountryField extends StatelessWidget {
  const CountryField({super.key, required this.initial, required this.onChanged});
  final Country? initial;
  final ValueChanged<Country?> onChanged;

  @override
  Widget build(BuildContext context) => _TypeAhead<Country>(
        label: 'Country',
        initial: initial,
        search: searchCountries,
        display: (c) => c.name,
        tileTitle: (c) => c.name,
        tileSubtitle: (c) => c.dialText,
        leading: (c) => Text(c.flag, style: const TextStyle(fontSize: 22, height: 1)),
        onChanged: onChanged,
        missingMessage: 'Choose your country',
      );
}

class DistrictField extends StatelessWidget {
  const DistrictField({super.key, required this.initial, required this.onChanged, this.required = false});
  final District? initial;
  final ValueChanged<District?> onChanged;
  final bool required;

  @override
  Widget build(BuildContext context) => _TypeAhead<District>(
        label: required ? 'District' : 'District (optional)',
        helper: 'Type the first letters, e.g. "mo" for Morang',
        initial: initial,
        search: searchDistricts,
        display: (d) => d.name,
        tileTitle: (d) => d.name,
        tileSubtitle: (d) => '${d.province} Province',
        onChanged: onChanged,
        required: required,
        missingMessage: 'Choose your district',
      );
}

/// Full-screen country search, used by the dialling-code button of [PhoneField].
Future<Country?> pickCountry(BuildContext context, {Country? current}) => showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CountrySheet(current: current),
    );

class _CountrySheet extends StatefulWidget {
  const _CountrySheet({this.current});
  final Country? current;
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final hits = searchCountries(_q);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .85,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Search country or code', hintText: 'Nepal, NP or 977', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: hits.isEmpty
                ? const Center(child: Text('No country matches', style: TextStyle(color: AppColors.muted)))
                : ListView.builder(
                    itemCount: hits.length,
                    itemBuilder: (_, i) {
                      final c = hits[i];
                      return ListTile(
                        leading: Text(c.flag, style: const TextStyle(fontSize: 24)),
                        title: _Highlight(c.name, _q.startsWith('+') || RegExp(r'^\d').hasMatch(_q) ? '' : _q),
                        trailing: Text(c.dialText, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
                        selected: c == widget.current,
                        onTap: () => Navigator.pop(context, c),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Phone number with a tappable country-code prefix (🇳🇵 +977). Read the full number
/// with [withDialCode] on the controller's text and [country].
class PhoneField extends StatelessWidget {
  const PhoneField({
    super.key,
    required this.controller,
    required this.country,
    required this.onCountry,
    this.label = 'Phone number',
    this.textInputAction = TextInputAction.next,
    this.missingMessage = 'Enter a phone number',
    this.autofillHints = const [AutofillHints.telephoneNumberNational],
  });
  final TextEditingController controller;
  final Country country;
  final ValueChanged<Country> onCountry;
  final String label;
  final TextInputAction textInputAction;
  final String missingMessage;

  /// On the sign-in form this is the account name ("username"), so Android's password
  /// manager saves and fills the number together with the password.
  final Iterable<String> autofillHints;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.phone,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      decoration: InputDecoration(
        labelText: label,
        hintText: country.code == 'NP' ? '98XXXXXXXX' : 'Number without ${country.dialText}',
        prefixIcon: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () async {
            final c = await pickCountry(context, current: country);
            if (c != null) onCountry(c);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(country.flag, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 6),
              Text(country.dialText, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.ink)),
              const Icon(Icons.arrow_drop_down, color: AppColors.muted),
            ]),
          ),
        ),
      ),
      validator: (v) => (v == null || v.replaceAll(RegExp(r'\D'), '').length < 6) ? missingMessage : null,
    );
  }
}
