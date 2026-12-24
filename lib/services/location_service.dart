import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../data/models.dart';
import 'clock.dart';

class LocationResult {
  final GeoStamp stamp;
  final String? error;

  /// Opens the phone setting that has to change before a retry can work.
  final Future<bool> Function()? openSettings;
  const LocationResult(this.stamp, [this.error, this.openSettings]);
}

class LocationService {
  LocationService._();

  /// Captures the device position for a check-in / check-out stamp.
  /// Never throws: on failure returns an unknown stamp plus a readable reason,
  /// so the record is still saved and flagged for review instead of lost.
  static Future<LocationResult> capture() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult(GeoStamp(), 'Location is turned off on this phone.',
            Geolocator.openLocationSettings);
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) {
        return const LocationResult(GeoStamp(), 'LoopAir is not allowed to use your location.',
            Geolocator.openAppSettings);
      }
      if (perm == LocationPermission.denied) {
        return const LocationResult(GeoStamp(), 'LoopAir is not allowed to use your location.');
      }
      final p = await _position();
      return LocationResult(GeoStamp(lat: p.latitude, lng: p.longitude, accuracy: p.accuracy, mocked: p.isMocked));
    } catch (e) {
      return const LocationResult(GeoStamp(), 'Your phone could not find its location. If it asked to turn on Location Accuracy, accept it.');
    }
  }

  static Future<Position> _position() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (_) {
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) rethrow;
      // Google's locator insists on its "Location Accuracy" setting. The
      // phone's own GPS works without it, and without Google services.
      return Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          forceLocationManager: true,
          timeLimit: const Duration(seconds: 12),
        ),
      );
    }
  }

  /// Great-circle distance in metres.
  static double distance(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLng = rad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(a));
  }
}

/// Rotating check-in tokens. The QR on the organiser's screen changes every
/// [period] seconds, so a photo of it forwarded to a friend expires quickly.
class CheckInToken {
  CheckInToken._();
  static const period = 20;
  static const scheme = 'loopair://checkin';

  static int window(DateTime t) => t.millisecondsSinceEpoch ~/ 1000 ~/ period;

  static String code(String eventId, String secret, int window) {
    var h = 0x811c9dc5;
    for (final c in '$secret:$eventId:$window'.codeUnits) {
      h = (h ^ c) % 0x100000000;
      // FNV-1a step, split so the web build (53-bit numbers) and the phone
      // build get the same code. The database computes it the same way.
      h = (h * 0x193 + (h % 256) * 0x1000000) % 0x100000000;
    }
    return (h % 1000000).toString().padLeft(6, '0');
  }

  static String current(CampusEvent e, [DateTime? now]) =>
      code(e.id, e.secret, window(now ?? Clock.now()));

  static String payload(CampusEvent e, [DateTime? now]) =>
      '$scheme?e=${e.id}&t=${current(e, now)}';

  /// Accepts the current window and the previous one (grace for slow scans).
  static bool valid(CampusEvent e, String token, [DateTime? now]) {
    final w = window(now ?? Clock.now());
    return token == code(e.id, e.secret, w) || token == code(e.id, e.secret, w - 1);
  }

  static ({String eventId, String token})? parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !raw.startsWith(scheme)) return null;
    final e = uri.queryParameters['e'];
    final t = uri.queryParameters['t'];
    if (e == null || t == null) return null;
    return (eventId: e, token: t);
  }
}
