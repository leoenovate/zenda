import 'package:flutter/material.dart';
import '../widgets/z_loading.dart';
import 'package:intl/intl.dart';

import '../models/attendance.dart';
import '../models/device.dart';
import '../models/student.dart';
import '../services/app_update/update_service.dart';
import '../services/auth_service.dart';
import '../services/app_ready.dart';
import '../services/auth_storage_service.dart';
import '../services/firebase_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../utils/responsive_builder.dart';
import '../widgets/dashboard/attendance_dashboard.dart';
import '../widgets/map/on_the_way_card.dart';
import '../widgets/shift/my_shift_card.dart';
import '../widgets/navigation/mobile_bottom_nav_shell.dart';
import '../widgets/navigation/mobile_nav_sheet.dart';
import '../widgets/theme/theme_switcher.dart';

class TeacherDashboardScreen extends StatefulWidget {
  const TeacherDashboardScreen({super.key});

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Student> _students = [];
  List<Student> _filteredStudents = [];

  /// The organisation's scanners (pins for the "On the way" map).
  List<Device> _devices = const [];
  bool _isLoading = true;
  bool _showingAllSchoolStudents = false;
  int _teacherTabIndex = 0;

  List<MobileNavDestination> get _mobileDestinations => [
    const MobileNavDestination(
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard,
      label: 'Overview',
    ),
    MobileNavDestination(
      icon: Icons.people_outline,
      selectedIcon: Icons.people,
      label: T.v.members,
    ),
    const MobileNavDestination(
      icon: Icons.more_horiz,
      selectedIcon: Icons.more_horiz,
      label: 'More',
    ),
  ];

  @override
  void initState() {
    super.initState();
    final resume = UpdateService.instance.takeResumeSection('teacher');
    _teacherTabIndex = int.tryParse(resume ?? '') ?? _teacherTabIndex;
    _searchController.addListener(_filterStudents);
    _loadStudents();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// [silent] keeps the current list on screen while it refreshes (used after
  /// marking attendance so the roll call keeps its scroll position and search).
  Future<void> _loadStudents({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
      });
      _loadDevices();
    }

    try {
      final session = AuthService.currentSession;
      final students = await FirebaseService.getStudents();
      final teachers = await FirebaseService.getTeachers();
      final classes = await FirebaseService.getClasses();

      final teacherIds = <String>{
        if (session?.uid != null && session!.uid!.isNotEmpty) session.uid!,
        for (final teacher in teachers)
          if (teacher.email?.toLowerCase() == session?.email?.toLowerCase() &&
              teacher.id != null)
            teacher.id!,
      };

      final teacherName = session?.name?.trim().toLowerCase();
      final assignedClasses =
          classes.where((group) {
            final assignedById =
                group.teacherId != null && teacherIds.contains(group.teacherId);
            final assignedByName =
                teacherName != null &&
                teacherName.isNotEmpty &&
                group.teacherName?.trim().toLowerCase() == teacherName;
            return assignedById || assignedByName;
          }).toList();

      final assignedStudentIds =
          assignedClasses
              .expand((group) => group.studentIds)
              .where((id) => id.isNotEmpty)
              .toSet();

      final teacherStudents =
          assignedStudentIds.isEmpty
              ? students
              : students
                  .where((student) => assignedStudentIds.contains(student.id))
                  .toList();

      if (!mounted) return;
      setState(() {
        _students = teacherStudents;
        _filteredStudents = _matching(teacherStudents);
        _showingAllSchoolStudents = assignedStudentIds.isEmpty;
        _isLoading = false;
        AppReady.release();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        AppReady.release();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Couldn\'t load: $e'),
          // Failure = solid orange (red is for destructive actions only).
          backgroundColor: AppColors.orangeAction,
        ),
      );
    }
  }

  /// Optional: a failed read just leaves the map without pins.
  Future<void> _loadDevices() async {
    try {
      final devices = await FirebaseService.getDevices();
      if (!mounted) return;
      setState(() => _devices = devices);
    } catch (_) {}
  }

  String? get _orgId => AuthService.currentSession?.schoolId;

  List<Student> _matching(List<Student> students) {
    final query = _searchController.text.trim().toLowerCase();
    return students.where((student) {
      return query.isEmpty ||
          student.name.toLowerCase().contains(query) ||
          (student.registrationNumber?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  void _filterStudents() {
    setState(() {
      _filteredStudents = _matching(_students);
    });
  }

  Future<void> _recordAttendance(
    Student student,
    AttendanceStatus status,
  ) async {
    final studentId = student.id;
    if (studentId == null) return;

    try {
      await FirebaseService.recordAttendance(
        studentId: studentId,
        date: DateTime.now(),
        status: status,
      );
      await _loadStudents(silent: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${student.name} marked ${status.name}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Couldn\'t save: $e'),
          // Failure = solid orange (red is for destructive actions only).
          backgroundColor: AppColors.orangeAction,
        ),
      );
    }
  }

  Future<void> _logout() async {
    await AuthService.signOut();
    await AuthStorageService.clearStoredLogin();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
  }

  void _onTeacherNavTap(int index) {
    if (index == 2) {
      _showTeacherMoreSheet();
      return;
    }
    if (index == _teacherTabIndex) return;
    UpdateService.instance.navigated('teacher', '$index');
    setState(() => _teacherTabIndex = index);
  }

  void _showTeacherMoreSheet() {
    showMobileNavSheet(
      context,
      title: 'More',
      items: [
        MobileNavSheetItem(
          icon: Icons.refresh_rounded,
          label: 'Refresh',
          onTap: _isLoading ? () {} : _loadStudents,
        ),
      ],
      footerWidgets: [
        const Divider(),
        const ListTile(
          title: Text('Theme'),
          leading: Icon(Icons.palette_outlined),
          trailing: ThemeSwitcher(onAppBar: false),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Logout'),
          onTap: _logout,
        ),
      ],
    );
  }

  String get _mobileSectionTitle {
    switch (_teacherTabIndex) {
      case 0:
        return 'Overview';
      case 1:
        return T.v.members;
      default:
        return '${T.v.lead} dashboard';
    }
  }

  // ---------------------------------------------------------------------------
  // Today helpers (derived from already-loaded attendance history)
  // ---------------------------------------------------------------------------

  static bool _isToday(DateTime d) {
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  Attendance? _todayRecord(Student student) {
    Attendance? latest;
    for (final a in student.attendanceHistory) {
      if (!_isToday(a.date)) continue;
      if (latest == null || a.date.isAfter(latest.date)) latest = a;
    }
    return latest;
  }

  int _countToday(AttendanceStatus status) =>
      _students.where((s) => _todayRecord(s)?.status == status).length;

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (context.isMobile) {
      return MobileBottomNavShell(
        appBar: AppBar(
          title: Text(_mobileSectionTitle),
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(child: _buildMobileTabBody(context)),
        destinations: _mobileDestinations,
        selectedIndex: _teacherTabIndex,
        onDestinationSelected: _onTeacherNavTap,
      );
    }

    return _buildDesktopLayout(context);
  }

  Widget _buildMobileTabBody(BuildContext context) {
    if (_isLoading) {
      return const ZLoading();
    }

    return RefreshIndicator(
      onRefresh: _loadStudents,
      child: switch (_teacherTabIndex) {
        1 => _buildStudentsTab(context),
        _ => _buildOverviewTab(context),
      },
    );
  }

  String get _noGroupBannerText =>
      'No ${T.v.l(T.v.group)} assigned · showing all ${T.v.l(T.v.members)}.';

  Widget _buildHeader({List<Widget> actions = const []}) {
    return ZPageHeader(title: 'Today', actions: actions);
  }

  Widget _buildOverviewTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: [
        _buildHeader(
          actions: [
            // Roll call is the supervisor's main job: one tap from Overview.
            ElevatedButton.icon(
              onPressed: () => _onTeacherNavTap(1),
              icon: const Icon(Icons.how_to_reg_outlined, size: 18),
              label: const Text('Take attendance'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_showingAllSchoolStudents) _InfoBanner(text: _noGroupBannerText),
        const MyShiftCard(),
        _buildTodayCard(context),
        OnTheWayCard(schoolId: _orgId, devices: _devices),
        const SizedBox(height: 16),
        AttendanceDashboard(students: _students),
      ],
    );
  }

  Widget _buildStudentsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: [
        const ZPageHeader(title: 'Roll call'),
        const SizedBox(height: 14),
        if (_showingAllSchoolStudents) _InfoBanner(text: _noGroupBannerText),
        ..._buildStudentSection(context),
      ],
    );
  }

  Widget _buildDesktopLayout(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${T.v.lead} dashboard'),
        actions: [
          const ThemeSwitcher(onAppBar: true),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadStudents,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child:
            _isLoading
                ? const ZLoading()
                : RefreshIndicator(
                  onRefresh: _loadStudents,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final side =
                          constraints.maxWidth > 1228
                              ? (constraints.maxWidth - 1180) / 2
                              : 24.0;
                      // Roll call sits right under today's summary so the
                      // supervisor can mark people without scrolling past charts.
                      return ListView(
                        padding: EdgeInsets.fromLTRB(side, 20, side, 24),
                        children: [
                          _buildHeader(
                            actions: [
                              OutlinedButton.icon(
                                onPressed: _isLoading ? null : _loadStudents,
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('Refresh'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (_showingAllSchoolStudents)
                            _InfoBanner(text: _noGroupBannerText),
                          const MyShiftCard(),
                          _buildTodayCard(context),
                          OnTheWayCard(schoolId: _orgId, devices: _devices),
                          const SizedBox(height: 16),
                          ..._buildStudentSection(context),
                          const SizedBox(height: 16),
                          AttendanceDashboard(students: _students),
                        ],
                      );
                    },
                  ),
                ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sections
  // ---------------------------------------------------------------------------

  /// Today at a glance: how many have checked in, one single-hue bar
  /// (present · late · absent · not marked) and the latest check-ins with
  /// their times. The per-status counts live in [AttendanceDashboard] below,
  /// so they are not repeated here.
  Widget _buildTodayCard(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final total = _students.length;
    final present = _countToday(AttendanceStatus.present);
    final late = _countToday(AttendanceStatus.late);
    final absent = _countToday(AttendanceStatus.absent);
    final checkedIn = present + late;
    final mobile = context.isMobile;

    final todays = <(Student, Attendance)>[
      for (final st in _students)
        if (_todayRecord(st) case final rec?)
          if (rec.status != AttendanceStatus.absent) (st, rec),
    ]..sort((a, b) => b.$2.date.compareTo(a.$2.date));

    Widget segment(int n, Color color) => Expanded(
      flex: n,
      child: ColoredBox(color: color),
    );

    return ZCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  DateFormat('EEE d MMM').format(DateTime.now()),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: s.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$checkedIn/$total',
                      style: AppTheme.mono(fontSize: 13, color: s.onSurface)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: ' checked in',
                      style: TextStyle(fontSize: 12.5, color: zMeta(context)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: total == 0
                  ? ColoredBox(color: s.surfaceContainer)
                  : Row(
                    children: [
                      if (present > 0) segment(present, s.onSurface),
                      if (late > 0) segment(late, AppColors.orangeMid),
                      if (absent > 0) segment(absent, AppColors.orangeAction),
                      if (total - checkedIn - absent > 0)
                        segment(total - checkedIn - absent, s.surfaceContainer),
                    ],
                  ),
            ),
          ),
          const SizedBox(height: 6),
          if (todays.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              // "Take attendance" sits in the page header right above.
              child: Text(
                'No check-ins yet',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: s.onSurface,
                ),
              ),
            )
          else ...[
            for (final (student, rec) in todays.take(5)) ...[
              Divider(height: 1, color: s.outlineVariant),
              _checkInRow(student, rec),
            ],
            if (todays.length > 5 && mobile)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _onTeacherNavTap(1),
                  child: Text('All ${todays.length}'),
                ),
              ),
          ],
          if (todays.isNotEmpty && !(todays.length > 5 && mobile))
            const SizedBox(height: 4),
        ],
      ),
    );
  }

  /// One check-in: avatar · name / ID (mono) · time (mono) + status tag.
  Widget _checkInRow(Student student, Attendance rec) {
    final s = Theme.of(context).colorScheme;
    final late = rec.status == AttendanceStatus.late;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          ZAvatar(student.name, size: 32),
          const SizedBox(width: 10),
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
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: s.onSurface,
                  ),
                ),
                if ((student.registrationNumber ?? '').isNotEmpty)
                  Text(
                    student.registrationNumber!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                DateFormat.Hm().format(rec.date),
                style: AppTheme.mono(fontSize: 13, color: s.onSurface),
              ),
              const SizedBox(height: 2),
              ZTag(
                late ? 'Late' : 'Present',
                tone: late ? ZTone.warn : ZTone.good,
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildStudentSection(BuildContext context) {
    return [
      ZSectionTitle(T.v.members, count: _students.length),
      TextField(
        controller: _searchController,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search_rounded),
          hintText: 'Search',
        ),
      ),
      const SizedBox(height: 12),
      if (_filteredStudents.isEmpty)
        ZEmpty(
          icon: Icons.person_search_outlined,
          title: 'No ${T.v.l(T.v.members)} found',
          action:
              _searchController.text.isEmpty
                  ? null
                  : OutlinedButton(
                    onPressed: _searchController.clear,
                    child: const Text('Clear search'),
                  ),
        )
      else
        ZListCard(
          children: [
            for (final student in _filteredStudents)
              KeyedSubtree(
                key: ValueKey(student.id ?? student.name),
                child: _buildStudentRow(student),
              ),
          ],
        ),
    ];
  }

  Widget _buildStudentRow(Student student) {
    final colorScheme = Theme.of(context).colorScheme;
    final compact = zIsCompact(context);
    final today = _todayRecord(student);
    final badge = _statusBadge(today?.status);

    final regStyle = AppTheme.mono(
      fontSize: 12.5,
      color: colorScheme.onSurfaceVariant,
    );
    final subtitle = Text(
      today == null
          ? (student.registrationNumber ?? 'No ID')
          : '${student.registrationNumber ?? 'No ID'} · ${DateFormat.Hm().format(today.date)}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: regStyle,
    );

    if (compact) {
      // Phones: "present" is one tap (the ✓ button); late / absent sit in
      // the ⋯ menu so the row never crowds.
      final good = ZToneColors.of(context, ZTone.good);
      final isPresent = today?.status == AttendanceStatus.present;
      return ZListRow(
        leading: ZAvatar(student.name, size: 36),
        title: student.name,
        subtitleWidget: subtitle,
        below: [badge],
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Mark present',
              onPressed:
                  () => _recordAttendance(student, AttendanceStatus.present),
              icon: const Icon(Icons.check_rounded, size: 20),
              style: IconButton.styleFrom(
                fixedSize: const Size(38, 38),
                minimumSize: const Size(38, 38),
                backgroundColor: isPresent ? good.fg : good.bg,
                foregroundColor: isPresent ? colorScheme.surface : good.fg,
              ),
            ),
            const SizedBox(width: 2),
            PopupMenuButton<AttendanceStatus>(
              tooltip: 'Late or absent',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (status) => _recordAttendance(student, status),
              itemBuilder:
                  (_) => [
                    for (final s in const [
                      AttendanceStatus.late,
                      AttendanceStatus.absent,
                      AttendanceStatus.present,
                    ])
                      PopupMenuItem(
                        value: s,
                        child: Row(
                          children: [
                            Icon(_iconFor(s), size: 18),
                            const SizedBox(width: 10),
                            Text('Mark ${_labelFor(s).toLowerCase()}'),
                          ],
                        ),
                      ),
                  ],
            ),
          ],
        ),
      );
    }

    return ZListRow(
      leading: ZAvatar(student.name, size: 36),
      title: student.name,
      subtitleWidget: subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge,
          const SizedBox(width: 14),
          _AttendanceButton(
            label: 'Present',
            icon: Icons.check_rounded,
            onPressed:
                () => _recordAttendance(student, AttendanceStatus.present),
          ),
          const SizedBox(width: 6),
          _AttendanceButton(
            label: 'Late',
            icon: Icons.schedule_rounded,
            onPressed: () => _recordAttendance(student, AttendanceStatus.late),
          ),
          const SizedBox(width: 6),
          _AttendanceButton(
            label: 'Absent',
            icon: Icons.close_rounded,
            onPressed:
                () => _recordAttendance(student, AttendanceStatus.absent),
          ),
        ],
      ),
    );
  }

  Widget _statusBadge(AttendanceStatus? status) {
    switch (status) {
      case AttendanceStatus.present:
        return const ZTag('Present', tone: ZTone.good);
      case AttendanceStatus.late:
        return const ZTag('Late', tone: ZTone.warn);
      case AttendanceStatus.absent:
        return const ZTag('Absent', tone: ZTone.bad);
      case AttendanceStatus.unknown:
        return const ZTag('Unknown');
      case null:
        return const ZTag('Not marked');
    }
  }

  String _labelFor(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        return 'Present';
      case AttendanceStatus.late:
        return 'Late';
      case AttendanceStatus.absent:
        return 'Absent';
      case AttendanceStatus.unknown:
        return 'Unknown';
    }
  }

  IconData _iconFor(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        return Icons.check_circle_rounded;
      case AttendanceStatus.late:
        return Icons.schedule_rounded;
      case AttendanceStatus.absent:
        return Icons.cancel_rounded;
      case AttendanceStatus.unknown:
        return Icons.help_rounded;
    }
  }
}

class _InfoBanner extends StatelessWidget {
  final String text;

  const _InfoBanner({required this.text});

  @override
  Widget build(BuildContext context) {
    final t = ZToneColors.of(context, ZTone.info);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: t.fg, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: t.fg, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttendanceButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  const _AttendanceButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}
