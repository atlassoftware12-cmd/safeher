import 'package:flutter_test/flutter_test.dart';
import 'package:safeher/api/models.dart';
import 'package:safeher/data/places.dart';

void main() {
  List<String> d(String q) => searchDistricts(q).map((x) => x.name).toList();
  List<String> c(String q) => searchCountries(q).map((x) => x.name).toList();

  test('Nepal has 77 districts in 7 provinces', () {
    expect(nepalDistricts.length, 77);
    expect(nepalDistricts.map((x) => x.name).toSet().length, 77);
    expect(nepalDistricts.map((x) => x.province).toSet().length, 7);
  });

  test('typing "m" suggests the M districts first, alphabetically', () {
    expect(d('m').take(7), ['Mahottari', 'Makwanpur', 'Manang', 'Morang', 'Mugu', 'Mustang', 'Myagdi']);
    expect(d('mo').first, 'Morang');
    expect(d('MORANG'), ['Morang']);
  });

  test('districts found by city, old name or province', () {
    expect(d('biratnagar'), ['Morang']);
    expect(d('kavre'), ['Kavrepalanchok']);
    expect(d('nawalparasi'), containsAll(['Nawalpur', 'Parasi']));
    expect(d('karnali').length, 10);
    expect(d('rukum'), ['Rukum East', 'Rukum West']);
    expect(d('zz'), isEmpty);
  });

  test('typing "n" suggests Nepal, Netherlands… ; codes work too', () {
    final r = c('n');
    expect(r.take(5), containsAll(['Nepal', 'Netherlands']));
    expect(r.takeWhile((x) => x.startsWith('N')), containsAll(['New Zealand', 'Norway', 'Nigeria']));
    expect(c('nep').first, 'Nepal');
    expect(c('neth').first, 'Netherlands');
    expect(c('+977').first, 'Nepal');
    expect(c('NP').first, 'Nepal');
    expect(c('korea'), containsAll(['South Korea', 'North Korea']));
    expect(countries.length, greaterThan(230));
  });

  test('phone numbers get the country code', () {
    final np = countryByCode('NP'), nl = countryByCode('NL'), gb = countryByCode('GB');
    expect(withDialCode('98410 00001', np), '+9779841000001');
    expect(withDialCode('+977 9841000001', np), '+9779841000001');
    expect(withDialCode('009779841000001', nl), '+9779841000001');
    expect(withDialCode('9779841000001', np), '+9779841000001');
    expect(withDialCode('06 12345678', nl), '+31612345678');
    expect(withDialCode('07700 900123', gb), '+447700900123');
  });

  test('saved numbers split back into country and number', () {
    expect(splitPhone('+9779841000001', nepal), (nepal, '9841000001'));
    final (c, n) = splitPhone('+31612345678', nepal);
    expect((c.code, n), ('NL', '612345678'));
    expect(splitPhone('+14155550100', nepal).$1.code, 'US');
  });

  test('police number follows the country, 112 when unknown', () {
    expect(policeFor('NP'), (label: 'Police', number: '100'));
    expect(policeFor('GB').number, '999');
    expect(policeFor('NL'), (label: 'Emergency', number: '112'));
    expect(helplinesFor('NP').map((h) => h.number), containsAll(['100', '1145', '102']));
  });

  test('home area for the SOS text', () {
    expect(homeArea(User(id: '1', fullName: 'S', phone: '+977', district: 'Morang')), 'Morang district, Nepal');
    expect(homeArea(User(id: '1', fullName: 'S', phone: '+31', country: 'NL', district: 'Utrecht')), 'Utrecht, Netherlands');
    expect(homeArea(User(id: '1', fullName: 'S', phone: '+977')), isNull);
  });
}
