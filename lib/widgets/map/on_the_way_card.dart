import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/device.dart';
import '../../services/eta_service.dart';
import '../../services/live_location_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/zenda_ui.dart';
import 'zenda_map.dart';

/// "On the way": who is heading to the check-in points right now, for
/// managers and supervisors. Shows only people who turned on "On my way"
/// (fresh positions from [LiveLocationService.watchSchool]), the pinned
/// scanners on a map, and a list sorted by travel time.
class OnTheWayCard extends StatefulWidget {
  /// Organisation to watch. Null / empty = nobody is listed.
  final String? schoolId;

  /// The organisation's scanners; pinned ones appear on the map.
  final List<Device> devices;

  /// Opens the Scanners section (shown when no scanner is pinned yet).
  final VoidCallback? onPinScanners;

  final double mapHeight;

  const OnTheWayCard({
    super.key,
    required this.schoolId,
    required this.devices,
    this.onPinScanners,
    this.mapHeight = 260,
  });

  @override
  State<OnTheWayCard> createState() => _OnTheWayCardState();
}

class _OnTheWayCardState extends State<OnTheWayCard> {
  static const int _collapsedRows = 5;

  StreamSubscription<List<LiveLocation>>? _sub;
  Timer? _ticker;
  List<LiveLocation> _people = const [];
  bool _ready = false;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _listen();
    // Re-labels "updated 2 min ago" and drops positions that went stale.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || _people.isEmpty) return;
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant OnTheWayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schoolId != widget.schoolId) _listen();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  void _listen() {
    _sub?.cancel();
    _sub = null;
    _people = const [];
    final id = (widget.schoolId ?? '').trim();
    _ready = id.isEmpty;
    if (id.isEmpty) return;
    _sub = LiveLocationService.watchSchool(id).listen(
      (list) {
        if (!mounted) return;
        setState(() {
          _people = list;
          _ready = true;
        });
      },
      onError: (Object _) {
        if (!mounted) return;
        setState(() {
          _people = const [];
          _ready = true;
        });
      },
    );
  }

  static String _deviceName(Device d) {
    final name = (d.deviceName ?? '').trim();
    return name.isEmpty ? d.deviceId : name;
  }

  @override
  Widget build(BuildContext context) {
    final people =
        _people.where((l) => l.isFresh).toList()..sort((a, b) {
          final r = (a.etaSeconds ?? 1 << 30).compareTo(b.etaSeconds ?? 1 << 30);
          return r != 0 ? r : a.name.compareTo(b.name);
        });
    final pins = widget.devices.where((d) => d.hasPin).toList();
    final markers = <ZMapMarker>[
      for (final d in pins)
        ZMapMarker(
          point: LatLng(d.latitude!, d.longitude!),
          kind: ZMapMarkerKind.checkIn,
          label: _deviceName(d),
        ),
      for (final p in people)
        ZMapMarker(
          point: p.point,
          kind: ZMapMarkerKind.person,
          badge: ZAvatar.initials(p.name),
          label:
              p.etaSeconds == null
                  ? null
                  : EtaResult.formatDuration(p.etaSeconds!),
        ),
    ];

    final many = people.length > _collapsedRows;
    final head = _Head(
      count: people.isEmpty ? null : people.length,
      action: many ? (_expanded ? 'Less' : 'All') : null,
      onAction: () => setState(() => _expanded = !_expanded),
    );

    // Nothing to put on a map yet: one line that teaches the next step.
    if (markers.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [head, _PinHint(onPinScanners: widget.onPinScanners)],
      );
    }

    // Refit the map when someone joins or leaves (not on every move).
    final mapKey = [
      for (final d in pins) d.id ?? d.deviceId,
      for (final p in people) '${p.kind}_${p.personId}',
    ].join('|');
    final shown = many && !_expanded ? people.take(_collapsedRows) : people;
    final s = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        head,
        ZMapCard(
          height: widget.mapHeight,
          map: ZendaMap(key: ValueKey(mapKey), markers: markers),
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(height: 1, color: s.outlineVariant),
              if (people.isEmpty)
                _NoOne(ready: _ready)
              else
                for (final (i, p) in shown.indexed) ...[
                  if (i > 0) Divider(height: 1, color: s.outlineVariant),
                  _PersonRow(
                    key: ValueKey('otw-${p.kind}-${p.personId}'),
                    person: p,
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

/// "On the way · 3" ............ All
class _Head extends StatelessWidget {
  final int? count;
  final String? action;
  final VoidCallback onAction;

  const _Head({this.count, this.action, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 0, 4),
      child: SizedBox(
        height: 36,
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'On the way'),
                    if (count != null) ...[
                      const TextSpan(text: ' · '),
                      TextSpan(
                        text: '$count',
                        style: AppTheme.mono(
                          fontSize: 13,
                          color: s.onSurfaceVariant,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: s.onSurfaceVariant,
                ),
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(action!),
              ),
          ],
        ),
      ),
    );
  }
}

/// No scanner pinned and nobody sharing: one line + "Pin scanners".
class _PinHint extends StatelessWidget {
  final VoidCallback? onPinScanners;
  const _PinHint({this.onPinScanners});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ZCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Pin your scanners to see travel times',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: s.onSurfaceVariant),
              ),
            ),
            if (onPinScanners != null) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: onPinScanners,
                icon: const Icon(Icons.place_outlined, size: 18),
                label: const Text('Pin scanners'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  side: BorderSide(color: s.outlineVariant, width: 1.5),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Footer when nobody is sharing (blank row of the same height until the
/// first snapshot lands, so the card does not flash "No one").
class _NoOne extends StatelessWidget {
  final bool ready;
  const _NoOne({required this.ready});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Text(
        ready ? 'No one on the way' : '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13.5, color: zMeta(context)),
      ),
    );
  }
}

/// Avatar · name · "12 min · 850 m · updated 2 min ago".
class _PersonRow extends StatelessWidget {
  final LiveLocation person;
  const _PersonRow({super.key, required this.person});

  static String _updated(DateTime? at) {
    if (at == null) return '';
    final age = DateTime.now().difference(at);
    if (age.isNegative || age.inSeconds < 60) return 'updated just now';
    return 'updated ${age.inMinutes} min ago';
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final eta = person.etaSeconds;
    final meters = person.meters;
    final updated = _updated(person.updatedAt);
    final parts = <InlineSpan>[
      if (eta != null)
        TextSpan(
          text: EtaResult.formatDuration(eta),
          style: AppTheme.mono(
            fontSize: 12,
            color: s.onSurface,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      if (meters != null)
        TextSpan(
          text: EtaResult.formatDistance(meters),
          style: AppTheme.mono(fontSize: 11.5, color: meta),
        ),
      if (updated.isNotEmpty) TextSpan(text: updated),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          ZAvatar(person.name, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  person.name.trim().isEmpty ? '—' : person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    color: s.onSurface,
                  ),
                ),
                if (parts.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text.rich(
                    TextSpan(
                      children: [
                        for (final (i, part) in parts.indexed) ...[
                          if (i > 0) const TextSpan(text: ' · '),
                          part,
                        ],
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: meta),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
