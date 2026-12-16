import 'dart:async';
import 'dart:math';

import 'package:sensors_plus/sensors_plus.dart';

/// Fires when the phone is shaken hard 3 times within 1.5 s. Normal walking or a phone
/// dropped once into a bag stays well below this. Works while SafeHer is open.
class ShakeDetector {
  ShakeDetector(this.onShake);
  final void Function() onShake;

  static const _threshold = 22.0; // m/s², gravity removed
  StreamSubscription? _sub;
  final _peaks = <DateTime>[];
  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);

  void start() {
    _sub ??= userAccelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      final g = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
      final now = DateTime.now();
      if (g < _threshold || now.isBefore(_cooldownUntil)) return;
      if (_peaks.isNotEmpty && now.difference(_peaks.last).inMilliseconds < 250) return; // same jolt
      _peaks
        ..add(now)
        ..removeWhere((t) => now.difference(t).inMilliseconds > 1500);
      if (_peaks.length >= 3) {
        _peaks.clear();
        _cooldownUntil = now.add(const Duration(seconds: 10));
        onShake();
      }
    }, onError: (_) {});
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
  }
}
