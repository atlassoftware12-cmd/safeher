import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:safeher/api/models.dart';
import 'package:safeher/config.dart';

void main() {
  test('appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final v = RegExp(r'^version:\s*([\d.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(Config.appVersion, v);
  });

  test('isNewer compares versions numerically', () {
    expect(Config.isNewer('1.5.0', '1.4.0'), isTrue);
    expect(Config.isNewer('1.10.0', '1.9.3'), isTrue);
    expect(Config.isNewer('1.5.0', '1.5.0'), isFalse);
    expect(Config.isNewer('1.4.9', '1.5.0'), isFalse);
    expect(Config.isNewer('2.0', '1.9.9'), isTrue);
  });

  test('contact initials use letters only', () {
    Contact c(String n) => Contact(id: '1', name: n, phone: '+9779800000000');
    expect(c('Rita (sister)').initials, 'RS');
    expect(c('Mom').initials, 'M');
    expect(c('  sita   sharma ').initials, 'SS');
    expect(c('(boss)').initials, 'B');
  });
}
