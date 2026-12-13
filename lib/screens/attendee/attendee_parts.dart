import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/session.dart';
import '../../services/eta_service.dart';
import '../../services/location_service.dart';
import '../../services/shift_board_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/map/zenda_map.dart';

/// A pinned scanner the attendee can check in at.
class CheckInPoint {
  /// Scanner device id (as in attendance history), falls back to the doc id.
  final String id;
  final String name;
  final LatLng point;

  const CheckInPoint({required this.id, required this.name, required this.point});
}

/// The signed-in person's shift today and where they stand on it.
class AttendeeShift {
  final String name;

  /// Null for the synthetic demo shift.
  final Session? session;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? lateAt;
  final CheckState state;
  final DateTime? clockIn;
  final int? minutesLate;

  const AttendeeShift({
    required this.name,
    required this.state,
    this.session,
    this.startsAt,
    this.endsAt,
    this.lateAt,
    this.clockIn,
    this.minutesLate,
  });

  factory AttendeeShift.fromBoard(ShiftBoard board, RosterEntry me) {
    final n = (board.session.name ?? '').trim();
    return AttendeeShift(
      name: n.isEmpty ? T.v.shift : n,
      session: board.session,
      startsAt: board.startsAt,
      endsAt: board.endsAt,
      lateAt: board.lateAt,
      state: me.state,
      clockIn: me.clockIn,
      minutesLate: me.minutesLate,
    );
  }

  bool get checkedIn => state != CheckState.notIn;
  bool get ended => endsAt != null && DateTime.now().isAfter(endsAt!);

  /// "06:00–14:00".
  String get window {
    if (startsAt != null && endsAt != null) return '${hm(startsAt!)}–${hm(endsAt!)}';
    if (startsAt != null) return hm(startsAt!);
    return 'All day';
  }

  static String hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Today card: shift · window · my status (+ "On my way")
// ---------------------------------------------------------------------------

class AttendeeTodayCard extends StatelessWidget {
  final AttendeeShift? shift;
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;

  /// "On my way" row (only before check-in, or while sharing).
  final bool showSwitch;
  final bool sharing;
  final bool switchBusy;
  final bool demo;
  final ValueChanged<bool> onSwitch;

  const AttendeeTodayCard({
    super.key,
    required this.shift,
    required this.loading,
    required this.failed,
    required this.onRetry,
    required this.showSwitch,
    required this.sharing,
    required this.switchBusy,
    required this.demo,
    required this.onSwitch,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) return const _SkeletonCard();
    final s = Theme.of(context).colorScheme;
    final Widget head;
    final sh = shift;
    if (failed && sh == null) {
      head = _MessageRow(
        text: "Couldn't load your ${T.v.l(T.v.shift)}",
        action: 'Try again',
        onAction: onRetry,
      );
    } else if (sh == null) {
      head = Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Text(
          'No ${T.v.l(T.v.shift)} today',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: s.onSurface),
        ),
      );
    } else {
      head = Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    sh.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: s.onSurface),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sh.window,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.mono(fontSize: 13.5, color: s.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            MyShiftStatus(shift: sh),
          ],
        ),
      );
    }
    return ZCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          head,
          if (showSwitch) ...[
            Divider(height: 1, color: s.outlineVariant),
            SwitchListTile(
              value: sharing,
              onChanged: switchBusy ? null : onSwitch,
              contentPadding: const EdgeInsets.fromLTRB(16, 2, 10, 4),
              title: Text(
                'On my way',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: s.onSurface),
              ),
              subtitle: Text(
                demo
                    ? 'Demo · your position is not shared.'
                    : 'Your ${T.v.l(T.v.admin)} sees your position until you check in.',
                style: TextStyle(fontSize: 12.5, height: 1.3, color: zMeta(context)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "On site · 05:52", "Late · +4 min", "Not in yet".
class MyShiftStatus extends StatelessWidget {
  final AttendeeShift shift;
  const MyShiftStatus({super.key, required this.shift});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final sh = shift;
    final String word;
    final ZTone tone;
    String? extra;
    switch (sh.state) {
      case CheckState.onSite:
        word = 'On site';
        tone = ZTone.good;
        if (sh.clockIn != null) extra = AttendeeShift.hm(sh.clockIn!);
      case CheckState.late:
        word = 'Late';
        tone = ZTone.warn;
        final m = sh.minutesLate ?? 0;
        if (m > 0) {
          extra = '+$m min';
        } else if (sh.clockIn != null) {
          extra = AttendeeShift.hm(sh.clockIn!);
        }
      case CheckState.notIn:
        final pastLate = sh.lateAt != null && DateTime.now().isAfter(sh.lateAt!);
        word = sh.ended ? 'Not in' : 'Not in yet';
        tone = pastLate ? ZTone.bad : ZTone.neutral;
    }
    final extraColor = tone == ZTone.warn ? ZToneColors.of(context, ZTone.warn).fg : s.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ZBadge(word, tone: tone),
        if (extra != null) ...[
          Text(' · ', style: TextStyle(fontSize: 12.5, color: zMeta(context))),
          Text(extra, style: AppTheme.mono(fontSize: 12.5, color: extraColor)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Map card + travel time
// ---------------------------------------------------------------------------

class AttendeeMapCard extends StatelessWidget {
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;
  final List<CheckInPoint> points;
  final CheckInPoint? target;
  final LatLng? me;
  final EtaResult? eta;
  final bool locating;
  final LocationProblem? problem;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onFixLocation;

  /// Changes when the map should refit (points / me appear, Refresh).
  final String mapKey;

  const AttendeeMapCard({
    super.key,
    required this.loading,
    required this.failed,
    required this.onRetry,
    required this.points,
    required this.target,
    required this.me,
    required this.eta,
    required this.locating,
    required this.problem,
    required this.refreshing,
    required this.onRefresh,
    required this.onFixLocation,
    required this.mapKey,
  });

  static const double mapHeight = 300;

  @override
  Widget build(BuildContext context) {
    if (loading) return const _SkeletonCard(mapHeight: mapHeight);
    if (failed && points.isEmpty) {
      return ZCard(
        padding: EdgeInsets.zero,
        child: _MessageRow(
          text: "Couldn't load check-in points",
          action: 'Try again',
          onAction: onRetry,
        ),
      );
    }
    if (points.isEmpty) {
      return const ZEmpty(icon: Icons.place_outlined, title: 'No check-in point on the map yet');
    }
    final s = Theme.of(context).colorScheme;
    final markers = <ZMapMarker>[
      for (final p in points) ZMapMarker(point: p.point, kind: ZMapMarkerKind.checkIn, label: p.name),
      if (me != null) ZMapMarker(point: me!, kind: ZMapMarkerKind.me),
    ];
    // The road route once it is known; a dashed straight line until then.
    final route = me != null && target != null ? (eta?.path ?? const <LatLng>[]) : const <LatLng>[];
    final lines = <List<LatLng>>[
      if (me != null && target != null && route.isEmpty) [me!, target!.point],
    ];
    return ZMapCard(
      height: mapHeight,
      map: ZendaMap(key: ValueKey(mapKey), markers: markers, lines: lines, route: route),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Divider(height: 1, color: s.outlineVariant),
          _EtaPanel(
            target: target,
            me: me,
            eta: eta,
            locating: locating,
            problem: problem,
            refreshing: refreshing,
            onRefresh: onRefresh,
            onFixLocation: onFixLocation,
          ),
        ],
      ),
    );
  }
}

/// "12 min  walk · 850 m" / "to Main gate" (+ the other mode), or why the
/// position is missing with one button to fix it.
class _EtaPanel extends StatelessWidget {
  final CheckInPoint? target;
  final LatLng? me;
  final EtaResult? eta;
  final bool locating;
  final LocationProblem? problem;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onFixLocation;

  const _EtaPanel({
    required this.target,
    required this.me,
    required this.eta,
    required this.locating,
    required this.problem,
    required this.refreshing,
    required this.onRefresh,
    required this.onFixLocation,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);

    // No position: say why + one fix.
    if (me == null && problem != null && !locating) {
      final settings = problem == LocationProblem.serviceOff || problem == LocationProblem.deniedForever;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              LocationService.message(problem!),
              style: TextStyle(fontSize: 13.5, height: 1.35, color: s.onSurface),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onFixLocation,
              icon: Icon(settings ? Icons.settings_outlined : Icons.my_location_rounded, size: 18),
              label: Text(settings ? 'Open settings' : 'Try again'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                side: BorderSide(color: s.outlineVariant, width: 1.5),
              ),
            ),
          ],
        ),
      );
    }

    final Widget body;
    final e = eta;
    final t = target;
    if (me == null || e == null || t == null) {
      body = Text(
        'Finding you…',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13.5, color: meta),
      );
    } else {
      final walk = e.bestIsWalk;
      final distance = e.bestMeters;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                EtaResult.formatDuration(e.bestSeconds),
                style: AppTheme.mono(fontSize: 28, color: s.onSurface)
                    .copyWith(fontWeight: FontWeight.w600, height: 1.1),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: walk ? 'walk · ' : 'drive · '),
                    TextSpan(
                      text: EtaResult.formatDistance(distance),
                      style: AppTheme.mono(fontSize: 13, color: s.onSurfaceVariant),
                    ),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: s.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'to ${t.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: s.onSurface),
          ),
          if (!walk) ...[
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'walk · '),
                TextSpan(
                  text: EtaResult.formatDuration(e.walkSeconds),
                  style: AppTheme.mono(fontSize: 12, color: meta),
                ),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: meta),
            ),
          ],
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 14),
      child: Row(
        children: [
          Expanded(child: body),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Refresh',
            onPressed: refreshing || locating ? null : onRefresh,
            icon: refreshing || locating
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

/// One line of text + a text button (load failures).
class _MessageRow extends StatelessWidget {
  final String text;
  final String action;
  final VoidCallback onAction;
  const _MessageRow({required this.text, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: s.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: onAction, child: Text(action)),
          ],
        ),
      ),
    );
  }
}

/// Grey placeholder while the first load runs (no big spinner).
class _SkeletonCard extends StatelessWidget {
  final double? mapHeight;
  const _SkeletonCard({this.mapHeight});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: s.surfaceContainer, borderRadius: BorderRadius.circular(6)),
        );
    return ZCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (mapHeight != null) Container(height: mapHeight, color: s.surfaceContainer),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [bar(mapHeight == null ? 140 : 96, 18), const SizedBox(height: 8), bar(110, 12)],
            ),
          ),
        ],
      ),
    );
  }
}
