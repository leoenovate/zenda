import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../services/location_service.dart';
import '../../theme/app_theme.dart';
import 'zenda_map.dart';

/// Full-screen picker for a check-in point. Tap the map to drop the pin, or
/// "My location" (handy when the manager stands at the gate). Returns the
/// chosen point, or null when cancelled.
Future<LatLng?> showLocationPicker(
  BuildContext context, {
  LatLng? initial,
  String title = 'Check-in point',
}) {
  return Navigator.of(context).push<LatLng>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _LocationPickerPage(initial: initial, title: title),
    ),
  );
}

class _LocationPickerPage extends StatefulWidget {
  final LatLng? initial;
  final String title;
  const _LocationPickerPage({this.initial, required this.title});

  @override
  State<_LocationPickerPage> createState() => _LocationPickerPageState();
}

class _LocationPickerPageState extends State<_LocationPickerPage> {
  final _controller = MapController();
  LatLng? _pin;
  bool _locating = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _pin = widget.initial;
  }

  Future<void> _useMyLocation() async {
    setState(() {
      _locating = true;
      _message = null;
    });
    final r = await LocationService.current();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (r.ok) {
        _pin = r.point;
        _controller.move(r.point!, 17);
      } else {
        _message = LocationService.message(r.problem!);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(
            onPressed: _pin == null ? null : () => Navigator.pop(context, _pin),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        children: [
          ZendaMap(
            controller: _controller,
            center: _pin ?? widget.initial ?? ZendaMap.kigali,
            zoom: _pin == null ? 13 : 17,
            onTap: (p) => setState(() => _pin = p),
            markers: [
              if (_pin != null) ZMapMarker(point: _pin!, kind: ZMapMarkerKind.checkIn),
            ],
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 16,
            child: Material(
              color: s.surface,
              elevation: 3,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _pin == null ? 'Tap the map to place the pin' : 'Pin placed',
                            style: TextStyle(fontWeight: FontWeight.w600, color: s.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _message ??
                                (_pin == null
                                    ? 'Or use your location at the gate'
                                    : '${_pin!.latitude.toStringAsFixed(5)}, ${_pin!.longitude.toStringAsFixed(5)}'),
                            style: _message == null && _pin != null
                                ? AppTheme.mono(fontSize: 12, color: s.onSurfaceVariant)
                                : TextStyle(fontSize: 12.5, color: s.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _locating ? null : _useMyLocation,
                      icon: _locating
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location, size: 18),
                      label: const Text('My location'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
