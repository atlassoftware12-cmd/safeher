import '../api/models.dart';
import 'countries_gen.dart';

class Country {
  final String name, code;
  final int dial;
  const Country(this.name, this.code, this.dial);

  /// Flag emoji from the two-letter code (regional indicator letters).
  String get flag => String.fromCharCodes(code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 65));
  String get dialText => '+$dial';

  @override
  bool operator ==(Object other) => other is Country && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

class District {
  final String name, province;
  const District(this.name, this.province);
}

class Helpline {
  final String name, number;
  final String? note;
  const Helpline(this.name, this.number, [this.note]);
}

final List<Country> countries = [for (final (n, c, d) in kCountries) Country(n, c, d)];
final Map<String, Country> _byCode = {for (final c in countries) c.code: c};
final Country nepal = _byCode['NP']!;

/// "Morang, Nepal" for the SOS text when GPS has no fix; null when no district is set.
String? homeArea(User? user) {
  final d = user?.district;
  if (d == null || d.isEmpty) return null;
  final c = countryByCode(user?.country);
  return c.code == 'NP' ? '$d district, ${c.name}' : '$d, ${c.name}';
}

Country countryByCode(String? code) => _byCode[(code ?? '').toUpperCase()] ?? nepal;

/// Nepal's 77 districts and their provinces (after the 2015 constitution: Nawalparasi
/// and Rukum were each split in two).
const nepalDistricts = <District>[
  // Koshi
  District('Bhojpur', 'Koshi'), District('Dhankuta', 'Koshi'), District('Ilam', 'Koshi'),
  District('Jhapa', 'Koshi'), District('Khotang', 'Koshi'), District('Morang', 'Koshi'),
  District('Okhaldhunga', 'Koshi'), District('Panchthar', 'Koshi'), District('Sankhuwasabha', 'Koshi'),
  District('Solukhumbu', 'Koshi'), District('Sunsari', 'Koshi'), District('Taplejung', 'Koshi'),
  District('Terhathum', 'Koshi'), District('Udayapur', 'Koshi'),
  // Madhesh
  District('Bara', 'Madhesh'), District('Dhanusha', 'Madhesh'), District('Mahottari', 'Madhesh'),
  District('Parsa', 'Madhesh'), District('Rautahat', 'Madhesh'), District('Saptari', 'Madhesh'),
  District('Sarlahi', 'Madhesh'), District('Siraha', 'Madhesh'),
  // Bagmati
  District('Bhaktapur', 'Bagmati'), District('Chitwan', 'Bagmati'), District('Dhading', 'Bagmati'),
  District('Dolakha', 'Bagmati'), District('Kathmandu', 'Bagmati'), District('Kavrepalanchok', 'Bagmati'),
  District('Lalitpur', 'Bagmati'), District('Makwanpur', 'Bagmati'), District('Nuwakot', 'Bagmati'),
  District('Ramechhap', 'Bagmati'), District('Rasuwa', 'Bagmati'), District('Sindhuli', 'Bagmati'),
  District('Sindhupalchok', 'Bagmati'),
  // Gandaki
  District('Baglung', 'Gandaki'), District('Gorkha', 'Gandaki'), District('Kaski', 'Gandaki'),
  District('Lamjung', 'Gandaki'), District('Manang', 'Gandaki'), District('Mustang', 'Gandaki'),
  District('Myagdi', 'Gandaki'), District('Nawalpur', 'Gandaki'), District('Parbat', 'Gandaki'),
  District('Syangja', 'Gandaki'), District('Tanahun', 'Gandaki'),
  // Lumbini
  District('Arghakhanchi', 'Lumbini'), District('Banke', 'Lumbini'), District('Bardiya', 'Lumbini'),
  District('Dang', 'Lumbini'), District('Gulmi', 'Lumbini'), District('Kapilvastu', 'Lumbini'),
  District('Palpa', 'Lumbini'), District('Parasi', 'Lumbini'), District('Pyuthan', 'Lumbini'),
  District('Rolpa', 'Lumbini'), District('Rukum East', 'Lumbini'), District('Rupandehi', 'Lumbini'),
  // Karnali
  District('Dailekh', 'Karnali'), District('Dolpa', 'Karnali'), District('Humla', 'Karnali'),
  District('Jajarkot', 'Karnali'), District('Jumla', 'Karnali'), District('Kalikot', 'Karnali'),
  District('Mugu', 'Karnali'), District('Rukum West', 'Karnali'), District('Salyan', 'Karnali'),
  District('Surkhet', 'Karnali'),
  // Sudurpashchim
  District('Achham', 'Sudurpashchim'), District('Baitadi', 'Sudurpashchim'), District('Bajhang', 'Sudurpashchim'),
  District('Bajura', 'Sudurpashchim'), District('Dadeldhura', 'Sudurpashchim'), District('Darchula', 'Sudurpashchim'),
  District('Doti', 'Sudurpashchim'), District('Kailali', 'Sudurpashchim'), District('Kanchanpur', 'Sudurpashchim'),
];

/// Other names people type for the same district.
const _districtAliases = {
  'Nawalpur': ['Nawalparasi East', 'Nawalparasi (Bardaghat Susta East)'],
  'Parasi': ['Nawalparasi West', 'Nawalparasi (Bardaghat Susta West)'],
  'Kavrepalanchok': ['Kavre', 'Kabhre'],
  'Sindhupalchok': ['Sindhupalchowk'],
  'Dhanusha': ['Dhanusa', 'Janakpur'],
  'Kapilvastu': ['Kapilbastu'],
  'Terhathum': ['Tehrathum'],
  'Tanahun': ['Tanahu'],
  'Kaski': ['Pokhara'],
  'Rupandehi': ['Butwal', 'Bhairahawa'],
  'Morang': ['Biratnagar'],
  'Chitwan': ['Bharatpur'],
  'Banke': ['Nepalgunj'],
  'Kailali': ['Dhangadhi'],
  'Sunsari': ['Itahari', 'Dharan'],
};

District? districtByName(String? name) {
  final n = (name ?? '').trim().toLowerCase();
  for (final d in nepalDistricts) {
    if (d.name.toLowerCase() == n) return d;
  }
  return null;
}

/// Rank for type-ahead: name starts with the text first, then a word in it starts
/// with the text, then it contains it. Null means no match.
int? _rank(String query, List<String> names) {
  int? best;
  for (final raw in names) {
    final s = raw.toLowerCase();
    final r = s.startsWith(query)
        ? 0
        : s.split(RegExp(r'[\s(),\-]+')).any((w) => w.startsWith(query))
            ? 1
            : s.contains(query)
                ? 2
                : null;
    if (r != null && (best == null || r < best)) best = r;
  }
  return best;
}

/// [names] are tried in order of importance: a hit on the main name beats a hit on an
/// alias, which beats a hit on the province, so "m" lists Morang before Madhesh's Bara.
List<T> _search<T>(String text, List<T> items, List<List<String>> Function(T) names, String Function(T) sortKey) {
  final q = text.trim().toLowerCase();
  if (q.isEmpty) return items;
  final hits = <(int, T)>[];
  for (final it in items) {
    int? best;
    for (final (tier, group) in names(it).indexed) {
      final r = _rank(q, group);
      if (r != null) {
        best = tier * 3 + r;
        break;
      }
    }
    if (best != null) hits.add((best, it));
  }
  hits.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : sortKey(a.$2).compareTo(sortKey(b.$2)));
  return [for (final h in hits) h.$2];
}

/// "n" gives Nepal, Netherlands, New Zealand…; "+977" or "977" gives Nepal; "np" too.
List<Country> searchCountries(String text) {
  final t = text.trim().replaceFirst('+', '');
  if (RegExp(r'^\d+$').hasMatch(t)) {
    final hits = countries.where((c) => '${c.dial}'.startsWith(t)).toList()
      ..sort((a, b) => '${a.dial}'.length != '${b.dial}'.length ? '${a.dial}'.length - '${b.dial}'.length : a.name.compareTo(b.name));
    return hits;
  }
  final res = _search<Country>(text, countries, (c) => [[c.name]], (c) => c.name);
  if (t.length == 2) {
    final exact = _byCode[t.toUpperCase()];
    if (exact != null) {
      res.remove(exact);
      res.insert(0, exact);
    }
  }
  return res;
}

/// "m" gives Mahottari, Makwanpur, Manang, Morang…; "koshi" gives its districts;
/// "biratnagar" gives Morang.
List<District> searchDistricts(String text) => _search<District>(
      text,
      nepalDistricts,
      (d) => [[d.name], [...?_districtAliases[d.name]], ['${d.province} province']],
      (d) => d.name,
    );

/// The number to call for police. Countries not listed use 112, which works on GSM
/// mobile networks in most of the world.
const _police = <String, String>{
  'NP': '100', 'IN': '112', 'BD': '999', 'PK': '15', 'LK': '119', 'BT': '113', 'MV': '119',
  'CN': '110', 'HK': '999', 'TW': '110', 'JP': '110', 'KR': '112', 'MY': '999', 'SG': '999',
  'TH': '191', 'ID': '110', 'PH': '911', 'VN': '113', 'AE': '999', 'SA': '911', 'QA': '999',
  'KW': '112', 'BH': '999', 'OM': '9999', 'IL': '100', 'EG': '122', 'ZA': '10111',
  'US': '911', 'CA': '911', 'MX': '911', 'AR': '911', 'BR': '190', 'GB': '999', 'AU': '000',
  'NZ': '111',
};

({String label, String number}) policeFor(String? countryCode) {
  final n = _police[(countryCode ?? 'NP').toUpperCase()];
  return n == null ? (label: 'Emergency', number: '112') : (label: 'Police', number: n);
}

/// Helplines shown on the Helplines screen. Nepal and India have the full set;
/// elsewhere the police / emergency number.
List<Helpline> helplinesFor(String? countryCode) {
  switch ((countryCode ?? 'NP').toUpperCase()) {
    case 'NP':
      return const [
        Helpline('Nepal Police', '100'),
        Helpline('Women helpline (National Women Commission)', '1145', 'Violence against women, 24 hours'),
        Helpline('Ambulance', '102'),
        Helpline('Fire brigade', '101'),
        Helpline('Child helpline', '1098'),
        Helpline('Tourist police', '1144'),
        Helpline('Traffic police', '103'),
      ];
    case 'IN':
      return const [
        Helpline('Emergency (police, fire, ambulance)', '112'),
        Helpline('Women helpline', '181'),
        Helpline('Women in distress (police)', '1091'),
        Helpline('Ambulance', '108'),
        Helpline('Child helpline', '1098'),
      ];
    default:
      final p = policeFor(countryCode);
      return [
        Helpline(p.label, p.number),
        if (p.number != '112') const Helpline('International emergency (GSM)', '112', 'Works on most mobile networks'),
      ];
  }
}

/// Phone number as the server expects it: kept as typed if it already has a country
/// code (+ or 00), otherwise the country's code is put in front (dropping a leading
/// trunk 0, as in 07700 900123 for the UK).
String withDialCode(String raw, Country c) {
  final t = raw.trim().replaceAll(RegExp(r'[\s\-().]'), '');
  if (t.startsWith('+')) return t;
  if (t.startsWith('00')) return '+${t.substring(2)}';
  final local = t.startsWith('0') ? t.substring(1) : t;
  // Typed with the code but without the +, e.g. 9779812345678
  if (local.startsWith('${c.dial}') && local.length > '${c.dial}'.length + 8) return '+$local';
  return '${c.dialText}$local';
}

/// Splits a stored E.164 number into its country and the rest, for editing.
(Country, String) splitPhone(String e164, Country fallback) {
  if (!e164.startsWith('+')) return (fallback, e164);
  final digits = e164.substring(1);
  if (digits.startsWith('${fallback.dial}')) return (fallback, digits.substring('${fallback.dial}'.length));
  for (var len = 4; len >= 1; len--) {
    if (digits.length <= len) continue;
    final code = int.tryParse(digits.substring(0, len));
    final match = countries.where((c) => c.dial == code).toList();
    if (match.isNotEmpty) {
      // Shared codes (+1, +7, +44…): the main country first.
      const main = {1: 'US', 7: 'RU', 44: 'GB', 61: 'AU', 39: 'IT', 47: 'NO', 358: 'FI', 590: 'GP', 262: 'RE', 212: 'MA'};
      final c = match.firstWhere((x) => x.code == main[code], orElse: () => match.first);
      return (c, digits.substring(len));
    }
  }
  return (fallback, e164);
}
