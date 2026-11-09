import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../widgets/z_loading.dart';

import '../models/attendance.dart';
import '../models/school.dart';
import '../models/session.dart';
import '../models/student.dart';
import '../services/auth_service.dart';
import '../services/firebase_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../utils/responsive_builder.dart';
import '../widgets/theme/theme_switcher.dart';

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports'),
        actions: const [ThemeSwitcher()],
      ),
      body: const ReportsView(),
    );
  }
}

class ReportsView extends StatefulWidget {
  const ReportsView({super.key});

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> {
  _ReportRange _selectedRange = _ReportRange.thirtyDays;
  _ReportsSnapshot? _snapshot;
  bool _isLoading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final currentSession =
          AuthService.currentSession ?? await AuthService.restoreSession();
      final isOwner = currentSession?.role == UserRole.systemOwner;
      final scopedSchoolId = isOwner ? null : currentSession?.schoolId;

      if (!isOwner && (scopedSchoolId == null || scopedSchoolId.isEmpty)) {
        throw Exception(
          'No ${T.v.l(T.v.org)} linked to this account.',
        );
      }

      final coreResults = await Future.wait([
        FirebaseService.getStudents(),
        FirebaseService.getSessions(schoolId: scopedSchoolId),
      ]);

      final students = coreResults[0] as List<Student>;
      final sessions = coreResults[1] as List<Session>;

      List<School> schools = const [];
      if (isOwner) {
        try {
          schools = await FirebaseService.getSchools();
        } catch (_) {
          schools = const [];
        }
      }

      List<Map<String, dynamic>> recentActivity = const [];
      try {
        recentActivity = await FirebaseService.getRecentActivity(limit: 18);
      } catch (_) {
        recentActivity = const [];
      }

      if (!mounted) return;
      setState(() {
        _snapshot = _ReportsSnapshot(
          students: students,
          sessions: sessions,
          schools: schools,
          recentActivity: recentActivity,
        );
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Failed to load reports: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const ZLoading();

    if (_snapshot == null) {
      return Center(
        child: Padding(
          padding: context.screenPadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ZEmpty(
                  icon: Icons.insights_rounded,
                  title: 'Reports unavailable',
                  action: ElevatedButton.icon(
                    onPressed: _loadData,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                  ),
                ),
                if (_loadError != null) ...[
                  const SizedBox(height: 10),
                  _buildSoftWarning(_loadError!),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final metrics = _buildMetrics(_snapshot!, _selectedRange);

    return RefreshIndicator(
      onRefresh: _loadData,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final spacing = context.isMobile ? 12.0 : 14.0;
          final padding = context.screenPadding;
          final innerWidth =
              constraints.maxWidth - padding.horizontal;
          final twoColumns = innerWidth >= 880;
          final cardWidth =
              twoColumns ? (innerWidth - spacing) / 2 : innerWidth;

          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ZPageHeader(
                  title: 'Attendance',
                  actions: [
                    OutlinedButton.icon(
                      onPressed: _loadData,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Refresh'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ZFilterChips(
                  labels: [for (final r in _ReportRange.values) r.label],
                  selected: _ReportRange.values.indexOf(_selectedRange),
                  onSelected: (i) {
                    final range = _ReportRange.values[i];
                    if (_selectedRange == range) return;
                    setState(() => _selectedRange = range);
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  '${DateFormat('MMM d').format(metrics.start)} – ${DateFormat('MMM d, y').format(metrics.end)}',
                  style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
                ),
                const SizedBox(height: 12),
                _buildKpiGrid(metrics),
                SizedBox(height: spacing),
                Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    SizedBox(
                      width: cardWidth,
                      child: _buildAttendanceMixCard(metrics),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: _buildDailyMixCard(metrics),
                    ),
                    SizedBox(width: cardWidth, child: _buildTrendCard(metrics)),
                    SizedBox(
                      width: cardWidth,
                      child: _buildSessionsFlowCard(metrics),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: _buildWeekdayRhythmCard(metrics),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: _buildSchoolShareCard(metrics),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: _buildSessionLoadCard(metrics),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: _buildHeatmapCard(metrics),
                    ),
                    SizedBox(
                      width: twoColumns ? innerWidth : cardWidth,
                      child: _buildRecentSessionsCard(metrics),
                    ),
                  ],
                ),
                if (_loadError != null) ...[
                  SizedBox(height: spacing),
                  _buildSoftWarning(_loadError!),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  _ReportMetrics _buildMetrics(_ReportsSnapshot snapshot, _ReportRange range) {
    final today = _dateOnly(DateTime.now());
    final start = today.subtract(Duration(days: range.days - 1));
    final days = List<DateTime>.generate(
      range.days,
      (index) => _dateOnly(start.add(Duration(days: index))),
    );

    final attendanceByDay = <DateTime, _DailyAttendancePoint>{
      for (final day in days) day: _DailyAttendancePoint(day),
    };

    for (final student in snapshot.students) {
      for (final record in student.attendanceHistory) {
        final day = _dateOnly(record.date);
        final bucket = attendanceByDay[day];
        if (bucket == null) continue;
        bucket.add(record.status);
      }
    }

    final sessionCountByDay = <DateTime, int>{for (final day in days) day: 0};
    final sessionsInRange = <Session>[];
    for (final session in snapshot.sessions) {
      final day = _dateOnly(session.date);
      if (day.isBefore(start) || day.isAfter(today)) continue;
      sessionsInRange.add(session);
      sessionCountByDay.update(day, (value) => value + 1, ifAbsent: () => 1);
    }

    final attendanceTimeline = [for (final day in days) attendanceByDay[day]!];
    final sessionTimeline = [
      for (final day in days)
        _DailySessionPoint(day, sessionCountByDay[day] ?? 0),
    ];

    final present = attendanceTimeline.fold<int>(
      0,
      (total, day) => total + day.present,
    );
    final late = attendanceTimeline.fold<int>(
      0,
      (total, day) => total + day.late,
    );
    final absent = attendanceTimeline.fold<int>(
      0,
      (total, day) => total + day.absent,
    );
    final totalAttendanceRecords = present + late + absent;

    final attendanceRate =
        totalAttendanceRecords == 0
            ? 0.0
            : ((present + late) / totalAttendanceRecords) * 100;
    final onTimeRate =
        totalAttendanceRecords == 0
            ? 0.0
            : (present / totalAttendanceRecords) * 100;

    final totalAssignments = snapshot.students.fold<int>(
      0,
      (sum, student) => sum + student.sessionIds.length,
    );

    final sessionLoads =
        snapshot.sessions.where((session) => session.id != null).map((session) {
          final count =
              snapshot.students.where((student) {
                return student.sessionIds.contains(session.id);
              }).length;
          return _SessionLoadPoint(session: session, count: count);
        }).toList();

    final hasStudentMappings = sessionLoads.any((entry) => entry.count > 0);
    final topSessionLoads =
        (hasStudentMappings
              ? sessionLoads.where((entry) => entry.count > 0).toList()
              : sessionLoads)
          ..sort((a, b) {
            final countDiff = b.count.compareTo(a.count);
            if (countDiff != 0) return countDiff;
            return b.session.date.compareTo(a.session.date);
          });

    final schoolNamesById = <String, String>{
      for (final school in snapshot.schools)
        if (school.id != null) school.id!: school.name,
    };
    final weekdayRhythm = <_WeekdayRhythmPoint>[
      _WeekdayRhythmPoint(1, 'Mon'),
      _WeekdayRhythmPoint(2, 'Tue'),
      _WeekdayRhythmPoint(3, 'Wed'),
      _WeekdayRhythmPoint(4, 'Thu'),
      _WeekdayRhythmPoint(5, 'Fri'),
      _WeekdayRhythmPoint(6, 'Sat'),
      _WeekdayRhythmPoint(7, 'Sun'),
    ];
    final weekdayById = <int, _WeekdayRhythmPoint>{
      for (final point in weekdayRhythm) point.weekday: point,
    };
    for (final point in attendanceTimeline) {
      weekdayById[point.date.weekday]?.addAttendance(point);
    }
    for (final point in sessionTimeline) {
      weekdayById[point.date.weekday]?.sessions += point.count;
    }
    final sessionCountBySchool = <String, int>{};
    for (final session in sessionsInRange) {
      final schoolId = session.schoolId.trim();
      final key = schoolId.isEmpty ? 'unassigned' : schoolId;
      sessionCountBySchool.update(key, (value) => value + 1, ifAbsent: () => 1);
    }
    final allSchoolFlows =
        sessionCountBySchool.entries
            .map(
              (entry) => _SchoolSessionPoint(
                label:
                    schoolNamesById[entry.key] ??
                    (entry.key == 'unassigned'
                        ? 'Unassigned ${T.v.l(T.v.org)}'
                        : '${T.v.org} ${entry.key.substring(0, math.min(4, entry.key.length)).toUpperCase()}'),
                count: entry.value,
              ),
            )
            .toList()
          ..sort((a, b) => b.count.compareTo(a.count));
    final schoolShares =
        allSchoolFlows.length <= 5
            ? allSchoolFlows
            : [
              ...allSchoolFlows.take(4),
              _SchoolSessionPoint(
                label: 'Other ${T.v.l(T.v.orgs)}',
                count: allSchoolFlows
                    .skip(4)
                    .fold<int>(0, (sum, item) => sum + item.count),
              ),
            ];
    final schoolSessionTotal = sessionCountBySchool.values.fold<int>(
      0,
      (sum, count) => sum + count,
    );

    final activitySuccessRate =
        snapshot.recentActivity.isEmpty
            ? null
            : snapshot.recentActivity
                    .where((item) => item['success'] == true)
                    .length /
                snapshot.recentActivity.length *
                100;

    return _ReportMetrics(
      range: range,
      start: start,
      end: today,
      totalStudents: snapshot.students.length,
      present: present,
      late: late,
      absent: absent,
      totalAttendanceRecords: totalAttendanceRecords,
      attendanceRate: attendanceRate,
      onTimeRate: onTimeRate,
      attendanceTimeline: attendanceTimeline,
      sessionTimeline: sessionTimeline,
      sessionsInRange: sessionsInRange.length,
      sessionsToday:
          snapshot.sessions.where((session) {
            return _isSameDay(session.date, today);
          }).length,
      activeSessions:
          snapshot.sessions.where((session) => session.isActive).length,
      totalAssignments: totalAssignments,
      averageAssignmentsPerStudent:
          snapshot.students.isEmpty
              ? 0.0
              : totalAssignments / snapshot.students.length,
      averageSessionsPerDay:
          sessionsInRange.isEmpty ? 0.0 : sessionsInRange.length / range.days,
      weekdayRhythm: weekdayRhythm,
      schoolCount: math.max(1, sessionCountBySchool.length),
      topSessionLoads: topSessionLoads.take(5).toList(),
      schoolFlows: allSchoolFlows.take(4).toList(),
      schoolShares: schoolShares,
      schoolSessionTotal: schoolSessionTotal,
      recentSessions: snapshot.sessions.take(6).toList(),
      activitySuccessRate: activitySuccessRate,
      recentActivityCount: snapshot.recentActivity.length,
      hasSessionMappings: hasStudentMappings,
    );
  }

  // ---------------------------------------------------------------------------
  // Single-hue chart palette (Shift board): present / on time = ink, late =
  // light orange, absent = action orange, tracks = surfaceContainer. The
  // attendance rate (present + late) is a neutral grey line above on time.
  // ---------------------------------------------------------------------------

  Color get _presentColor => Theme.of(context).colorScheme.onSurface;
  Color get _lateColor => AppColors.orangeMid;
  Color get _absentColor => AppColors.orangeAction;
  Color get _attendanceLineColor => zMeta(context);
  Color get _onTimeLineColor => Theme.of(context).colorScheme.onSurface;

  FlLine _gridLine(double _) => FlLine(
    color: Theme.of(context).colorScheme.outlineVariant,
    strokeWidth: 1,
    dashArray: const [4, 4],
  );

  TextStyle get _axisStyle => AppTheme.mono(fontSize: 11, color: zMeta(context));

  /// Numbers in Plex Mono.
  TextStyle _num(double size, {Color? color}) => AppTheme.mono(
    fontSize: size,
    color: color ?? Theme.of(context).colorScheme.onSurface,
  ).copyWith(fontWeight: FontWeight.w600, height: 1.1);

  Widget _buildKpiGrid(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    final hasBiometric = metrics.activitySuccessRate != null;
    final items = <(String, String)>[
      ('On time', '${metrics.onTimeRate.toStringAsFixed(0)}%'),
      ('Active ${T.v.l(T.v.shifts)}', '${metrics.activeSessions}'),
      ('Logs', '${metrics.totalAttendanceRecords}'),
      hasBiometric
          ? ('Scan success', '${metrics.activitySuccessRate!.toStringAsFixed(0)}%')
          : ('${T.v.shift} links', '${metrics.totalAssignments}'),
    ];
    return ZCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth < 520 ? 2 : 4;
          const gap = 12.0;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: 14,
            children: [
              for (final item in items)
                SizedBox(
                  width: w,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(item.$2, style: _num(22)),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAttendanceMixCard(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    final total = metrics.totalAttendanceRecords;
    final sections =
        total == 0
            ? [
              PieChartSectionData(
                value: 1,
                color: scheme.surfaceContainer,
                radius: 18,
                showTitle: false,
              ),
            ]
            : [
              PieChartSectionData(
                value: metrics.present.toDouble(),
                color: _presentColor,
                radius: 18,
                showTitle: false,
              ),
              PieChartSectionData(
                value: metrics.late.toDouble(),
                color: _lateColor,
                radius: 18,
                showTitle: false,
              ),
              PieChartSectionData(
                value: metrics.absent.toDouble(),
                color: _absentColor,
                radius: 18,
                showTitle: false,
              ),
            ];

    return _buildReportCard(
      title: 'Attendance mix',
      meta: '$total logs',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final vertical = constraints.maxWidth < 400;
          final chart = SizedBox(
            height: 170,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    centerSpaceRadius: 58,
                    sectionsSpace: 2,
                    startDegreeOffset: -90,
                    sections: sections,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${metrics.attendanceRate.toStringAsFixed(0)}%',
                      style: _num(26),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Attendance',
                      style: TextStyle(color: zMeta(context), fontSize: 12.5),
                    ),
                  ],
                ),
              ],
            ),
          );

          final legend = Column(
            children: [
              _buildLegendTile(
                label: 'Present',
                count: metrics.present,
                total: total,
                color: _presentColor,
              ),
              _buildLegendTile(
                label: 'Late',
                count: metrics.late,
                total: total,
                color: _lateColor,
              ),
              _buildLegendTile(
                label: 'Absent',
                count: metrics.absent,
                total: total,
                color: _absentColor,
                last: true,
              ),
            ],
          );

          if (vertical) {
            return Column(
              children: [chart, const SizedBox(height: 12), legend],
            );
          }

          return Row(
            children: [
              Expanded(child: chart),
              const SizedBox(width: 16),
              Expanded(child: legend),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDailyMixCard(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    final points =
        metrics.attendanceTimeline.length > 10
            ? metrics.attendanceTimeline.sublist(
              metrics.attendanceTimeline.length - 10,
            )
            : metrics.attendanceTimeline;
    final maxCount = points.fold<int>(
      0,
      (maxValue, point) => math.max(maxValue, point.total),
    );
    final maxY = math.max(4.0, maxCount.toDouble() + 2);

    return _buildReportCard(
      title: 'Daily mix',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (maxCount == 0)
            _buildEmptyChartPlaceholder(
              icon: Icons.stacked_bar_chart_rounded,
              text: 'No data yet',
            )
          else
            SizedBox(
              height: 180,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: _gridLine,
                  ),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(enabled: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (value, meta) {
                          if (value % 1 != 0) return const SizedBox.shrink();
                          return Text(
                            value.toInt().toString(),
                            style: _axisStyle,
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 || index >= points.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              DateFormat('E').format(points[index].date),
                              style: _axisStyle,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups:
                      points.asMap().entries.map((entry) {
                        final point = entry.value;
                        final presentY = point.present.toDouble();
                        final lateY = (point.present + point.late).toDouble();
                        final totalY = point.total.toDouble();
                        return BarChartGroupData(
                          x: entry.key,
                          barRods: [
                            BarChartRodData(
                              toY: totalY,
                              width: 16,
                              color: scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(5),
                              backDrawRodData: BackgroundBarChartRodData(
                                show: true,
                                toY: maxY,
                                color: scheme.surfaceContainer,
                              ),
                              rodStackItems:
                                  totalY == 0
                                      ? const []
                                      : [
                                        BarChartRodStackItem(
                                          0,
                                          presentY,
                                          _presentColor,
                                        ),
                                        BarChartRodStackItem(
                                          presentY,
                                          lateY,
                                          _lateColor,
                                        ),
                                        BarChartRodStackItem(
                                          lateY,
                                          totalY,
                                          _absentColor,
                                        ),
                                      ],
                            ),
                          ],
                        );
                      }).toList(),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _buildLineLegend(color: _presentColor, label: 'Present'),
              _buildLineLegend(color: _lateColor, label: 'Late'),
              _buildLineLegend(color: _absentColor, label: 'Absent'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTrendCard(_ReportMetrics metrics) {
    final linePoints = metrics.attendanceTimeline;
    final titleInterval = math.max(1, linePoints.length ~/ 6);

    return _buildReportCard(
      title: 'Attendance trend',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 180,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: 100,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: 25,
                  getDrawingHorizontalLine: _gridLine,
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      interval: 25,
                      getTitlesWidget: (value, meta) {
                        return Text('${value.toInt()}%', style: _axisStyle);
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      interval: titleInterval.toDouble(),
                      getTitlesWidget: (value, meta) {
                        final index = value.toInt();
                        if (index < 0 || index >= linePoints.length) {
                          return const SizedBox.shrink();
                        }
                        if (index % titleInterval != 0 &&
                            index != linePoints.length - 1) {
                          return const SizedBox.shrink();
                        }
                        final label = DateFormat(
                          linePoints.length > 21 ? 'MMM d' : 'E',
                        ).format(linePoints[index].date);
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(label, style: _axisStyle),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: const LineTouchData(enabled: false),
                lineBarsData: [
                  LineChartBarData(
                    spots:
                        linePoints.asMap().entries.map((entry) {
                          return FlSpot(
                            entry.key.toDouble(),
                            entry.value.attendanceRate,
                          );
                        }).toList(),
                    isCurved: true,
                    preventCurveOverShooting: true,
                    color: _attendanceLineColor,
                    barWidth: 2,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: false),
                  ),
                  LineChartBarData(
                    spots:
                        linePoints.asMap().entries.map((entry) {
                          return FlSpot(
                            entry.key.toDouble(),
                            entry.value.onTimeRate,
                          );
                        }).toList(),
                    isCurved: true,
                    preventCurveOverShooting: true,
                    color: _onTimeLineColor,
                    barWidth: 2.5,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      color: _onTimeLineColor.withValues(alpha: 0.06),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _buildLineLegend(color: _onTimeLineColor, label: 'On time'),
              _buildLineLegend(color: _attendanceLineColor, label: 'Attendance'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSessionsFlowCard(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    final visibleTimeline =
        metrics.sessionTimeline.length > 14
            ? metrics.sessionTimeline.sublist(
              metrics.sessionTimeline.length - 14,
            )
            : metrics.sessionTimeline;
    final maxCount = visibleTimeline.fold<int>(
      0,
      (maxValue, point) => math.max(maxValue, point.count),
    );
    final maxY = math.max(4.0, maxCount.toDouble() + 1);

    return _buildReportCard(
      title: '${T.v.shift} flow',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _buildMiniMetric(
                label: T.v.shifts,
                value: '${metrics.sessionsInRange}',
              ),
              _buildMiniMetric(
                label: 'Today',
                value: '${metrics.sessionsToday}',
              ),
              _buildMiniMetric(
                label: 'Avg / day',
                value: metrics.averageSessionsPerDay.toStringAsFixed(1),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 170,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                alignment: BarChartAlignment.spaceAround,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(enabled: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (value, meta) {
                        if (value % 1 != 0) return const SizedBox.shrink();
                        return Text(
                          value.toInt().toString(),
                          style: _axisStyle,
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (value, meta) {
                        final index = value.toInt();
                        if (index < 0 || index >= visibleTimeline.length) {
                          return const SizedBox.shrink();
                        }
                        final point = visibleTimeline[index];
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            DateFormat(
                              visibleTimeline.length > 10 ? 'd' : 'E',
                            ).format(point.date),
                            style: _axisStyle,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups:
                    visibleTimeline.asMap().entries.map((entry) {
                      return BarChartGroupData(
                        x: entry.key,
                        barRods: [
                          BarChartRodData(
                            toY: entry.value.count.toDouble(),
                            width: 14,
                            borderRadius: BorderRadius.circular(4),
                            color: scheme.onSurface,
                            backDrawRodData: BackgroundBarChartRodData(
                              show: true,
                              toY: maxY,
                              color: scheme.surfaceContainer,
                            ),
                          ),
                        ],
                      );
                    }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayRhythmCard(_ReportMetrics metrics) {
    final points = metrics.weekdayRhythm;
    final attendanceDays = points.where((point) => point.volume > 0).toList();

    return _buildReportCard(
      title: 'Weekday rhythm',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (attendanceDays.isEmpty)
            _buildEmptyChartPlaceholder(
              icon: Icons.bar_chart_rounded,
              text: 'No data yet',
            )
          else
            SizedBox(
              height: 180,
              child: BarChart(
                BarChartData(
                  minY: 0,
                  maxY: 100,
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 25,
                    getDrawingHorizontalLine: _gridLine,
                  ),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(enabled: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        interval: 25,
                        getTitlesWidget: (value, meta) {
                          return Text('${value.toInt()}%', style: _axisStyle);
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 || index >= points.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(points[index].label, style: _axisStyle),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups:
                      points.asMap().entries.map((entry) {
                        final point = entry.value;
                        return BarChartGroupData(
                          x: entry.key,
                          barsSpace: 4,
                          barRods: [
                            BarChartRodData(
                              toY: point.attendanceRate,
                              width: 9,
                              color: _attendanceLineColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            BarChartRodData(
                              toY: point.onTimeRate,
                              width: 9,
                              color: _onTimeLineColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ],
                        );
                      }).toList(),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _buildLineLegend(color: _attendanceLineColor, label: 'Attendance'),
              _buildLineLegend(color: _onTimeLineColor, label: 'On time'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSchoolShareCard(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    final shares = metrics.schoolShares;
    final total = metrics.schoolSessionTotal;
    // One hue: ink at falling strengths (orange is reserved for late/absent).
    final palette = [
      for (final a in const [1.0, 0.68, 0.44, 0.28, 0.16])
        scheme.onSurface.withValues(alpha: a),
    ];

    return _buildReportCard(
      title: '${T.v.org} share',
      meta: '$total ${T.v.l(total == 1 ? T.v.shift : T.v.shifts)}',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final vertical = constraints.maxWidth < 400;
          final chart = SizedBox(
            height: 170,
            child:
                total == 0
                    ? _buildEmptyChartPlaceholder(
                      icon: Icons.pie_chart_outline_rounded,
                      text: 'No data yet',
                    )
                    : Stack(
                      alignment: Alignment.center,
                      children: [
                        PieChart(
                          PieChartData(
                            centerSpaceRadius: 58,
                            sectionsSpace: 2,
                            startDegreeOffset: -90,
                            sections:
                                shares.asMap().entries.map((entry) {
                                  return PieChartSectionData(
                                    value: entry.value.count.toDouble(),
                                    color: palette[entry.key % palette.length],
                                    radius: 18,
                                    showTitle: false,
                                  );
                                }).toList(),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${metrics.schoolCount}',
                              style: _num(26),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              T.v.l(
                                metrics.schoolCount == 1 ? T.v.org : T.v.orgs,
                              ),
                              style: TextStyle(
                                color: zMeta(context),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
          );

          final legend = Column(
            children:
                shares.asMap().entries.map((entry) {
                  final share = entry.value;
                  return _buildLegendTile(
                    label: share.label,
                    count: share.count,
                    total: total,
                    color: palette[entry.key % palette.length],
                    last: entry.key == shares.length - 1,
                  );
                }).toList(),
          );

          if (vertical || total == 0) {
            return Column(
              children: [
                chart,
                if (shares.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  legend,
                ],
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: chart),
              const SizedBox(width: 16),
              Expanded(child: legend),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSessionLoadCard(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    final maxCount = metrics.topSessionLoads.fold<int>(
      0,
      (maxValue, item) => math.max(maxValue, item.count),
    );

    Widget bar(double value, Color color) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: LinearProgressIndicator(
          value: value.clamp(0.0, 1.0).toDouble(),
          minHeight: 7,
          backgroundColor: scheme.surfaceContainer,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      );
    }

    return _buildReportCard(
      title: '${T.v.shift} load',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _buildMiniMetric(
                label: 'Assignments',
                value: '${metrics.totalAssignments}',
              ),
              _buildMiniMetric(
                label: 'Per ${T.v.l(T.v.member)}',
                value: metrics.averageAssignmentsPerStudent.toStringAsFixed(1),
              ),
              _buildMiniMetric(
                label: T.v.orgs,
                value: '${metrics.schoolCount}',
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (metrics.topSessionLoads.isEmpty)
            _buildEmptyChartPlaceholder(
              icon: Icons.event_busy_outlined,
              text: 'No ${T.v.l(T.v.shifts)} yet',
            )
          else
            Column(
              children:
                  metrics.topSessionLoads.asMap().entries.map((e) {
                    final entry = e.value;
                    final progress =
                        maxCount == 0 ? 0.0 : entry.count / maxCount;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Expanded(
                                child: Text(
                                  _sessionLabel(entry.session),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14.5,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${entry.count}',
                                      style: _num(13.5),
                                    ),
                                    TextSpan(
                                      text:
                                          ' ${T.v.l(entry.count == 1 ? T.v.member : T.v.members)}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: zMeta(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          bar(progress, scheme.onSurface),
                          const SizedBox(height: 6),
                          Text(
                            _sessionMeta(entry.session),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: zMeta(context),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
            ),
          if (metrics.schoolFlows.isNotEmpty) ...[
            Divider(height: 24, color: scheme.outlineVariant),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'By ${T.v.l(T.v.org)}',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                ZCount(metrics.schoolFlows.length),
                const SizedBox(width: 10),
                Text(
                  T.v.shifts,
                  style: TextStyle(fontSize: 12.5, color: zMeta(context)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...metrics.schoolFlows.asMap().entries.map((e) {
              final entry = e.value;
              final topSchoolCount = metrics.schoolFlows.first.count;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            entry.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 44,
                          child: Text(
                            '${entry.count}',
                            textAlign: TextAlign.right,
                            style: _num(15),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    bar(
                      topSchoolCount == 0 ? 0.0 : entry.count / topSchoolCount,
                      scheme.onSurface,
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildHeatmapCard(_ReportMetrics metrics) {
    final points =
        metrics.attendanceTimeline.length > 14
            ? metrics.attendanceTimeline.sublist(
              metrics.attendanceTimeline.length - 14,
            )
            : metrics.attendanceTimeline;

    return _buildReportCard(
      title: 'Heatmap',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns =
              constraints.maxWidth >= 640
                  ? 7
                  : constraints.maxWidth >= 420
                  ? 4
                  : 3;
          const gap = 8.0;
          final tileWidth =
              (constraints.maxWidth - (gap * (columns - 1))) / columns;

          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children:
                points.map((point) {
                  return SizedBox(
                    width: tileWidth,
                    child: _buildHeatTile(point),
                  );
                }).toList(),
          );
        },
      ),
    );
  }

  Widget _buildRecentSessionsCard(_ReportMetrics metrics) {
    final scheme = Theme.of(context).colorScheme;
    return _buildReportCard(
      title: 'Recent ${T.v.l(T.v.shifts)}',
      padChild: false,
      child:
          metrics.recentSessions.isEmpty
              ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: _buildEmptyChartPlaceholder(
                  icon: Icons.event_note_outlined,
                  text: 'No ${T.v.l(T.v.shifts)} yet',
                ),
              )
              : Column(
                children: [
                  for (var i = 0; i < metrics.recentSessions.length; i++) ...[
                    Divider(height: 1, color: scheme.outlineVariant),
                    _buildRecentSessionRow(metrics.recentSessions[i]),
                  ],
                ],
              ),
    );
  }

  Widget _buildRecentSessionRow(Session session) {
    return ZListRow(
      leading: ZDateBox(session.date),
      title: _sessionLabel(session),
      subtitle: _sessionMeta(session, withDate: false),
      trailing: ZTag(
        session.isActive ? 'Active' : 'Ended',
        tone: session.isActive ? ZTone.good : ZTone.neutral,
      ),
    );
  }

  Widget _buildReportCard({
    required String title,
    required Widget child,
    String? meta,
    bool padChild = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final pad = context.isMobile ? 14.0 : 16.0;
    return ZCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (meta != null) ...[
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          meta,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: zMeta(context),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (padChild)
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 4, pad, pad),
              child: child,
            )
          else
            child,
        ],
      ),
    );
  }

  Widget _buildLegendTile({
    required String label,
    required int count,
    required int total,
    required Color color,
    bool last = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final percentage = total == 0 ? 0.0 : (count / total) * 100;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border:
            last
                ? null
                : Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: 14,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: AppTheme.mono(fontSize: 12.5, color: zMeta(context)),
          ),
          SizedBox(
            width: 52,
            child: Text(
              '${percentage.toStringAsFixed(0)}%',
              textAlign: TextAlign.right,
              style: _num(14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineLegend({
    required Color color,
    required String label,
    bool dashed = false,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dashed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(width: 2),
                Container(
                  width: 5,
                  height: 3,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ],
          )
        else
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(fontSize: 12.5, color: zMeta(context)),
        ),
      ],
    );
  }

  Widget _buildMiniMetric({required String label, required String value}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: _num(20)),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: zMeta(context), fontSize: 12.5)),
      ],
    );
  }

  Widget _buildHeatTile(_DailyAttendancePoint point) {
    final scheme = Theme.of(context).colorScheme;
    final empty = point.total == 0;
    final intensity =
        empty ? 0.0 : (point.attendanceRate / 100).clamp(0.0, 1.0).toDouble();
    // One hue: higher attendance = darker ink (orange stays for late/absent).
    final tileColor =
        empty
            ? scheme.surfaceContainer
            : Color.lerp(scheme.surfaceContainer, scheme.onSurface, intensity) ??
                scheme.surfaceContainer;
    final onFill = intensity > 0.55;
    final textColor = onFill ? scheme.surface : scheme.onSurface;
    final subColor =
        onFill ? scheme.surface.withValues(alpha: 0.8) : zMeta(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      decoration: BoxDecoration(
        color: tileColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            DateFormat('EEE d MMM').format(point.date),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: subColor,
              fontWeight: FontWeight.w500,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              empty ? '—' : '${point.attendanceRate.toStringAsFixed(0)}%',
              style: _num(19, color: textColor),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            empty ? 'No logs' : '${point.total} logs',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.mono(fontSize: 11, color: subColor),
          ),
        ],
      ),
    );
  }

  Widget _buildSoftWarning(String message) {
    final scheme = Theme.of(context).colorScheme;
    final t = ZToneColors.of(context, ZTone.warn);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: t.fg, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: scheme.onSurface, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChartPlaceholder({
    required IconData icon,
    required String text,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ZIconBox(icon, size: 38),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13.5),
          ),
        ],
      ),
    );
  }

  String _sessionLabel(Session session) {
    if (session.className != null && session.className!.trim().isNotEmpty) {
      return session.className!;
    }
    if (session.teacherName != null && session.teacherName!.trim().isNotEmpty) {
      return session.teacherName!;
    }
    if (session.id != null && session.id!.isNotEmpty) {
      final end = math.min(6, session.id!.length);
      return '${T.v.shift} ${session.id!.substring(0, end).toUpperCase()}';
    }
    return T.v.shift;
  }

  String _sessionMeta(Session session, {bool withDate = true}) {
    final parts = <String>[
      if (withDate) DateFormat('EEE, MMM d').format(session.date),
      if (session.startTime != null || session.endTime != null)
        '${session.startTime ?? '--'}–${session.endTime ?? '--'}',
      if (session.teacherName != null && session.teacherName!.trim().isNotEmpty)
        session.teacherName!.trim(),
    ];
    return parts.join(' · ');
  }

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

enum _ReportRange {
  sevenDays(7, '7 days'),
  thirtyDays(30, '30 days'),
  ninetyDays(90, '90 days');

  const _ReportRange(this.days, this.label);

  final int days;
  final String label;
}

class _ReportsSnapshot {
  const _ReportsSnapshot({
    required this.students,
    required this.sessions,
    required this.schools,
    required this.recentActivity,
  });

  final List<Student> students;
  final List<Session> sessions;
  final List<School> schools;
  final List<Map<String, dynamic>> recentActivity;
}

class _ReportMetrics {
  const _ReportMetrics({
    required this.range,
    required this.start,
    required this.end,
    required this.totalStudents,
    required this.present,
    required this.late,
    required this.absent,
    required this.totalAttendanceRecords,
    required this.attendanceRate,
    required this.onTimeRate,
    required this.attendanceTimeline,
    required this.sessionTimeline,
    required this.sessionsInRange,
    required this.sessionsToday,
    required this.activeSessions,
    required this.totalAssignments,
    required this.averageAssignmentsPerStudent,
    required this.averageSessionsPerDay,
    required this.weekdayRhythm,
    required this.schoolCount,
    required this.topSessionLoads,
    required this.schoolFlows,
    required this.schoolShares,
    required this.schoolSessionTotal,
    required this.recentSessions,
    required this.activitySuccessRate,
    required this.recentActivityCount,
    required this.hasSessionMappings,
  });

  final _ReportRange range;
  final DateTime start;
  final DateTime end;
  final int totalStudents;
  final int present;
  final int late;
  final int absent;
  final int totalAttendanceRecords;
  final double attendanceRate;
  final double onTimeRate;
  final List<_DailyAttendancePoint> attendanceTimeline;
  final List<_DailySessionPoint> sessionTimeline;
  final int sessionsInRange;
  final int sessionsToday;
  final int activeSessions;
  final int totalAssignments;
  final double averageAssignmentsPerStudent;
  final double averageSessionsPerDay;
  final List<_WeekdayRhythmPoint> weekdayRhythm;
  final int schoolCount;
  final List<_SessionLoadPoint> topSessionLoads;
  final List<_SchoolSessionPoint> schoolFlows;
  final List<_SchoolSessionPoint> schoolShares;
  final int schoolSessionTotal;
  final List<Session> recentSessions;
  final double? activitySuccessRate;
  final int recentActivityCount;
  final bool hasSessionMappings;
}

class _DailyAttendancePoint {
  _DailyAttendancePoint(this.date);

  final DateTime date;
  int present = 0;
  int late = 0;
  int absent = 0;

  int get total => present + late + absent;

  double get attendanceRate {
    if (total == 0) return 0.0;
    return ((present + late) / total) * 100;
  }

  double get onTimeRate {
    if (total == 0) return 0.0;
    return (present / total) * 100;
  }

  void add(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        present++;
        break;
      case AttendanceStatus.late:
        late++;
        break;
      case AttendanceStatus.absent:
        absent++;
        break;
      case AttendanceStatus.unknown:
        break;
    }
  }
}

class _DailySessionPoint {
  const _DailySessionPoint(this.date, this.count);

  final DateTime date;
  final int count;
}

class _WeekdayRhythmPoint {
  _WeekdayRhythmPoint(this.weekday, this.label);

  final int weekday;
  final String label;
  int present = 0;
  int late = 0;
  int absent = 0;
  int sessions = 0;

  int get volume => present + late + absent;

  double get attendanceRate {
    if (volume == 0) return 0.0;
    return ((present + late) / volume) * 100;
  }

  double get onTimeRate {
    if (volume == 0) return 0.0;
    return (present / volume) * 100;
  }

  void addAttendance(_DailyAttendancePoint point) {
    present += point.present;
    late += point.late;
    absent += point.absent;
  }
}

class _SessionLoadPoint {
  const _SessionLoadPoint({required this.session, required this.count});

  final Session session;
  final int count;
}

class _SchoolSessionPoint {
  const _SchoolSessionPoint({required this.label, required this.count});

  final String label;
  final int count;
}
