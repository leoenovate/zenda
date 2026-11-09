import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/attendance.dart';
import '../../models/student.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/zenda_ui.dart';

/// Shows the attendance history dialog for one `students/` record (a
/// "member" on screen), used by admin screens.
///
/// Single-hue status: present = ink, late = orange tint, absent = solid
/// orange (no green / amber / red).
Future<void> showStudentAttendanceDialog(
  BuildContext context,
  Student student,
) {
  final colorScheme = Theme.of(context).colorScheme;
  final attendance = student.attendanceHistory;
  final present =
      attendance.where((a) => a.status == AttendanceStatus.present).length;
  final late =
      attendance.where((a) => a.status == AttendanceStatus.late).length;
  final absent =
      attendance.where((a) => a.status == AttendanceStatus.absent).length;
  final total = attendance.length;
  final screenW = MediaQuery.sizeOf(context).width;
  final dialogW = (screenW - 32).clamp(280.0, 560.0);
  final reg = (student.registrationNumber ?? '').trim();
  final meta = zMeta(context);

  String pct(int v) =>
      total == 0 ? '0%' : '${(v / total * 100).toStringAsFixed(0)}%';

  return showDialog(
    context: context,
    builder: (dialogCtx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: dialogW,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ZAvatar(student.name, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          student.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'Attendance'),
                              if (reg.isNotEmpty) ...[
                                const TextSpan(text: ' · '),
                                TextSpan(
                                  text: reg,
                                  style: AppTheme.mono(fontSize: 12, color: meta),
                                ),
                              ],
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: meta, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(dialogCtx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: total == 0
                    ? const ZEmpty(
                        icon: Icons.event_busy_outlined,
                        title: 'No records yet',
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _CountBox(
                                  value: present,
                                  label: 'Present · ${pct(present)}',
                                  tone: ZTone.good,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _CountBox(
                                  value: late,
                                  label: 'Late · ${pct(late)}',
                                  tone: ZTone.warn,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _CountBox(
                                  value: absent,
                                  label: 'Absent · ${pct(absent)}',
                                  tone: ZTone.bad,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _StackBar(
                            present: present,
                            late: late,
                            absent: absent,
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 360),
                            child: ZCard(
                              padding: EdgeInsets.zero,
                              radius: 12,
                              child: ListView.separated(
                                shrinkWrap: true,
                                itemCount: attendance.length,
                                separatorBuilder: (_, __) => Divider(
                                  height: 1,
                                  color: colorScheme.outlineVariant,
                                ),
                                itemBuilder: (_, i) => _AttendanceRow(
                                  key: ValueKey(
                                    'att-$i-${attendance[i].date.toIso8601String()}',
                                  ),
                                  record: attendance[i],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Count box in the shift board style: mono number over a label, filled
/// with the status tone (present = grey/ink, late = orange tint, absent =
/// solid orange).
class _CountBox extends StatelessWidget {
  final int value;
  final String label;
  final ZTone tone;

  const _CountBox({
    required this.value,
    required this.label,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final t = ZToneColors.of(context, tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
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
            style: AppTheme.mono(fontSize: 22, color: t.fg).copyWith(
              fontWeight: FontWeight.w600,
              height: 1.1,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: t.fg,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Proportion bar: present = ink, late = mid orange, absent = action orange.
class _StackBar extends StatelessWidget {
  final int present;
  final int late;
  final int absent;
  const _StackBar({
    required this.present,
    required this.late,
    required this.absent,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Semantics(
      label: '$present present, $late late, $absent absent',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 8,
          color: s.surfaceContainer,
          child: Row(
            children: [
              if (present > 0)
                Expanded(flex: present, child: ColoredBox(color: s.onSurface)),
              if (late > 0)
                Expanded(
                  flex: late,
                  child: const ColoredBox(color: AppColors.orangeMid),
                ),
              if (absent > 0)
                Expanded(
                  flex: absent,
                  child: const ColoredBox(color: AppColors.orangeAction),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttendanceRow extends StatelessWidget {
  final Attendance record;
  const _AttendanceRow({super.key, required this.record});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final d = record.date;
    final hasTime = d.hour != 0 || d.minute != 0;
    final (label, tone) = switch (record.status) {
      AttendanceStatus.present => ('Present', ZTone.good),
      AttendanceStatus.late => ('Late', ZTone.warn),
      AttendanceStatus.absent => ('Absent', ZTone.bad),
      _ => ('Unknown', ZTone.neutral),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              DateFormat('EEE d MMM yyyy').format(d),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: s.onSurface,
                fontWeight: FontWeight.w500,
                fontSize: 14,
              ),
            ),
          ),
          if (hasTime) ...[
            Text(
              DateFormat('HH:mm').format(d),
              style: AppTheme.mono(fontSize: 13, color: s.onSurface),
            ),
            const SizedBox(width: 10),
          ],
          ZTag(label, tone: tone),
        ],
      ),
    );
  }
}
