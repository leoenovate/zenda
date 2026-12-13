import 'package:flutter/material.dart';

import '../../services/shift_board_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import 'shift_rail.dart';

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The current shift at a glance: "Day shift · 06:00–14:00", time since
/// start in mono, On site / Late / Not in counts, a thin stacked bar and
/// the [ShiftRail].
class ShiftNowCard extends StatelessWidget {
  final ShiftBoard board;

  /// Moves the rail's "now" line and the "+22 min" counter.
  final DateTime? now;

  /// Optional: open the full roster.
  final VoidCallback? onTap;

  const ShiftNowCard({super.key, required this.board, this.now, this.onTap});

  /// "Day shift · 06:00–14:00" (name falls back to the vocabulary word).
  static String title(ShiftBoard board) {
    final name = (board.session.name ?? '').trim();
    final label = name.isEmpty ? T.v.shift : name;
    final start = board.startsAt;
    final end = board.endsAt;
    if (start == null) return label;
    return end == null
        ? '$label · ${_hm(start)}'
        : '$label · ${_hm(start)}–${_hm(end)}';
  }

  /// "+22 min" since start, "in 8 min" before it, "Ended" after the end.
  static String? since(ShiftBoard board, DateTime now) {
    final start = board.startsAt;
    if (start == null) return null;
    final end = board.endsAt;
    if (end != null && end.isAfter(start) && !now.isBefore(end)) return 'Ended';
    final d = now.difference(start);
    if (d.isNegative) return 'in ${_duration((-d.inSeconds / 60).ceil())}';
    return '+${_duration(d.inMinutes)}';
  }

  static String _duration(int minutes) => minutes < 60
      ? '$minutes min'
      : '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final n = now ?? DateTime.now();
    final elapsed = since(board, n);
    return ZCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  title(board),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: s.onSurface,
                  ),
                ),
              ),
              if (elapsed != null) ...[
                const SizedBox(width: 8),
                Text(
                  elapsed,
                  style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _CountBlock(
                  value: board.onSite,
                  label: 'On site',
                  tone: ZTone.good,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _CountBlock(
                  value: board.late,
                  label: 'Late',
                  tone: ZTone.warn,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _CountBlock(
                  value: board.notIn,
                  label: 'Not in',
                  tone: ZTone.bad,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _StackBar(board: board),
          const SizedBox(height: 10),
          ShiftRail(board: board, now: n),
        ],
      ),
    );
  }
}

/// Grey placeholder with the card's shape while the board loads.
class ShiftNowSkeleton extends StatelessWidget {
  const ShiftNowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainer;
    Widget block(double h, {double? width, double radius = 6}) => Container(
      height: h,
      width: width,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    return Semantics(
      label: 'Loading',
      child: ZCard(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            block(14, width: 180),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: block(52, radius: 8)),
                const SizedBox(width: 6),
                Expanded(child: block(52, radius: 8)),
                const SizedBox(width: 6),
                Expanded(child: block(52, radius: 8)),
              ],
            ),
            const SizedBox(height: 10),
            block(8, radius: 4),
            const SizedBox(height: 14),
            block(56, radius: 8),
          ],
        ),
      ),
    );
  }
}

/// One count: big mono number over a short label, tinted by [tone]
/// (on site = grey/basalt, late = orange tint, not in = solid orange).
class _CountBlock extends StatelessWidget {
  final int value;
  final String label;
  final ZTone tone;

  const _CountBlock({
    required this.value,
    required this.label,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final t = ZToneColors.of(context, tone);
    final labelColor =
        tone == ZTone.bad ? Colors.white.withValues(alpha: 0.9) : t.fg;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 7),
        decoration: BoxDecoration(
          color: t.bg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$value',
              maxLines: 1,
              style: AppTheme.mono(fontSize: 22, color: t.fg).copyWith(
                fontWeight: FontWeight.w600,
                height: 1.15,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: labelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thin stacked bar: on site (ink) · late (mid orange) · not in (orange).
class _StackBar extends StatelessWidget {
  final ShiftBoard board;
  const _StackBar({required this.board});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    Widget seg(int flex, Color c) => Expanded(
      flex: flex,
      child: ColoredBox(color: c, child: const SizedBox.expand()),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 8,
          child: ColoredBox(
            color: s.surfaceContainer,
            child: board.total == 0
                ? const SizedBox.expand()
                : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (board.onSite > 0) seg(board.onSite, s.onSurface),
                    if (board.late > 0) seg(board.late, AppColors.orangeMid),
                    if (board.notIn > 0)
                      seg(board.notIn, AppColors.orangeAction),
                  ],
                ),
          ),
        ),
      ),
    );
  }
}
