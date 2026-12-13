import 'package:flutter/material.dart';
import '../widgets/z_loading.dart';
import 'package:intl/intl.dart';
import '../models/student.dart';
import '../models/attendance.dart';
import '../models/message.dart';
import '../services/app_update/update_service.dart';
import '../services/firebase_service.dart';
import '../services/auth_service.dart';
import '../services/app_ready.dart';
import '../services/auth_storage_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import 'chat_list_screen.dart';
import 'chat_screen.dart';
import '../utils/responsive_builder.dart';
import '../widgets/navigation/mobile_bottom_nav_shell.dart';
import '../widgets/navigation/mobile_nav_sheet.dart';
import '../widgets/theme/theme_switcher.dart';

class ParentDashboardScreen extends StatefulWidget {
  final String phoneNumber;
  final List<Student> students;

  const ParentDashboardScreen({
    super.key,
    required this.phoneNumber,
    required this.students,
  });

  @override
  State<ParentDashboardScreen> createState() =>
      _ParentDashboardScreenState();
}

class _ParentDashboardScreenState extends State<ParentDashboardScreen> {
  Student? _selectedStudent;
  bool _isLoading = true;
  int _parentTabIndex = 0;

  /// Desktop shows the latest 7 records; "Show all" reveals the full history.
  bool _showAllHistory = false;

  static const _mobileDestinations = [
    MobileNavDestination(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home,
      label: 'Home',
    ),
    MobileNavDestination(
      icon: Icons.fact_check_outlined,
      selectedIcon: Icons.fact_check,
      label: 'Attendance',
    ),
    MobileNavDestination(
      icon: Icons.chat_bubble_outline,
      selectedIcon: Icons.chat_bubble,
      label: 'Chat',
    ),
    MobileNavDestination(
      icon: Icons.more_horiz,
      selectedIcon: Icons.more_horiz,
      label: 'More',
    ),
  ];

  @override
  void initState() {
    super.initState();
    final resume = UpdateService.instance.takeResumeSection('parent');
    _parentTabIndex = int.tryParse(resume ?? '') ?? _parentTabIndex;
    _loadStudentsData();
  }

  Future<void> _loadStudentsData() async {
    try {
      final List<Student> updatedStudents =
          await FirebaseService.getStudentsByParentPhone(
        widget.phoneNumber,
      );

      if (!mounted) return;
      setState(() {
        if (updatedStudents.isNotEmpty) {
          _selectedStudent = updatedStudents.first;
        }
        _isLoading = false;
        AppReady.release();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        AppReady.release();
      });
    }
  }

  Future<void> _logout() async {
    await AuthService.signOut();
    await AuthStorageService.clearStoredLogin();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
  }

  Student get _activeStudent => _selectedStudent ?? widget.students.first;

  String get _parentUserName =>
      _activeStudent.fatherName ??
      _activeStudent.motherName ??
      T.v.contact;

  void _onParentNavTap(int index) {
    if (index == 3) {
      _showParentMoreSheet();
      return;
    }
    if (index == _parentTabIndex) return;
    UpdateService.instance.navigated('parent', '$index');
    setState(() => _parentTabIndex = index);
  }

  void _showParentMoreSheet() {
    showMobileNavSheet(
      context,
      title: 'More',
      items: const [],
      footerWidgets: [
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
    switch (_parentTabIndex) {
      case 0:
        return 'Home';
      case 1:
        return 'Attendance';
      case 2:
        return 'Messages';
      default:
        return _portalTitle;
    }
  }

  String get _portalTitle => '${T.v.contact} portal';

  // ---------------------------------------------------------------------------
  // Derived display helpers (from already-loaded attendance history)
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

  List<Attendance> _sortedHistory(Student student) =>
      List<Attendance>.from(student.attendanceHistory)
        ..sort((a, b) => b.date.compareTo(a.date));

  static bool _hasTime(DateTime d) => d.hour != 0 || d.minute != 0;

  static ZTone _toneFor(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        return ZTone.good;
      case AttendanceStatus.late:
        return ZTone.warn;
      case AttendanceStatus.absent:
        return ZTone.bad;
      case AttendanceStatus.unknown:
        return ZTone.neutral;
    }
  }

  static String _labelFor(AttendanceStatus status) {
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

  void _openSchoolChat(Student student) {
    if (student.id == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) => ChatScreen(
              student: student,
              userType: MessageSender.parent,
              userName: _parentUserName,
            ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: ZLoading());
    }

    if (widget.students.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: Text(_portalTitle),
          actions: const [ThemeSwitcher()],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ZEmpty(
                icon: Icons.person_search_outlined,
                title: 'No ${T.v.l(T.v.members)} found',
                message:
                    'No ${T.v.l(T.v.member)} is linked to this phone number yet.',
                action: OutlinedButton.icon(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('Logout'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (context.isMobile) {
      return MobileBottomNavShell(
        appBar: AppBar(
          title: Text(_mobileSectionTitle),
          automaticallyImplyLeading: false,
        ),
        body: _buildMobileTabBody(context),
        destinations: _mobileDestinations,
        selectedIndex: _parentTabIndex,
        onDestinationSelected: _onParentNavTap,
      );
    }

    return _buildDesktopLayout(context);
  }

  Widget _buildMobileTabBody(BuildContext context) {
    switch (_parentTabIndex) {
      case 1:
        return _buildAttendanceTab(context);
      case 2:
        return ChatListScreen(
          embedded: true,
          students: widget.students,
          userType: MessageSender.parent,
          userName: _parentUserName,
        );
      case 0:
      default:
        return _buildHomeTab(context);
    }
  }

  /// Tooltip only; the button itself just says "Message".
  String get _messageOrgLabel => 'Message the ${T.v.l(T.v.org)}';

  Widget _buildHeader({List<Widget> actions = const []}) {
    return ZPageHeader(title: 'Today', actions: actions);
  }

  Widget _messageButton(Student student) => ElevatedButton.icon(
    onPressed: () => _openSchoolChat(student),
    icon: const Icon(Icons.chat_bubble_outline, size: 18),
    label: const Text('Message'),
  );

  Widget _buildDesktopLayout(BuildContext context) {
    final student = _activeStudent;

    return Scaffold(
      appBar: AppBar(
        title: Text(_portalTitle),
        actions: [
          const ThemeSwitcher(),
          IconButton(
            icon: const Icon(Icons.chat_bubble_outline),
            onPressed: () => _openSchoolChat(student),
            tooltip: _messageOrgLabel,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
            tooltip: 'Logout',
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side =
                constraints.maxWidth > 1128
                    ? (constraints.maxWidth - 1080) / 2
                    : 24.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(side, 20, side, 24),
              children: [
                _buildHeader(actions: [_messageButton(student)]),
                const SizedBox(height: 16),
                if (widget.students.length > 1) ...[
                  _buildChildSelector(context),
                  const SizedBox(height: 12),
                ],
                _buildTodayCard(context, student),
                const SizedBox(height: 16),
                ..._buildAttendanceSection(context, student, collapsible: true),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildChildSelector(BuildContext context) {
    final index = widget.students.indexWhere(
      (s) => identical(s, _activeStudent) ||
          (s.id != null && s.id == _activeStudent.id),
    );
    return ZFilterChips(
      labels: [for (final s in widget.students) s.name],
      selected: index < 0 ? 0 : index,
      onSelected: (i) {
        setState(() {
          _selectedStudent = widget.students[i];
        });
      },
    );
  }

  Widget _buildHomeTab(BuildContext context) {
    final student = _activeStudent;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        children: [
          _buildHeader(actions: [_messageButton(student)]),
          const SizedBox(height: 14),
          if (widget.students.length > 1) ...[
            _buildChildSelector(context),
            const SizedBox(height: 12),
          ],
          _buildTodayCard(context, student),
        ],
      ),
    );
  }

  Widget _buildAttendanceTab(BuildContext context) {
    final student = _activeStudent;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        children: [
          ZPageHeader(title: student.name),
          const SizedBox(height: 14),
          if (widget.students.length > 1) ...[
            _buildChildSelector(context),
            const SizedBox(height: 12),
          ],
          // Dedicated history tab: show every record, not just the latest 7.
          ..._buildAttendanceSection(context, student),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sections
  // ---------------------------------------------------------------------------

  /// Today: who, their ID / shifts, and today's check-in (time + status).
  Widget _buildTodayCard(BuildContext context, Student student) {
    final s = Theme.of(context).colorScheme;
    final today = _todayRecord(student);
    final shifts = student.sessionIds.length;
    final status = today?.status;
    final time =
        today != null &&
                status != AttendanceStatus.absent &&
                _hasTime(today.date)
            ? DateFormat.Hm().format(today.date)
            : '—';
    final meta = [
      if ((student.registrationNumber ?? '').isNotEmpty)
        student.registrationNumber!,
      shifts == 0
          ? 'No ${T.v.l(T.v.shift)}'
          : '$shifts ${T.v.l(shifts == 1 ? T.v.shift : T.v.shifts)}',
    ];

    return ZCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            DateFormat('EEE d MMM').format(DateTime.now()),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: zMeta(context)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ZAvatar(student.name, size: 44),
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
                        color: s.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          for (var i = 0; i < meta.length; i++) ...[
                            if (i > 0) const TextSpan(text: ' · '),
                            TextSpan(
                              text: meta[i],
                              style:
                                  i == 0 && meta.length > 1
                                      ? AppTheme.mono(fontSize: 12, color: zMeta(context))
                                      : null,
                            ),
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: zMeta(context)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(time, style: AppTheme.mono(fontSize: 15, color: s.onSurface)),
                  const SizedBox(height: 3),
                  status == null || status == AttendanceStatus.unknown
                      ? const ZTag('Not in yet')
                      : ZTag(_labelFor(status), tone: _toneFor(status)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// [collapsible] (desktop overview) shows the latest 7 records with a
  /// one-tap "Show all" toggle; otherwise every record is listed.
  List<Widget> _buildAttendanceSection(
    BuildContext context,
    Student student, {
    bool collapsible = false,
  }) {
    const recentCount = 7;
    final attendanceData = _sortedHistory(student);
    final collapsed = collapsible && !_showAllHistory;
    final shown =
        collapsed
            ? attendanceData.take(recentCount).toList()
            : attendanceData;
    final showToggle = collapsible && attendanceData.length > recentCount;

    final present =
        attendanceData
            .where((a) => a.status == AttendanceStatus.present)
            .length;
    final late =
        attendanceData.where((a) => a.status == AttendanceStatus.late).length;
    final absent =
        attendanceData.where((a) => a.status == AttendanceStatus.absent).length;
    final total = attendanceData.length;
    final rate = total > 0 ? (present / total * 100) : 0.0;
    final scheme = Theme.of(context).colorScheme;

    Widget segment(int n, Color color) =>
        Expanded(flex: n, child: ColoredBox(color: color));
    Widget legend(Color color, String label, int n) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12.5, color: zMeta(context))),
        const SizedBox(width: 5),
        Text(
          '$n',
          style: AppTheme.mono(fontSize: 13, color: scheme.onSurface)
              .copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );

    return [
      // One summary: single-hue bar (present · late · absent) + counts.
      ZCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    'Attendance',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  '${rate.toStringAsFixed(0)}%',
                  style: AppTheme.mono(fontSize: 15, color: scheme.onSurface)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  ' present',
                  style: TextStyle(fontSize: 12.5, color: zMeta(context)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child:
                    total == 0
                        ? ColoredBox(color: scheme.surfaceContainer)
                        : Row(
                          children: [
                            if (present > 0) segment(present, scheme.onSurface),
                            if (late > 0) segment(late, AppColors.orangeMid),
                            if (absent > 0) segment(absent, AppColors.orangeAction),
                            if (total - present - late - absent > 0)
                              segment(
                                total - present - late - absent,
                                scheme.surfaceContainer,
                              ),
                          ],
                        ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                legend(scheme.onSurface, 'Present', present),
                legend(AppColors.orangeMid, 'Late', late),
                legend(AppColors.orangeAction, 'Absent', absent),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      ZSectionTitle(
        collapsed ? 'Recent' : 'History',
        count: shown.length,
        trailing:
            showToggle
                ? TextButton(
                  onPressed:
                      () => setState(() => _showAllHistory = !_showAllHistory),
                  child: Text(
                    collapsed
                        ? 'Show all ${attendanceData.length}'
                        : 'Show less',
                  ),
                )
                : null,
      ),
      if (attendanceData.isEmpty)
        ZEmpty(
          icon: Icons.calendar_today_outlined,
          title: 'No records yet',
          action: OutlinedButton.icon(
            onPressed: () => _openSchoolChat(student),
            icon: const Icon(Icons.chat_bubble_outline, size: 18),
            label: const Text('Message'),
          ),
        )
      else
        ZListCard(
          children: [
            for (final attendance in shown)
              _buildAttendanceItem(attendance, context),
          ],
        ),
    ];
  }

  Widget _buildAttendanceItem(Attendance attendance, BuildContext context) {
    // The date box already shows day + month: meta is just the year (when
    // not this year); the trailing element is check-in time + status.
    final d = attendance.date;
    final scheme = Theme.of(context).colorScheme;
    return ZListRow(
      leading: ZDateBox(attendance.date),
      title: DateFormat('EEEE').format(attendance.date),
      subtitle: d.year != DateTime.now().year ? '${d.year}' : null,
      trailing: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _hasTime(d) ? DateFormat.Hm().format(d) : '—',
              style: AppTheme.mono(fontSize: 13, color: scheme.onSurface),
            ),
            const SizedBox(height: 3),
            ZTag(
              _labelFor(attendance.status),
              tone: _toneFor(attendance.status),
            ),
          ],
        ),
      ),
    );
  }
}
