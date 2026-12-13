import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../services/shift_board_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/zenda_ui.dart';

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The shift rail: Zenda's one signature mark.
///
/// A timeline from about 30 min before the shift starts to now (or to the
/// shift end once it is over). One tick per clock-in (ink = on time,
/// orange = late), the late zone hatched after [ShiftBoard.lateAt], a
/// hi-vis "now" line and mono time labels. Read-only.
///
/// ```dart
/// ShiftRail(board: board, now: DateTime.now())
/// ```
class ShiftRail extends StatelessWidget {
  final ShiftBoard board;

  /// Where the "now" line sits. Defaults to [DateTime.now].
  final DateTime? now;

  /// Shows the tiny "on time · late" legend under the rail.
  final bool showLegend;

  const ShiftRail({
    super.key,
    required this.board,
    this.now,
    this.showLegend = true,
  });

  static const double _height = 74;

  /// Visible window: ~30 min before start → now (or the shift end),
  /// widened so every clock-in and the start of the late zone fit.
  static ({DateTime from, DateTime to}) window(ShiftBoard board, DateTime now) {
    const five = Duration(minutes: 5);
    final ticks = [for (final e in board.clockIns) e.clockIn!];
    final start = board.startsAt;
    final lateAt = board.lateAt ?? start;

    var from = (start ?? (ticks.isNotEmpty ? ticks.first : now))
        .subtract(const Duration(minutes: 30));
    if (ticks.isNotEmpty && ticks.first.isBefore(from)) {
      // Very early clock-ins stretch the rail, but never past 2 h before.
      final floor = (start ?? ticks.first).subtract(const Duration(hours: 2));
      final early = ticks.first.subtract(five);
      from = early.isBefore(floor) ? floor : early;
    }

    var to = now;
    final end = board.endsAt;
    final ended =
        end != null && (start == null || end.isAfter(start)) && now.isAfter(end);
    if (ended) to = end;
    if (ticks.isNotEmpty && ticks.last.isAfter(to)) to = ticks.last;
    final minTo = (lateAt ?? from.add(const Duration(minutes: 30)))
        .add(const Duration(minutes: 20));
    if (to.isBefore(minTo)) to = minTo;
    if (!ended) {
      // A little room after "now" so the line never hugs the edge.
      final span = to.difference(from).inMinutes;
      to = to.add(Duration(minutes: math.max(5, (span * 0.08).round())));
    }
    return (from: _floor5(from), to: _ceil5(to));
  }

  static DateTime _floor5(DateTime t) =>
      DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 5);

  static DateTime _ceil5(DateTime t) {
    final f = _floor5(t);
    return f == t ? t : f.add(const Duration(minutes: 5));
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    final n = now ?? DateTime.now();
    final w = window(board, n);
    final clockIns = board.clockIns;
    final ticks = [
      for (final e in clockIns) (e.clockIn!, e.state == CheckState.late),
    ];
    final late = ticks.where((t) => t.$2).length;
    final onTime = ticks.length - late;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

    final rail = Semantics(
      label: 'Clock-ins: $onTime on time, $late late',
      child: SizedBox(
        height: _height,
        width: double.infinity,
        child: CustomPaint(
          painter: _ShiftRailPainter(
            from: w.from,
            to: w.to,
            now: n,
            start: board.startsAt,
            lateAt: board.lateAt ?? board.startsAt,
            ticks: ticks,
            track: s.outlineVariant,
            onTimeColor: s.onSurface,
            lateColor: AppColors.orangeAction,
            hatch: AppColors.orangeAction.withValues(alpha: dark ? 0.22 : 0.12),
            nowColor: AppColors.hivis,
            labelStyle: AppTheme.mono(fontSize: 10.5, color: zMeta(context)),
            nowStyle: AppTheme.mono(
              fontSize: 10.5,
              color: dark ? AppColors.hivis : AppColors.orangeDeep,
            ).copyWith(fontWeight: FontWeight.w600),
            scaler: scaler,
          ),
        ),
      ),
    );
    if (!showLegend) return rail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [rail, const SizedBox(height: 4), const ShiftRailLegend()],
    );
  }
}

/// "● on time  ● late" — the key for [ShiftRail] ticks.
class ShiftRailLegend extends StatelessWidget {
  const ShiftRailLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 11.5, color: zMeta(context));
    Widget item(Color c, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: style),
      ],
    );
    return ExcludeSemantics(
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          item(s.onSurface, 'on time'),
          item(AppColors.orangeAction, 'late'),
        ],
      ),
    );
  }
}

class _ShiftRailPainter extends CustomPainter {
  final DateTime from;
  final DateTime to;
  final DateTime now;
  final DateTime? start;
  final DateTime? lateAt;

  /// (clock-in time, is late)
  final List<(DateTime, bool)> ticks;
  final Color track;
  final Color onTimeColor;
  final Color lateColor;
  final Color hatch;
  final Color nowColor;
  final TextStyle labelStyle;
  final TextStyle nowStyle;
  final TextScaler scaler;

  _ShiftRailPainter({
    required this.from,
    required this.to,
    required this.now,
    required this.start,
    required this.lateAt,
    required this.ticks,
    required this.track,
    required this.onTimeColor,
    required this.lateColor,
    required this.hatch,
    required this.nowColor,
    required this.labelStyle,
    required this.nowStyle,
    required this.scaler,
  });

  static const double _trackY = 30;
  static const double _zoneTop = 18;
  static const double _zoneBottom = 44;
  static const double _labelY = 52;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final spanMs = to.difference(from).inMilliseconds;
    if (w < 8 || spanMs <= 0) return;
    double x(DateTime t) =>
        (t.difference(from).inMilliseconds / spanMs).clamp(0.0, 1.0) * w;

    // Late zone: hatched from the late cut-off to the right edge.
    final late = lateAt;
    if (late != null && late.isBefore(to)) {
      final lx = x(late);
      final zone = Rect.fromLTRB(lx, _zoneTop, w, _zoneBottom);
      canvas.save();
      canvas.clipRect(zone);
      final stripe =
          Paint()
            ..color = hatch
            ..strokeWidth = 6;
      const h = _zoneBottom - _zoneTop;
      for (var k = lx - h; k < w + h; k += 17) {
        canvas.drawLine(Offset(k, _zoneBottom), Offset(k + h, _zoneTop), stripe);
      }
      canvas.restore();
      final dash =
          Paint()
            ..color = lateColor
            ..strokeWidth = 1.5;
      for (var y = _zoneTop; y < _zoneBottom; y += 5.5) {
        canvas.drawLine(
          Offset(lx, y),
          Offset(lx, math.min(y + 3, _zoneBottom)),
          dash,
        );
      }
    }

    // Track.
    canvas.drawRect(
      Rect.fromLTWH(0, _trackY - 1, w, 2),
      Paint()..color = track,
    );

    // Ticks: on time first, late on top.
    final onTimePaint = Paint()..color = onTimeColor;
    final latePaint = Paint()..color = lateColor;
    for (final pass in const [false, true]) {
      for (final t in ticks) {
        if (t.$2 != pass) continue;
        final tx = x(t.$1).clamp(1.5, w - 1.5).toDouble();
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(tx - 1.5, 22, 3, 18),
            const Radius.circular(1.5),
          ),
          pass ? latePaint : onTimePaint,
        );
      }
    }

    // Time labels with a small axis notch. Most important first; a label
    // that would collide with one already placed is skipped. The late label
    // starts at the zone's dashed edge so it reads "late from here".
    final placed = <Rect>[];
    void label(
      DateTime t,
      String text, {
      bool notch = true,
      bool fromEdge = false,
    }) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final cx = x(t);
      final wanted = fromEdge ? cx + 3 : cx - tp.width / 2;
      final left =
          wanted.clamp(0.0, math.max(0.0, w - tp.width)).toDouble();
      final rect = Rect.fromLTWH(left - 3, _labelY, tp.width + 6, tp.height);
      if (placed.any((r) => r.overlaps(rect))) return;
      placed.add(rect);
      if (notch) {
        canvas.drawRect(
          Rect.fromLTWH(cx.clamp(0.5, w - 0.5).toDouble() - 0.5, _zoneBottom + 1, 1, 4),
          Paint()..color = track,
        );
      }
      tp.paint(canvas, Offset(left, _labelY));
    }

    final s = start;
    if (late != null) {
      label(late, '${_hm(late)} late', notch: false, fromEdge: true);
    }
    if (s != null && (late == null || s != late)) label(s, _hm(s));
    label(from, _hm(from), notch: false);
    label(to, _hm(to), notch: false);

    // Now line (hi-vis) with its mono label above.
    if (!now.isBefore(from) && !now.isAfter(to)) {
      final nx = x(now).clamp(1.0, w - 1.0).toDouble();
      canvas.drawRect(
        Rect.fromLTWH(nx - 1, 12, 2, 38),
        Paint()..color = nowColor,
      );
      final tp = TextPainter(
        text: TextSpan(text: 'now', style: nowStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final left = (nx - tp.width / 2).clamp(0.0, math.max(0.0, w - tp.width)).toDouble();
      tp.paint(canvas, Offset(left, math.max(0.0, 11 - tp.height)));
    }
  }

  @override
  bool shouldRepaint(covariant _ShiftRailPainter old) =>
      old.from != from ||
      old.to != to ||
      old.now != now ||
      old.start != start ||
      old.lateAt != lateAt ||
      !listEquals(old.ticks, ticks) ||
      old.track != track ||
      old.onTimeColor != onTimeColor ||
      old.lateColor != lateColor ||
      old.hatch != hatch ||
      old.nowColor != nowColor ||
      old.labelStyle != labelStyle ||
      old.nowStyle != nowStyle ||
      old.scaler != scaler;
}
