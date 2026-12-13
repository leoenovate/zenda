import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Why a position could not be read (for a friendly message + action).
enum LocationProblem { serviceOff, denied, deniedForever, error }

class LocationReading {
  final LatLng? point;
  final double? accuracy;
  final LocationProblem? problem;
  const LocationReading({this.point, this.accuracy, this.problem});
  bool get ok => point != null;
}

/// Thin wrapper over geolocator: permission flow + current position +
/// a position stream. Foreground only (no background tracking).
class LocationService {
  LocationService._();

  static Future<LocationProblem?> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationProblem.serviceOff;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied) return LocationProblem.denied;
    if (p == LocationPermission.deniedForever) return LocationProblem.deniedForever;
    return null;
  }

  /// The phone's last known position, at once (null without permission or
  /// when there is none). Never asks for permission. Use it to draw the map
  /// right away while [current] gets a fresh fix.
  static Future<LocationReading?> lastKnown() async {
    try {
      final p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
      final last = await Geolocator.getLastKnownPosition();
      if (last == null) return null;
      return LocationReading(point: LatLng(last.latitude, last.longitude), accuracy: last.accuracy);
    } catch (_) {
      return null;
    }
  }

  /// One fix (asks for permission the first time).
  static Future<LocationReading> current() async {
    try {
      final problem = await _ensurePermission();
      if (problem != null) return LocationReading(problem: problem);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LocationReading(
        point: LatLng(pos.latitude, pos.longitude),
        accuracy: pos.accuracy,
      );
    } catch (_) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          return LocationReading(point: LatLng(last.latitude, last.longitude), accuracy: last.accuracy);
        }
      } catch (_) {}
      return const LocationReading(problem: LocationProblem.error);
    }
  }

  /// Position updates every ~25 m (call [current] first for permission).
  static Stream<LocationReading> watch() => Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 25,
        ),
      ).map((p) => LocationReading(point: LatLng(p.latitude, p.longitude), accuracy: p.accuracy));

  static Future<void> openSettings(LocationProblem problem) async {
    if (problem == LocationProblem.serviceOff) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  static String message(LocationProblem p) {
    switch (p) {
      case LocationProblem.serviceOff:
        return 'Turn on location to see your travel time.';
      case LocationProblem.denied:
        return 'Allow location to see your travel time.';
      case LocationProblem.deniedForever:
        return 'Location is blocked for Zenda. Allow it in Settings.';
      case LocationProblem.error:
        return "Couldn't read your location.";
    }
  }
}
