import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Distance and travel-time estimate from one point to a check-in point.
class EtaResult {
  /// Straight-line distance in metres.
  final double meters;

  /// Walking time in seconds: the walking route when the routing service
  /// answered, else straight line × 1.3 detour at 4.8 km/h.
  final int walkSeconds;

  /// Walking route distance in metres (null if unavailable).
  final double? walkMeters;

  /// Walking route on the map (null if unavailable).
  final List<LatLng>? walkPath;

  /// Driving estimate from the routing service (null if unavailable).
  final int? driveSeconds;

  /// Road distance from the routing service in metres (null if unavailable).
  final double? driveMeters;

  /// Driving route on the map (null if unavailable).
  final List<LatLng>? drivePath;

  const EtaResult({
    required this.meters,
    required this.walkSeconds,
    this.walkMeters,
    this.walkPath,
    this.driveSeconds,
    this.driveMeters,
    this.drivePath,
  });

  /// The estimate to show first: walking when close (≤ 1.5 km), else driving
  /// when the routing service answered, else walking.
  int get bestSeconds => bestIsWalk ? walkSeconds : driveSeconds!;

  bool get bestIsWalk => meters <= 1500 || driveSeconds == null;

  /// Distance that goes with [bestSeconds].
  double get bestMeters =>
      bestIsWalk ? (walkMeters ?? meters) : (driveMeters ?? meters);

  /// Route to draw for [bestSeconds] (null until the routing service answers).
  List<LatLng>? get path =>
      bestIsWalk ? (walkPath ?? drivePath) : (drivePath ?? walkPath);

  /// "3 min", "1 h 05 min", "< 1 min".
  static String formatDuration(int seconds) {
    if (seconds < 60) return '< 1 min';
    final m = (seconds / 60).round();
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '$h h' : '$h h ${r.toString().padLeft(2, '0')} min';
  }

  /// "850 m", "3.2 km".
  static String formatDistance(double meters) {
    if (meters < 1000) return '${(meters / 10).round() * 10} m';
    return '${(meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0)} km';
  }
}

typedef _Route = ({int seconds, double meters, List<LatLng> path});

/// Travel-time estimates and routes for the map feature.
///
/// Routes come from public OSRM servers (OpenStreetMap data, no key):
/// driving from the OSRM demo server, walking from the FOSSGIS server
/// (routing.openstreetmap.de, the one openstreetmap.org uses). Both allow
/// light use only, so results are cached per ~100 m cell for 2 minutes,
/// calls time out quickly, and the app always falls back to the local
/// walking estimate.
class EtaService {
  EtaService._();

  static const String _drive = 'https://router.project-osrm.org/route/v1/driving';
  static const String _foot = 'https://routing.openstreetmap.de/routed-foot/route/v1/driving';
  static const Duration _timeout = Duration(seconds: 8);
  static const Duration _cacheFor = Duration(minutes: 2);
  static const double _walkMetersPerSecond = 4.8 * 1000 / 3600;
  static const double _detour = 1.3;

  /// Walking routes are asked for only when walking is realistic.
  static const double _maxWalkRouteMeters = 6000;

  static final Map<String, ({DateTime at, _Route route})> _cache = {};

  static const Distance _distance = Distance();

  static double metersBetween(LatLng a, LatLng b) =>
      _distance.as(LengthUnit.Meter, a, b);

  static int walkingSeconds(double straightMeters) =>
      (straightMeters * _detour / _walkMetersPerSecond).round();

  /// Walking + (if possible) driving estimate and routes from [from] to [to].
  static Future<EtaResult> estimate(LatLng from, LatLng to, {bool withDriving = true}) async {
    final meters = metersBetween(from, to);
    final walk = walkingSeconds(meters);
    if (meters < 30) return EtaResult(meters: meters, walkSeconds: walk);
    final results = await Future.wait([
      meters <= _maxWalkRouteMeters ? _route(_foot, from, to) : Future<_Route?>.value(),
      withDriving && meters >= 150 ? _route(_drive, from, to) : Future<_Route?>.value(),
    ]);
    final foot = results[0];
    final drive = results[1];
    return EtaResult(
      meters: meters,
      walkSeconds: foot?.seconds ?? walk,
      walkMeters: foot?.meters,
      walkPath: foot?.path,
      driveSeconds: drive?.seconds,
      driveMeters: drive?.meters,
      drivePath: drive?.path,
    );
  }

  static String _cell(LatLng p) =>
      '${(p.latitude * 1000).round()},${(p.longitude * 1000).round()}';

  static Future<_Route?> _route(String base, LatLng from, LatLng to) async {
    final key = '$base|${_cell(from)}>${_cell(to)}';
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.at) < _cacheFor) return hit.route;
    try {
      final uri = Uri.parse(
        '$base/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
        '?overview=full&geometries=geojson&alternatives=false&steps=false',
      );
      final res = await http
          .get(uri, headers: kIsWeb ? null : const {'User-Agent': 'Zenda (com.example.zenda)'})
          .timeout(_timeout);
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body);
      if (json is! Map || json['code'] != 'Ok') return null;
      final routes = json['routes'];
      if (routes is! List || routes.isEmpty) return null;
      final r = routes.first as Map;
      final coords = (r['geometry'] as Map?)?['coordinates'];
      final path = <LatLng>[
        if (coords is List)
          for (final c in coords)
            if (c is List && c.length >= 2) LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
      // Join the route to the exact points (it starts / ends on the road).
      final full = <LatLng>[from, ...path, to];
      final route = (
        seconds: (r['duration'] as num).round(),
        meters: (r['distance'] as num).toDouble(),
        path: full,
      );
      _cache[key] = (at: DateTime.now(), route: route);
      if (_cache.length > 200) _cache.remove(_cache.keys.first);
      return route;
    } catch (_) {
      return null;
    }
  }

  /// Bearing-free midpoint helper for framing two points on a map.
  static LatLng midpoint(LatLng a, LatLng b) =>
      LatLng((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2);

  /// Rough zoom that fits a straight-line distance on a phone screen.
  static double zoomFor(double meters) {
    if (meters <= 0) return 16;
    final z = 16 - (math.log(meters / 400) / math.ln2);
    return z.clamp(5.0, 17.0);
  }
}
