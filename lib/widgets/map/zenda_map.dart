import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/zenda_ui.dart';

/// What a marker on [ZendaMap] stands for.
enum ZMapMarkerKind { checkIn, person, me }

class ZMapMarker {
  final LatLng point;
  final ZMapMarkerKind kind;

  /// Short label under the marker (name, "12 min"…).
  final String? label;

  /// Initials or short text inside a person marker.
  final String? badge;
  final VoidCallback? onTap;

  const ZMapMarker({
    required this.point,
    required this.kind,
    this.label,
    this.badge,
    this.onTap,
  });
}

/// The app's map: OpenStreetMap tiles (no key) in the Shift board style.
///
/// Fits all [markers] on first build (or centres on [center]). Shows the
/// required "© OpenStreetMap contributors" attribution.
class ZendaMap extends StatelessWidget {
  final List<ZMapMarker> markers;
  final LatLng? center;
  final double zoom;
  final void Function(LatLng point)? onTap;
  final MapController? controller;

  /// Dashed straight lines (e.g. me → check-in point while the route loads).
  final List<List<LatLng>> lines;

  /// Road route to draw (solid orange); also framed by the camera.
  final List<LatLng> route;

  const ZendaMap({
    super.key,
    this.markers = const [],
    this.center,
    this.zoom = 15,
    this.onTap,
    this.controller,
    this.lines = const [],
    this.route = const [],
  });

  static const LatLng kigali = LatLng(-1.9441, 30.0619);

  /// OSM tiles toned to the Shift board: muted concrete grey in light mode.
  static const List<double> _lightTiles = [
    0.2702, 0.5539, 0.0559, 0, 24, //
    0.1646, 0.6595, 0.0559, 0, 27,
    0.1646, 0.5539, 0.1615, 0, 25,
    0, 0, 0, 1, 0,
  ];

  /// Dark mode: desaturated and inverted towards basalt (labels turn light).
  static const List<double> _darkTiles = [
    -0.2443, -0.5435, -0.0549, 0, 232, //
    -0.1615, -0.6265, -0.0549, 0, 236,
    -0.1615, -0.5435, -0.1379, 0, 241,
    0, 0, 0, 1, 0,
  ];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tileFilter = ColorFilter.matrix(dark ? _darkTiles : _lightTiles);
    final points = [...markers.map((m) => m.point), ...route];
    final fit = center == null && points.length > 1
        ? CameraFit.coordinates(
            coordinates: points,
            padding: const EdgeInsets.fromLTRB(48, 64, 48, 64),
            maxZoom: 17,
          )
        : null;
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center ?? (points.isNotEmpty ? points.first : kigali),
        initialZoom: points.isEmpty && center == null ? 12 : zoom,
        initialCameraFit: fit,
        backgroundColor: dark ? const Color(0xFF1C2023) : const Color(0xFFE6E8E3),
        onTap: onTap == null ? null : (_, p) => onTap!(p),
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.zenda',
          maxNativeZoom: 19,
          tileBuilder: (context, tile, _) => ColorFiltered(colorFilter: tileFilter, child: tile),
        ),
        if (route.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: route,
                strokeWidth: 5,
                color: AppColors.orangeAction,
                borderStrokeWidth: 2.5,
                borderColor: dark ? const Color(0xFF16191C) : Colors.white,
                strokeCap: StrokeCap.round,
                strokeJoin: StrokeJoin.round,
              ),
            ],
          ),
        if (lines.isNotEmpty)
          PolylineLayer(
            polylines: [
              for (final l in lines)
                Polyline(
                  points: l,
                  strokeWidth: 3,
                  color: (dark ? Colors.white : AppColors.ink).withValues(alpha: 0.7),
                  pattern: StrokePattern.dashed(segments: const [8, 6]),
                ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final m in markers)
              Marker(
                point: m.point,
                width: 120,
                height: m.label == null ? 44 : 64,
                alignment: Alignment.center,
                child: GestureDetector(
                  onTap: m.onTap,
                  child: _MarkerView(marker: m),
                ),
              ),
          ],
        ),
        RichAttributionWidget(
          showFlutterMapAttribution: false,
          attributions: [
            TextSourceAttribution(
              'OpenStreetMap contributors',
              onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
            ),
          ],
        ),
      ],
    );
  }
}

class _MarkerView extends StatelessWidget {
  final ZMapMarker marker;
  const _MarkerView({required this.marker});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final Widget pin;
    switch (marker.kind) {
      case ZMapMarkerKind.checkIn:
        pin = Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
          ),
          child: const Icon(Icons.fingerprint, size: 18, color: AppColors.hivis),
        );
      case ZMapMarkerKind.person:
        pin = Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: s.surface,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.orangeAction, width: 2.5),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 5, offset: Offset(0, 2))],
          ),
          child: Text(
            marker.badge ?? '',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: s.onSurface),
          ),
        );
      case ZMapMarkerKind.me:
        pin = Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: AppColors.hivis,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [BoxShadow(color: AppColors.hivis.withValues(alpha: 0.35), blurRadius: 0, spreadRadius: 8)],
          ),
        );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        pin,
        if (marker.label != null) ...[
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: s.surface.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              marker.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.mono(fontSize: 11, color: s.onSurface),
            ),
          ),
        ],
      ],
    );
  }
}

/// Map inside a card with a fixed height (for dashboards / screens).
class ZMapCard extends StatelessWidget {
  final ZendaMap map;
  final double height;
  final Widget? footer;
  const ZMapCard({super.key, required this.map, this.height = 260, this.footer});

  @override
  Widget build(BuildContext context) {
    return ZCard(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: height, child: map),
          if (footer != null) footer!,
        ],
      ),
    );
  }
}
