import 'package:flutter/material.dart';
import '../../models/student.dart';
import '../../models/attendance.dart';
import '../../models/session.dart';
import '../../services/firebase_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../utils/responsive_builder.dart';
import 'package:intl/intl.dart';

class AttendanceDashboard extends StatefulWidget {
  final List<Student> students;

  const AttendanceDashboard({
    super.key,
    required this.students,
  });

  @override
  State<AttendanceDashboard> createState() => _AttendanceDashboardState();
}

class _AttendanceDashboardState extends State<AttendanceDashboard> {
  DateTime _selectedDate = DateTime.now();
  ViewMode _viewMode = ViewMode.day;

  DateTime _startDate = DateTime.now().subtract(const Duration(days: 7));
  DateTime _endDate = DateTime.now();

  // Session filter: null means "all sessions".
  String? _sessionFilterId;
  List<Session> _sessions = [];
  bool _loadingSessions = true;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    try {
      final sessions = await FirebaseService.getSessions();
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _loadingSessions = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSessions = false);
    }
  }

  void _selectPreviousDay() {
    setState(() {
      _selectedDate = _selectedDate.subtract(const Duration(days: 1));
    });
  }

  void _selectNextDay() {
    final tomorrow = _selectedDate.add(const Duration(days: 1));
    if (tomorrow.isBefore(DateTime.now().add(const Duration(days: 1)))) {
      setState(() {
        _selectedDate = tomorrow;
      });
    }
  }

  void _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );

    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  void _setViewMode(ViewMode mode) {
    if (_viewMode == mode) return;
    setState(() => _viewMode = mode);
  }

  void _selectDateRange() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );

    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
      });
    }
  }

  List<Student> get _filteredStudents {
    if (_sessionFilterId == null) return widget.students;
    return widget.students
        .where((s) => s.sessionIds.contains(_sessionFilterId))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final String selectedDateFormatted = _viewMode == ViewMode.day
        ? DateFormat('EEE, MMM d, yyyy').format(_selectedDate)
        : '${DateFormat('MMM d').format(_startDate)} - ${DateFormat('MMM d, yyyy').format(_endDate)}';

    final students = _filteredStudents;

    int present = 0;
    int absent = 0;
    int late = 0;
    final int totalStudents = students.length;

    for (final student in students) {
      final filteredAttendance = student.attendanceHistory.where((a) {
        if (_viewMode == ViewMode.day) {
          return a.date.day == _selectedDate.day &&
              a.date.month == _selectedDate.month &&
              a.date.year == _selectedDate.year;
        } else {
          return a.date.isAfter(_startDate.subtract(const Duration(days: 1))) &&
              a.date.isBefore(_endDate.add(const Duration(days: 1)));
        }
      });

      for (final attendance in filteredAttendance) {
        switch (attendance.status) {
          case AttendanceStatus.present:
            present++;
            break;
          case AttendanceStatus.absent:
            absent++;
            break;
          case AttendanceStatus.late:
            late++;
            break;
          case AttendanceStatus.unknown:
            break;
        }
      }
    }

    final int totalRecorded = present + absent + late;
    final int missingRecords = _viewMode == ViewMode.day ? totalStudents - totalRecorded : 0;

    final bool isToday = _viewMode == ViewMode.day &&
        _selectedDate.day == DateTime.now().day &&
        _selectedDate.month == DateTime.now().month &&
        _selectedDate.year == DateTime.now().year;

    final s = Theme.of(context).colorScheme;
    // Single hue: ink = present, light orange = late, action orange = absent.
    final presentColor = s.onSurface;
    const lateColor = AppColors.orangeMid;
    const absentColor = AppColors.orangeAction;

    Widget navButton({
      required IconData icon,
      required String tooltip,
      required VoidCallback? onPressed,
    }) {
      return IconButton(
        icon: Icon(icon, size: 20),
        onPressed: onPressed,
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          foregroundColor: s.onSurface,
          backgroundColor: s.surfaceContainer,
          disabledBackgroundColor: s.surfaceContainer.withValues(alpha: 0.5),
          fixedSize: const Size(36, 36),
          minimumSize: const Size(36, 36),
          shape: const CircleBorder(),
        ),
      );
    }

    final membersWord = T.v.l(totalStudents == 1 ? T.v.member : T.v.members);
    final sessionFilter = _buildSessionFilter();

    return ZCard(
      padding: EdgeInsets.all(context.isMobile ? 14 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Attendance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: context.isMobile ? 15.5 : 16.5,
                    color: s.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  navButton(
                    icon: _viewMode == ViewMode.day ? Icons.calendar_today_outlined : Icons.date_range_outlined,
                    tooltip: _viewMode == ViewMode.day ? 'Select date' : 'Select date range',
                    onPressed: _viewMode == ViewMode.day ? _selectDate : _selectDateRange,
                  ),
                  if (_viewMode == ViewMode.day) ...[
                    const SizedBox(width: 6),
                    navButton(
                      icon: Icons.chevron_left,
                      tooltip: 'Previous day',
                      onPressed: _selectPreviousDay,
                    ),
                    const SizedBox(width: 6),
                    navButton(
                      icon: Icons.chevron_right,
                      tooltip: 'Next day',
                      onPressed: _selectedDate.isBefore(DateTime.now()) ? _selectNextDay : null,
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: isToday
                            ? 'Today · $selectedDateFormatted · '
                            : '$selectedDateFormatted · ',
                      ),
                      TextSpan(
                        text: '$totalStudents',
                        style: AppTheme.mono(
                          fontSize: context.isMobile ? 12 : 12.5,
                          color: zMeta(context),
                        ),
                      ),
                      TextSpan(text: ' $membersWord'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: zMeta(context),
                    fontSize: context.isMobile ? 12.5 : 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Day / Range toggle and the shift filter share one line.
          Row(
            children: [
              ZFilterChips(
                labels: const ['Day', 'Range'],
                selected: _viewMode == ViewMode.day ? 0 : 1,
                onSelected: (i) =>
                    _setViewMode(i == 0 ? ViewMode.day : ViewMode.range),
              ),
              if (sessionFilter != null) ...[
                const SizedBox(width: 10),
                Expanded(child: sessionFilter),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (_viewMode == ViewMode.day && missingRecords > 0)
            Builder(builder: (context) {
              final t = ZToneColors.of(context, ZTone.warn);
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: t.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: t.fg, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$missingRecords '
                        '${T.v.l(missingRecords == 1 ? T.v.member : T.v.members)} not recorded',
                        style: TextStyle(fontSize: 13.5, color: s.onSurface),
                      ),
                    ),
                  ],
                ),
              );
            }),
          LayoutBuilder(
            builder: (context, constraints) {
              // Phones: three one-line rows instead of three tall tiles.
              if (constraints.maxWidth < 520) {
                return Column(
                  children: [
                    _buildAttendanceRow('Present', present, totalStudents, presentColor, context),
                    Divider(height: 1, color: s.outlineVariant),
                    _buildAttendanceRow('Late', late, totalStudents, lateColor, context),
                    Divider(height: 1, color: s.outlineVariant),
                    _buildAttendanceRow('Absent', absent, totalStudents, absentColor, context),
                  ],
                );
              }

              final tiles = [
                _buildAttendanceIndicator('Present', present, totalStudents, presentColor, context),
                _buildAttendanceIndicator('Late', late, totalStudents, lateColor, context),
                _buildAttendanceIndicator('Absent', absent, totalStudents, absentColor, context),
              ];
              return Row(
                children: [
                  Expanded(child: tiles[0]),
                  const SizedBox(width: 10),
                  Expanded(child: tiles[1]),
                  const SizedBox(width: 10),
                  Expanded(child: tiles[2]),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// One-line status row used on narrow widths: dot · label · bar · count · %.
  Widget _buildAttendanceRow(
    String label,
    int count,
    int total,
    Color color,
    BuildContext context,
  ) {
    final double percentage = total > 0 ? count / total * 100 : 0;
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 60,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: s.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (percentage / 100).clamp(0, 1).toDouble(),
                backgroundColor: s.surfaceContainer,
                valueColor: AlwaysStoppedAnimation<Color>(color),
                minHeight: 6,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$count',
            style: AppTheme.mono(fontSize: 15, color: s.onSurface)
                .copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(
            width: 56,
            child: Text(
              '${percentage.toStringAsFixed(1)}%',
              textAlign: TextAlign.right,
              style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
            ),
          ),
        ],
      ),
    );
  }

  /// Shift filter (null when there is nothing to filter by).
  Widget? _buildSessionFilter() {
    if (_loadingSessions) {
      return const ClipRRect(
        borderRadius: BorderRadius.all(Radius.circular(99)),
        child: SizedBox(height: 4, child: LinearProgressIndicator()),
      );
    }
    if (_sessions.isEmpty) {
      return null;
    }
    return DropdownButtonFormField<String?>(
      initialValue: _sessions.any((s) => s.id == _sessionFilterId) ? _sessionFilterId : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: T.v.shift,
        prefixIcon: const Icon(Icons.event_note_outlined, size: 18),
        isDense: true,
      ),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text('All ${T.v.l(T.v.shifts)}')),
        ..._sessions.where((s) => s.id != null).map(
              (s) => DropdownMenuItem<String?>(
                value: s.id,
                child: Text(_sessionLabel(s), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
      ],
      onChanged: (v) => setState(() => _sessionFilterId = v),
    );
  }

  String _sessionLabel(Session s) {
    if (s.className != null && s.className!.isNotEmpty) return s.className!;
    if (s.teacherName != null && s.teacherName!.isNotEmpty) return s.teacherName!;
    return '${T.v.shift} ${s.id}';
  }

  Widget _buildAttendanceIndicator(
    String label,
    int count,
    int total,
    Color color,
    BuildContext context,
  ) {
    final double percentage = total > 0 ? count / total * 100 : 0;
    final s = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: s.onSurfaceVariant),
                ),
              ),
              Text(
                '${percentage.toStringAsFixed(1)}%',
                style: AppTheme.mono(fontSize: 12.5, color: zMeta(context)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '$count',
              style: AppTheme.mono(fontSize: 24, color: s.onSurface)
                  .copyWith(fontWeight: FontWeight.w600, height: 1.05),
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (percentage / 100).clamp(0, 1).toDouble(),
              backgroundColor: s.surfaceContainer,
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 7,
            ),
          ),
        ],
      ),
    );
  }
}

enum ViewMode {
  day,
  range,
}

class AttendanceData {
  final String status;
  final int count;
  final int total;
  final Color color;

  AttendanceData(this.status, this.count, this.total, this.color);
}
