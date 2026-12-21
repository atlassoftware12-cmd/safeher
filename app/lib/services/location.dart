import 'dart:async';
import 'dart:ui' show Color;

import 'package:geolocator/geolocator.dart';

enum LocationAccess { granted, denied, deniedForever, serviceOff }

class LocationService {
  static Future<LocationAccess> ensureAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    return switch (p) {
      LocationPermission.always || LocationPermission.whileInUse => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.deniedForever,
      _ => LocationAccess.denied,
    };
  }

  /// Best fix available within [timeout]; falls back to the last known position, so an
  /// SOS never waits forever for GPS indoors.
  static Future<Position?> current({Duration timeout = const Duration(seconds: 8)}) async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, timeLimit: timeout),
      );
    } catch (_) {
      try {
        return await Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  /// Continuous updates backed by an Android foreground service, so tracking keeps
  /// going with the screen off. The notification is required by Android and tells
  /// the user that her location is being shared.
  static Stream<Position> track({required String title, required String text}) {
    return Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: title,
          notificationText: text,
          enableWakeLock: true,
          setOngoing: true,
          notificationIcon: AndroidResource(name: 'ic_stat_safeher', defType: 'drawable'),
          color: Color(0xFFC4122F),
        ),
      ),
    );
  }

  static String mapsLink(double lat, double lng) =>
      'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
}
