import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/device.dart';
import '../models/message.dart';
import '../models/parent.dart' as app_parent;
import '../models/school.dart';
import '../models/session.dart';
import '../models/student.dart';
import '../models/teacher.dart';
import '../models/user.dart' as app_user;
import '../models/worker.dart';
import '../services/app_update/update_service.dart';
import '../services/auth_service.dart';
import '../services/app_ready.dart';
import '../services/auth_storage_service.dart';
import '../services/fast_read.dart';
import '../services/device_heartbeat_service.dart';
import '../services/firebase_service.dart';
import '../services/role_constants.dart';
import '../services/shift_board_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../utils/responsive_builder.dart';
import '../widgets/navigation/mobile_bottom_nav_shell.dart';
import '../widgets/navigation/mobile_nav_sheet.dart';
import '../widgets/app_update/update_overlay.dart';
import '../widgets/map/location_picker.dart';
import '../widgets/map/on_the_way_card.dart';
import '../widgets/shift/my_shift_card.dart';
import '../widgets/shift/shift_now_card.dart';
import '../widgets/theme/theme_switcher.dart';
import '../widgets/z_loading.dart';
import '../widgets/zenda_logo.dart';
import 'admin/all_people_screen.dart';
import 'admin/device_enrollments_screen.dart';
import 'admin/sessions_screen.dart';
import 'admin/shift_roster_screen.dart';
import 'admin/staff_time_off_screen.dart';
import 'chat_list_screen.dart';
import 'reports_screen.dart';

/// Sidebar-driven dashboard for `UserRole.schoolAdmin` (the organisation
/// admin). Provides Now (the current shift), Scanners, Shifts (sessions),
/// People, Messages, Leave (time off) and Reports sections; domain words come
/// from `T.v`. All data fetches use the school-scoped `FirebaseService`
/// helpers, so the admin only ever sees records for their own organisation.
/// Scanner status everywhere comes from one rule:
/// `DeviceHeartbeatService.effectiveStatus` over heartbeats fetched here.
class SchoolAdminDashboard extends StatefulWidget {
  const SchoolAdminDashboard({super.key});

  @override
  State<SchoolAdminDashboard> createState() => _SchoolAdminDashboardState();
}

/// Top-level navigation indices used by the sidebar/drawer.
enum _Section {
  dashboard,
  devices,
  sessions,
  timeOff,
  people,
  reports,
  chat,
}

class _SchoolAdminDashboardState extends State<SchoolAdminDashboard> {
  _Section _selected = _Section.dashboard;
  bool _sidebarCollapsed = false;
  bool _isLoading = true;

  School? _school;
  List<Student> _students = [];
  List<Teacher> _teachers = [];
  List<app_parent.Parent> _parents = [];
  List<Worker> _workers = [];
  List<app_user.AppUser> _users = [];
  List<Device> _devices = [];
  List<Session> _sessions = [];

  /// Scanner heartbeats (the single source for online / offline). Fetched
  /// here with the data, refreshed every 15 s while Now or Scanners is open.
  Map<String, DeviceHeartbeat> _heartbeats = const {};
  bool _heartbeatsReady = false;
  Timer? _heartbeatTimer;

  String _deviceSearchQuery = '';
  String _deviceStatusFilter = 'all';
  Device? _mobileEnrollmentDevice;

  @override
  void initState() {
    super.initState();
    // Reopen the section the user was going to when an update reloaded.
    final resume = UpdateService.instance.takeResumeSection('admin');
    if (resume != null) {
      _selected = _Section.values.firstWhere(
        (s) => s.name == resume,
        orElse: () => _Section.dashboard,
      );
    }
    _loadData();
    // Background refresh found newer server data: re-read (from cache).
    FastRead.changes.addListener(_loadData);
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_showsScannerStatus && !_isLoading) _refreshHeartbeats();
    });
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    FastRead.changes.removeListener(_loadData);
    super.dispose();
  }

  bool get _showsScannerStatus =>
      _selected == _Section.dashboard || _selected == _Section.devices;

  /// Never throws: falls back to each device's stored `lastSeen`.
  Future<void> _refreshHeartbeats() async {
    final devices = _devices;
    final heartbeats =
        devices.isEmpty
            ? const <String, DeviceHeartbeat>{}
            : await DeviceHeartbeatService.fetchHeartbeatsSafe(devices);
    if (!mounted) return;
    setState(() {
      _heartbeats = heartbeats;
      _heartbeatsReady = true;
    });
  }

  String? get _schoolId => AuthService.currentSession?.schoolId;
  List<School> get _schoolsList => _school == null ? const [] : [_school!];

  Future<void> _loadData() async {
    try {
      final results = await Future.wait([
        FirebaseService.getSchools(),
        FirebaseService.getStudents(),
        FirebaseService.getTeachers(),
        FirebaseService.getParents(),
        FirebaseService.getWorkers(),
        FirebaseService.getUsers(),
        FirebaseService.getDevices(),
        FirebaseService.getSessions(),
      ]);

      final schools = results[0] as List<School>;
      final id = _schoolId;
      School? matched;
      if (id != null && id.isNotEmpty) {
        for (final s in schools) {
          if (s.id == id) {
            matched = s;
            break;
          }
        }
      }
      matched ??= schools.isNotEmpty ? schools.first : null;

      final users = results[5] as List<app_user.AppUser>;

      if (!mounted) return;
      setState(() {
        _school = matched;
        _students = results[1] as List<Student>;
        _teachers = results[2] as List<Teacher>;
        _parents = results[3] as List<app_parent.Parent>;
        _workers = results[4] as List<Worker>;
        _users = users;
        _devices = results[6] as List<Device>;
        _sessions = results[7] as List<Session>;
        _isLoading = false;
        AppReady.release();
      });
      await _refreshHeartbeats();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppReady.release();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error loading data: $e')));
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            title: const Text('Log out?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx, true),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                child: const Text('Logout'),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    try {
      await AuthService.signOut();
    } catch (_) {}
    await AuthStorageService.clearStoredLogin();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
  }

  /// Messages open inside the shell on every form factor (sidebar stays put),
  /// so "Open messages" is one tap from anywhere.
  void _openChat() => _select(_Section.chat);

  void _select(_Section section) {
    if (section == _selected && _mobileEnrollmentDevice == null) return;
    // A waiting update switches here and reopens [section] on the new build.
    UpdateService.instance.navigated('admin', section.name);
    setState(() {
      _selected = section;
      _mobileEnrollmentDevice = null;
    });
    if (_showsScannerStatus && !_isLoading) _refreshHeartbeats();
  }

  /// Now -> scanner row Enroll -> tap a person: two taps from landing.
  Future<void> _enrollOn(Device device) async {
    final result = await DeviceEnrollmentsScreen.showEnrollDialog(
      context,
      device: device,
      school: _school,
      teachers: _teachers,
      workers: _workers,
      users: _users,
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${result.name} enrolled · slot ${result.slotId}')),
    );
    _loadData();
  }

  void _openMobileEnrollments(Device device) {
    setState(() => _mobileEnrollmentDevice = device);
  }

  void _closeMobileEnrollments() {
    setState(() => _mobileEnrollmentDevice = null);
  }

  String get _mobileEnrollmentTitle {
    final device = _mobileEnrollmentDevice;
    if (device == null) return 'Scanners';
    final name = device.deviceName?.trim();
    return (name != null && name.isNotEmpty) ? name : device.deviceId;
  }

  int get _totalPeopleCount {
    final adminLike =
        _users.where((u) => AuthRoles.isAdminLike(u.role)).length;
    return _students.length +
        _teachers.length +
        _workers.length +
        _parents.length +
        adminLike;
  }

  // ------------------------------------------------------------------
  // Layout
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // The vocabulary loads asynchronously at start-up; rebuild when it lands.
    return ListenableBuilder(
      listenable: T.instance,
      builder: (context, _) => _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    if (context.isMobile) return _buildMobileLayout();
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSidebar(isTablet: context.isTablet),
          Expanded(child: _buildMainContent()),
        ],
      ),
    );
  }

  /// The four most-used sections sit in the bottom bar (1 tap each);
  /// Messages is the app-bar icon (1 tap); Leave and Reports live in More.
  List<MobileNavDestination> get _mobileDestinations => [
    const MobileNavDestination(
      icon: Icons.schedule_outlined,
      selectedIcon: Icons.schedule,
      label: 'Now',
    ),
    MobileNavDestination(
      icon: Icons.groups_outlined,
      selectedIcon: Icons.groups,
      label: T.v.people,
    ),
    MobileNavDestination(
      icon: Icons.event_note_outlined,
      selectedIcon: Icons.event_note,
      label: T.v.shifts,
    ),
    const MobileNavDestination(
      icon: Icons.fingerprint_outlined,
      selectedIcon: Icons.fingerprint,
      label: 'Scanners',
    ),
    const MobileNavDestination(
      icon: Icons.more_horiz,
      selectedIcon: Icons.more_horiz,
      label: 'More',
    ),
  ];

  int get _mobileNavIndex {
    switch (_selected) {
      case _Section.dashboard:
        return 0;
      case _Section.people:
        return 1;
      case _Section.sessions:
        return 2;
      case _Section.devices:
        return 3;
      case _Section.timeOff:
      case _Section.reports:
      case _Section.chat:
        return 4;
    }
  }

  String get _mobileSectionTitle {
    switch (_selected) {
      case _Section.dashboard:
        // Now shows where you are, like the site board at the gate.
        final site = _school?.name.trim() ?? '';
        return site.isEmpty ? 'Now' : site;
      case _Section.devices:
        return 'Scanners';
      case _Section.sessions:
        return T.v.shifts;
      case _Section.people:
        return T.v.people;
      case _Section.timeOff:
        return T.v.leave;
      case _Section.reports:
        return 'Reports';
      case _Section.chat:
        return 'Messages';
    }
  }

  void _onMobileNavTap(int index) {
    if (index == 4) {
      _showMobileMoreSheet();
      return;
    }
    final section = switch (index) {
      0 => _Section.dashboard,
      1 => _Section.people,
      2 => _Section.sessions,
      3 => _Section.devices,
      _ => _selected,
    };
    _select(section);
  }

  void _showMobileMoreSheet() {
    showMobileNavSheet(
      context,
      title: 'More',
      items: [
        MobileNavSheetItem(
          icon: Icons.chat_bubble_outline,
          label: 'Messages',
          selected: _selected == _Section.chat,
          onTap: () => _select(_Section.chat),
        ),
        MobileNavSheetItem(
          icon: Icons.event_busy_outlined,
          label: T.v.leave,
          selected: _selected == _Section.timeOff,
          onTap: () => _select(_Section.timeOff),
        ),
        MobileNavSheetItem(
          icon: Icons.insights_outlined,
          label: 'Reports',
          selected: _selected == _Section.reports,
          onTap: () => _select(_Section.reports),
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

  Widget _buildMobileLayout() {
    final showingEnrollments = _mobileEnrollmentDevice != null;
    return MobileBottomNavShell(
      appBar: AppBar(
        leading:
            showingEnrollments
                ? IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: 'Back to scanners',
                  onPressed: _closeMobileEnrollments,
                )
                : null,
        titleSpacing: showingEnrollments ? 0 : 16,
        title:
            showingEnrollments
                ? Text(
                  _mobileEnrollmentTitle,
                  overflow: TextOverflow.ellipsis,
                )
                : Row(
                  children: [
                    const ZendaLogo(size: 22),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        _mobileSectionTitle,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
        automaticallyImplyLeading: showingEnrollments,
        actions: [
          if (_selected != _Section.chat)
            IconButton(
              tooltip: 'Messages',
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              onPressed: _openChat,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildMainContent(),
      destinations: _mobileDestinations,
      selectedIndex: _mobileNavIndex,
      onDestinationSelected: _onMobileNavTap,
    );
  }

  // ------------------------------------------------------------------
  // Sidebar (desktop / tablet) — ink panel, active item = cream pill with
  // ink text and a burnt-orange icon.
  // ------------------------------------------------------------------

  static final Color _sideMuted = AppColors.cream.withValues(alpha: 0.68);
  static final Color _sideFaint = AppColors.cream.withValues(alpha: 0.42);
  static final Color _sideHover = AppColors.cream.withValues(alpha: 0.08);
  static final Color _sideLine = AppColors.cream.withValues(alpha: 0.1);

  Widget _buildSidebar({bool isTablet = false}) {
    final width =
        isTablet
            ? (_sidebarCollapsed ? 70.0 : 200.0)
            : (_sidebarCollapsed ? 70.0 : 240.0);
    final chrome =
        Theme.of(context).appBarTheme.backgroundColor ?? AppColors.ink;

    return Container(
      width: width,
      color: chrome,
      child: Column(
        children: [
          _buildSidebarHeader(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
              children: [
                _buildNavItem(
                  Icons.schedule_outlined,
                  'Now',
                  _Section.dashboard,
                ),
                _buildNavItem(
                  Icons.groups_outlined,
                  T.v.people,
                  _Section.people,
                  badge: _totalPeopleCount,
                ),
                _buildNavItem(
                  Icons.event_note_outlined,
                  T.v.shifts,
                  _Section.sessions,
                ),
                _buildNavItem(Icons.fingerprint, 'Scanners', _Section.devices),
                _buildNavItem(
                  Icons.chat_bubble_outline_rounded,
                  'Messages',
                  _Section.chat,
                ),
                _buildNavItem(
                  Icons.event_busy_outlined,
                  T.v.leave,
                  _Section.timeOff,
                ),
                _buildNavItem(
                  Icons.insights_rounded,
                  'Reports',
                  _Section.reports,
                ),
              ],
            ),
          ),
          _buildSidebarFooter(),
        ],
      ),
    );
  }

  Widget _buildCollapseButton() {
    return IconButton(
      icon: Icon(
        _sidebarCollapsed ? Icons.chevron_right : Icons.chevron_left,
        color: _sideMuted,
        size: 20,
      ),
      style: IconButton.styleFrom(hoverColor: _sideHover),
      onPressed: () {
        setState(() => _sidebarCollapsed = !_sidebarCollapsed);
      },
      tooltip: _sidebarCollapsed ? 'Expand' : 'Collapse',
    );
  }

  Widget _buildSidebarHeader() {
    if (_sidebarCollapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 20, 8, 10),
        child: Column(
          children: [
            const ZendaLogo(size: 28),
            const SizedBox(height: 10),
            _buildCollapseButton(),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 20, 8, 14),
      child: Row(
        children: [
          const ZendaLogo(size: 30),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _school?.name ?? T.v.org,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.cream,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  T.v.admin,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _sideFaint, fontSize: 11.5),
                ),
              ],
            ),
          ),
          _buildCollapseButton(),
        ],
      ),
    );
  }

  Widget _buildSidebarFooter() {
    final email = AuthService.currentSession?.email ?? '';
    final initial = (email.isNotEmpty ? email : 'A')[0].toUpperCase();
    // Orange is for actions only: the account avatar stays on the shell.
    final avatar = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AppColors.shell2,
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: const TextStyle(
          color: AppColors.cream,
          fontWeight: FontWeight.w700,
          fontSize: 14,
        ),
      ),
    );
    final logout = IconButton(
      icon: Icon(Icons.logout_rounded, color: _sideMuted, size: 18),
      style: IconButton.styleFrom(hoverColor: _sideHover),
      visualDensity: VisualDensity.compact,
      onPressed: _logout,
      tooltip: 'Logout',
    );

    return Container(
      padding:
          _sidebarCollapsed
              ? const EdgeInsets.symmetric(horizontal: 8, vertical: 14)
              : const EdgeInsets.fromLTRB(16, 14, 8, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: _sideLine)),
      ),
      child:
          _sidebarCollapsed
              ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(message: email.isEmpty ? T.v.admin : email, child: avatar),
                  const SizedBox(height: 6),
                  logout,
                  AppVersionTag(color: _sideFaint, compact: true),
                ],
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      avatar,
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              T.v.admin,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.cream,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _sideFaint, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      logout,
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Theme',
                          style: TextStyle(
                            color: _sideMuted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const ThemeSwitcher(compact: true),
                      const SizedBox(width: 6),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppVersionTag(color: _sideFaint),
                  ),
                ],
              ),
    );
  }

  Widget _buildNavItem(
    IconData icon,
    String label,
    _Section section, {
    int indent = 0,
    int? badge,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSelected = _selected == section;
    final item = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _sidebarCollapsed ? 10 : 12,
        vertical: 2,
      ),
      child: Material(
        color: isSelected ? AppColors.cream : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          hoverColor: _sideHover,
          onTap: () => _select(section),
          child: Padding(
            padding:
                _sidebarCollapsed
                    ? const EdgeInsets.symmetric(vertical: 11)
                    : EdgeInsets.fromLTRB(14 + indent * 16.0, 10, 10, 10),
            child: Row(
              mainAxisAlignment:
                  _sidebarCollapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  color: isSelected ? colorScheme.primary : _sideMuted,
                  size: 19,
                ),
                if (!_sidebarCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: isSelected ? AppColors.ink : _sideMuted,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 14,
                        letterSpacing: -0.1,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (badge != null) _buildBadge(badge, selected: isSelected),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return _sidebarCollapsed ? Tooltip(message: label, child: item) : item;
  }

  Widget _buildBadge(int count, {bool selected = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color:
            selected
                ? AppColors.ink
                : AppColors.cream.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: AppColors.cream,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Main content router
  // ------------------------------------------------------------------

  Widget _buildMainContent() {
    if (_isLoading) return const ZLoading();

    final schools = _schoolsList;
    switch (_selected) {
      case _Section.dashboard:
        return _NowView(
          schoolId:
              (_schoolId ?? '').isNotEmpty ? _schoolId : _school?.id,
          devices: _devices,
          heartbeats: _heartbeats,
          heartbeatsReady: _heartbeatsReady,
          sessions: _sessions,
          onRefresh: _loadData,
          onNavigate: _select,
          onEnroll: _enrollOn,
        );
      case _Section.devices:
        if (context.isMobile && _mobileEnrollmentDevice != null) {
          return DeviceEnrollmentsScreen(
            embedded: true,
            device: _mobileEnrollmentDevice!,
            school: _school,
            teachers: _teachers,
            workers: _workers,
            users: _users,
          );
        }
        return _DevicesView(
          devices: _devices,
          heartbeats: _heartbeats,
          school: _school,
          teachers: _teachers,
          workers: _workers,
          users: _users,
          searchQuery: _deviceSearchQuery,
          statusFilter: _deviceStatusFilter,
          onSearchChanged: (v) => setState(() => _deviceSearchQuery = v),
          onStatusFilterChanged: (v) => setState(() => _deviceStatusFilter = v),
          onChanged: _loadData,
          onOpenEnrollmentsInShell:
              context.isMobile ? _openMobileEnrollments : null,
        );
      case _Section.sessions:
        return SessionsScreen(
          schools: schools,
          onDataChanged: _loadData,
          showSchoolFilter: false,
        );
      case _Section.timeOff:
        return StaffTimeOffScreen(
          schools: schools,
          onDataChanged: _loadData,
          showSchoolFilter: false,
        );
      case _Section.people:
        return AllPeopleScreen(
          schools: schools,
          onDataChanged: _loadData,
        );
      case _Section.reports:
        return const ReportsView();
      case _Section.chat:
        return ChatListScreen(
          embedded: true,
          students: _students,
          userType: MessageSender.school,
          userName: _school?.name ?? T.v.admin,
        );
    }
  }
}

// ----------------------------------------------------------------------
// Now view: the current shift at a glance
// ----------------------------------------------------------------------

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "21:14" for today or yesterday, "3 Nov" before that.
String _clockOrDate(DateTime t, DateTime now) {
  final day = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(day).inDays;
  if (days <= 1) return _hm(t);
  return '${t.day} ${_months[t.month - 1]}';
}

/// "just now", "12 min ago", "9 h ago", "3 d ago".
String _ago(DateTime t, DateTime now) {
  final age = now.difference(t);
  if (age.isNegative || age.inSeconds < 60) return 'just now';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  if (age.inHours < 24) return '${age.inHours} h ago';
  return '${age.inDays} d ago';
}

/// "Last seen 21:14 · 9 h ago" / "Never seen".
String _lastSeenLine(DateTime? seen, DateTime now) {
  if (seen == null) return 'Never seen';
  return 'Last seen ${_clockOrDate(seen, now)} · ${_ago(seen, now)}';
}

String _deviceName(Device d) {
  final name = (d.deviceName ?? '').trim();
  return name.isEmpty ? d.deviceId : name;
}

/// Status tag for a scanner, from [DeviceHeartbeatService.effectiveStatus].
Widget _scannerTag(String status) {
  switch (status) {
    case 'active':
      return const ZTag('Online', tone: ZTone.good);
    case 'maintenance':
      return const ZTag('Maintenance', tone: ZTone.warn);
    default:
      return const ZTag('Offline', tone: ZTone.bad);
  }
}

class _NowView extends StatefulWidget {
  /// Organisation whose "On my way" positions are shown.
  final String? schoolId;
  final List<Device> devices;
  final Map<String, DeviceHeartbeat> heartbeats;

  /// False until the first heartbeat fetch lands (no false "offline" alert).
  final bool heartbeatsReady;
  final List<Session> sessions;
  final Future<void> Function() onRefresh;
  final ValueChanged<_Section> onNavigate;
  final ValueChanged<Device> onEnroll;

  const _NowView({
    required this.schoolId,
    required this.devices,
    required this.heartbeats,
    required this.heartbeatsReady,
    required this.sessions,
    required this.onRefresh,
    required this.onNavigate,
    required this.onEnroll,
  });

  @override
  State<_NowView> createState() => _NowViewState();
}

class _NowViewState extends State<_NowView> {
  /// Keeps the "On the way" stream + map when the layout switches columns.
  final _onTheWayKey = GlobalKey();
  final _myShiftKey = GlobalKey();
  Timer? _boardTimer;
  Session? _session;
  ShiftBoard? _board;
  bool _boardLoading = false;
  bool _boardFailed = false;
  int _boardToken = 0;

  @override
  void initState() {
    super.initState();
    _refreshBoard(rebuild: false);
    // Clock-ins land all the time at shift start: re-read every minute.
    _boardTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _refreshBoard(),
    );
  }

  @override
  void didUpdateWidget(covariant _NowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.sessions, widget.sessions)) return;
    final best = _bestShift();
    if (best?.id != _session?.id) {
      _refreshBoard(rebuild: false);
    } else {
      _session = best;
    }
  }

  @override
  void dispose() {
    _boardTimer?.cancel();
    super.dispose();
  }

  Session? _bestShift() {
    final today = ShiftBoardService.shiftsForToday(widget.sessions);
    return today.isEmpty ? null : today.first;
  }

  /// Re-picks today's best shift and reloads its board. [rebuild] is false
  /// from initState / didUpdateWidget, where a build follows anyway.
  Future<void> _refreshBoard({bool rebuild = true}) async {
    final session = _bestShift();
    final changed = session?.id != _session?.id;
    void apply() {
      _session = session;
      if (changed) {
        _board = null;
        _boardFailed = false;
      }
      _boardLoading = session != null && _board == null;
    }

    if (rebuild && mounted) {
      setState(apply);
    } else {
      apply();
    }
    final token = ++_boardToken;
    if (session == null) return;
    try {
      final board = await ShiftBoardService.load(session);
      if (!mounted || token != _boardToken) return;
      setState(() {
        _board = board;
        _boardLoading = false;
        _boardFailed = false;
      });
    } catch (_) {
      if (!mounted || token != _boardToken) return;
      setState(() {
        _boardLoading = false;
        _boardFailed = _board == null;
      });
    }
  }

  Future<void> _pullToRefresh() async {
    await widget.onRefresh();
    await _refreshBoard();
  }

  String _status(Device d) =>
      DeviceHeartbeatService.effectiveStatus(d, widget.heartbeats);

  Future<void> _call(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.isEmpty) return;
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: digits));
    } catch (_) {
      ok = false;
    }
    if (ok || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text("Can't call $phone")));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final mobile = context.isMobile;
    final padding =
        mobile
            ? const EdgeInsets.fromLTRB(12, 12, 12, 20)
            : const EdgeInsets.fromLTRB(24, 20, 24, 24);

    final offline =
        widget.heartbeatsReady
            ? widget.devices.where((d) => _status(d) == 'offline').toList()
            : const <Device>[];
    final alert = offline.isEmpty ? null : _scannerAlert(offline, now);
    final shiftCard = _shiftCard(now);
    // The manager may be on a shift too (anyone on a shift is an attendee).
    final myShift = MyShiftCard(key: _myShiftKey);
    final onTheWay = OnTheWayCard(
      key: _onTheWayKey,
      schoolId: widget.schoolId,
      devices: widget.devices,
      onPinScanners: () => widget.onNavigate(_Section.devices),
    );
    final board = _board;
    final notIn = board == null ? const <Widget>[] : _notInSection(board);
    final checkIns = board == null ? const <Widget>[] : _checkInsSection(board);
    final scanners = _scannersSection(now);

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = constraints.maxWidth - padding.horizontal;
        final side = [...notIn, ...checkIns];
        final twoColumns = contentWidth >= 900 && side.isNotEmpty;
        final Widget body;
        if (twoColumns) {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (alert != null) ...[alert, const SizedBox(height: 10)],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [myShift, shiftCard, onTheWay, ...scanners],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: side,
                    ),
                  ),
                ],
              ),
            ],
          );
        } else {
          body = Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (alert != null) ...[alert, const SizedBox(height: 10)],
                  myShift,
                  shiftCard,
                  onTheWay,
                  ...notIn,
                  ...checkIns,
                  ...scanners,
                ],
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _pullToRefresh,
          child: ListView(
            padding: padding,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              // Phones show the site name in the app bar instead.
              if (!mobile) ...[
                const ZPageHeader(title: 'Now'),
                const SizedBox(height: 14),
              ],
              body,
            ],
          ),
        );
      },
    );
  }

  /// Basalt strip: hi-vis dot · what is wrong · when · Check.
  Widget _scannerAlert(List<Device> offline, DateTime now) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final single = offline.length == 1;
    final title =
        single
            ? '${_deviceName(offline.first)} offline'
            : '${offline.length} scanners offline';
    final detail =
        single
            ? _lastSeenLine(
              DeviceHeartbeatService.lastSeen(offline.first, widget.heartbeats),
              now,
            )
            : offline.map(_deviceName).join(' · ');
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: dark ? AppColors.neutralDarkSurfaceAlt : AppColors.ink,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppColors.hivis,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.cream,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.onShellMuted,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton(
              onPressed: () => widget.onNavigate(_Section.devices),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.orangeAction,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Check'),
            ),
          ],
        ),
      ),
    );
  }

  /// Shift card / 'Not in yet · All' -> today's roster for that shift (1 tap).
  Future<void> _openRoster(ShiftBoard board) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ShiftRosterScreen(session: board.session)),
    );
    if (mounted) _refreshBoard();
  }

  Widget _shiftCard(DateTime now) {
    final v = T.v;
    final board = _board;
    if (board != null) {
      return ShiftNowCard(
        board: board,
        now: now,
        onTap: () => _openRoster(board),
      );
    }
    if (_session == null) {
      return _EmptyCard(
        title: 'No ${v.l(v.shift)} today',
        action: ElevatedButton.icon(
          onPressed: () => widget.onNavigate(_Section.sessions),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text('New ${v.l(v.shift)}'),
        ),
      );
    }
    if (_boardFailed && !_boardLoading) {
      return _EmptyCard(
        title: "Couldn't load the ${v.l(v.shift)}",
        action: OutlinedButton.icon(
          onPressed: _refreshBoard,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Retry'),
        ),
      );
    }
    return const ShiftNowSkeleton();
  }

  List<Widget> _notInSection(ShiftBoard board) {
    final missing = board.missing;
    if (missing.isEmpty) return const [];
    return [
      _SectionHead(
        title: 'Not in yet',
        count: missing.length,
        action: 'All',
        onAction: () => _openRoster(board),
      ),
      ZListCard(
        children: [
          for (final e in missing.take(5))
            _PersonRow(
              key: ValueKey('out-${e.kind}-${e.id}'),
              entry: e,
              trailing:
                  (e.phone ?? '').trim().isEmpty
                      ? null
                      : IconButton.outlined(
                        tooltip: 'Call',
                        onPressed: () => _call(e.phone!),
                        icon: const Icon(Icons.call_outlined, size: 18),
                        style: IconButton.styleFrom(
                          fixedSize: const Size(36, 36),
                          minimumSize: const Size(36, 36),
                          foregroundColor:
                              Theme.of(context).colorScheme.onSurface,
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _checkInsSection(ShiftBoard board) {
    final latest = board.clockIns.reversed.take(5).toList();
    if (latest.isEmpty) return const [];
    return [
      const _SectionHead(title: 'Last check-ins'),
      ZListCard(
        children: [
          for (final e in latest)
            _PersonRow(
              key: ValueKey('in-${e.kind}-${e.id}'),
              entry: e,
              trailing: _CheckInTime(entry: e),
            ),
        ],
      ),
    ];
  }

  List<Widget> _scannersSection(DateTime now) {
    int rank(String status) => switch (status) {
      'offline' => 0,
      'maintenance' => 1,
      _ => 2,
    };
    final devices = [...widget.devices]..sort((a, b) {
      final r = rank(_status(a)).compareTo(rank(_status(b)));
      if (r != 0) return r;
      return _deviceName(a).toLowerCase().compareTo(_deviceName(b).toLowerCase());
    });
    final shown = devices.take(3).toList();
    void openAll() => widget.onNavigate(_Section.devices);
    return [
      _SectionHead(
        title: 'Scanners',
        count: devices.isEmpty ? null : devices.length,
        action: devices.isEmpty ? null : 'All',
        onAction: openAll,
      ),
      if (devices.isEmpty)
        _EmptyCard(
          title: 'No scanners yet',
          action: OutlinedButton.icon(
            onPressed: openAll,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add scanner'),
          ),
        )
      else
        ZListCard(
          children: [
            for (final d in shown)
              _ScannerRow(
                key: ValueKey('scanner-${d.id ?? d.deviceId}'),
                device: d,
                status: widget.heartbeatsReady ? _status(d) : null,
                lastSeen: DeviceHeartbeatService.lastSeen(d, widget.heartbeats),
                now: now,
                onEnroll: () => widget.onEnroll(d),
              ),
          ],
        ),
    ];
  }
}

/// "Not in yet · 6" ............ All
class _SectionHead extends StatelessWidget {
  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;

  const _SectionHead({
    required this.title,
    this.count,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: s.onSurfaceVariant,
    );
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
                    TextSpan(text: title),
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
                style: style,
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

/// Avatar · name · "role · CODE" · one trailing element.
class _PersonRow extends StatelessWidget {
  final RosterEntry entry;
  final Widget? trailing;

  const _PersonRow({super.key, required this.entry, this.trailing});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final role =
        (entry.role ?? '').trim().isNotEmpty
            ? entry.role!.trim()
            : (entry.kind == 'student' ? T.v.member : null);
    final code = (entry.code ?? '').trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      child: Row(
        children: [
          ZAvatar(entry.name, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    color: s.onSurface,
                  ),
                ),
                if (role != null || code.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (role != null) TextSpan(text: role),
                        if (role != null && code.isNotEmpty)
                          const TextSpan(text: ' · '),
                        if (code.isNotEmpty)
                          TextSpan(
                            text: code,
                            style: AppTheme.mono(fontSize: 11.5, color: meta),
                          ),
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
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Clock-in time (mono) with a "+4 min" tag when late.
class _CheckInTime extends StatelessWidget {
  final RosterEntry entry;
  const _CheckInTime({required this.entry});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final isLate = entry.state == CheckState.late;
    final minutes = entry.minutesLate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          entry.clockIn == null ? '—' : _hm(entry.clockIn!),
          style: AppTheme.mono(fontSize: 13, color: s.onSurface),
        ),
        if (isLate) ...[
          const SizedBox(height: 3),
          ZTag(
            minutes == null || minutes == 0 ? 'Late' : '+$minutes min',
            tone: ZTone.warn,
          ),
        ],
      ],
    );
  }
}

/// Scanner row: name · last seen · status tag · Enroll (2 taps to enroll).
class _ScannerRow extends StatelessWidget {
  final Device device;

  /// Null until the first heartbeat fetch lands.
  final String? status;
  final DateTime? lastSeen;
  final DateTime now;
  final VoidCallback onEnroll;

  const _ScannerRow({
    super.key,
    required this.device,
    required this.status,
    required this.lastSeen,
    required this.now,
    required this.onEnroll,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final location = (device.location ?? '').trim();
    final seen =
        lastSeen == null ? 'Never seen' : 'Seen ${_ago(lastSeen!, now)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _deviceName(device),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    color: s.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  location.isEmpty ? seen : '$location · $seen',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: zMeta(context)),
                ),
              ],
            ),
          ),
          if (status != null) ...[
            const SizedBox(width: 8),
            _scannerTag(status!),
          ],
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: onEnroll,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              side: BorderSide(color: s.outlineVariant, width: 1.5),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Enroll'),
          ),
        ],
      ),
    );
  }
}

/// Empty state that teaches the next step: a title and one button.
class _EmptyCard extends StatelessWidget {
  final String title;
  final Widget action;

  const _EmptyCard({required this.title, required this.action});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ZCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: s.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          action,
        ],
      ),
    );
  }
}

/// Scanner form row: "Check-in point · Pinned -1.9441, 30.0619" + Set pin /
/// Change (opens the map picker). Bordered like the text fields above it.
class _CheckInPointRow extends StatelessWidget {
  final LatLng? pin;
  final VoidCallback? onPick;

  /// Removes the pin (shown only while pinned).
  final VoidCallback? onClear;

  const _CheckInPointRow({
    required this.pin,
    required this.onPick,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final p = pin;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: s.outlineVariant),
      ),
      child: Row(
        children: [
          // Phones: the coordinates need the room more than the icon.
          if (!zIsCompact(context)) ...[
            Icon(Icons.place_outlined, size: 20, color: s.onSurfaceVariant),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Check-in point',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: p == null ? 'Not pinned' : 'Pinned'),
                      if (p != null) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(
                          text:
                              '${p.latitude.toStringAsFixed(4)}, '
                              '${p.longitude.toStringAsFixed(4)}',
                          style: AppTheme.mono(fontSize: 12, color: meta),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p == null ? s.onSurfaceVariant : s.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (p != null && onClear != null)
            IconButton(
              onPressed: onClear,
              tooltip: 'Remove pin',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 18, color: s.onSurfaceVariant),
            ),
          OutlinedButton(
            onPressed: onPick,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              side: BorderSide(color: s.outlineVariant, width: 1.5),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(p == null ? 'Set pin' : 'Change'),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Scanners view (section enum keeps the name 'devices')
// ----------------------------------------------------------------------

class _DevicesView extends StatefulWidget {
  final List<Device> devices;

  /// From the dashboard state (one fetch, one rule for every status).
  final Map<String, DeviceHeartbeat> heartbeats;
  final School? school;
  final List<Teacher> teachers;
  final List<Worker> workers;
  final List<app_user.AppUser> users;
  final String searchQuery;
  final String statusFilter;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onStatusFilterChanged;
  final VoidCallback onChanged;
  final ValueChanged<Device>? onOpenEnrollmentsInShell;

  const _DevicesView({
    required this.devices,
    required this.heartbeats,
    required this.school,
    required this.teachers,
    required this.workers,
    this.users = const [],
    required this.searchQuery,
    required this.statusFilter,
    required this.onSearchChanged,
    required this.onStatusFilterChanged,
    required this.onChanged,
    this.onOpenEnrollmentsInShell,
  });

  @override
  State<_DevicesView> createState() => _DevicesViewState();
}

class _DevicesViewState extends State<_DevicesView> {
  /// Heartbeats are fetched by the dashboard every 15 s; this ticker only
  /// re-evaluates freshness so a silent scanner ages out to offline.
  Timer? _heartbeatUiTimer;

  @override
  void initState() {
    super.initState();
    _heartbeatUiTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _heartbeatUiTimer?.cancel();
    super.dispose();
  }

  DeviceHeartbeat? _heartbeatFor(Device device) {
    return widget.heartbeats[device.deviceId];
  }

  String _effectiveStatus(Device device) =>
      DeviceHeartbeatService.effectiveStatus(device, widget.heartbeats);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final padding =
        context.isMobile
            ? const EdgeInsets.fromLTRB(16, 14, 16, 16)
            : const EdgeInsets.fromLTRB(24, 20, 24, 24);

    final filtered =
        widget.devices.where((d) {
          final status = _effectiveStatus(d);
          if (widget.statusFilter != 'all' && status != widget.statusFilter) {
            return false;
          }
          if (widget.searchQuery.isNotEmpty) {
            final q = widget.searchQuery.toLowerCase();
            final name = (d.deviceName ?? '').toLowerCase();
            final id = d.deviceId.toLowerCase();
            final loc = (d.location ?? '').toLowerCase();
            if (!name.contains(q) && !id.contains(q) && !loc.contains(q)) {
              return false;
            }
          }
          return true;
        }).toList();

    final active =
        widget.devices.where((d) => _effectiveStatus(d) == 'active').length;
    final offline =
        widget.devices.where((d) => _effectiveStatus(d) == 'offline').length;
    final maintenance =
        widget.devices
            .where((d) => _effectiveStatus(d) == 'maintenance')
            .length;

    return LayoutBuilder(
      builder: (context, viewportConstraints) {
        final minScrollContentHeight =
            viewportConstraints.maxHeight.isFinite
                ? (viewportConstraints.maxHeight - padding.vertical).clamp(
                  0.0,
                  double.infinity,
                )
                : 0.0;
        // Rows collapse edit/delete into a "more" menu whenever the list card
        // is too narrow for badge + enrollments button + two icon actions.
        final compactRows =
            viewportConstraints.maxWidth - padding.horizontal < 760;
        return SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minScrollContentHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(),
                const SizedBox(height: 14),
                _buildFilters(
                  // Chips need ~400 px: stack under the search until wide.
                  viewportConstraints.maxWidth < 900,
                  active: active,
                  offline: offline,
                  maintenance: maintenance,
                ),
                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  const SizedBox(
                    width: double.infinity,
                    child: ZEmpty(
                      icon: Icons.devices_other,
                      title: 'No matches',
                      message: 'Try a different search or status.',
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: ZCard(
                      padding: EdgeInsets.zero,
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: filtered.length,
                        separatorBuilder:
                            (_, __) => Divider(
                              height: 1,
                              color: colorScheme.outlineVariant,
                            ),
                        itemBuilder:
                            (_, i) => KeyedSubtree(
                              key: ValueKey(filtered[i].id ?? filtered[i].deviceId),
                              child: _buildRow(
                                filtered[i],
                                compact: compactRows,
                              ),
                            ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader() {
    final total = widget.devices.length;
    return ZPageHeader(
      title: total == 0 ? 'Scanners' : '$total ${total == 1 ? 'scanner' : 'scanners'}',
      actions: [
        ElevatedButton.icon(
          onPressed: () => _showFormDialog(),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add scanner'),
        ),
      ],
    );
  }

  /// Search on its own line on phones; status as chips with live counts
  /// (all from [DeviceHeartbeatService.effectiveStatus]).
  Widget _buildFilters(
    bool stacked, {
    required int active,
    required int offline,
    required int maintenance,
  }) {
    final search = TextField(
      decoration: const InputDecoration(
        hintText: 'Search name, ID or place',
        prefixIcon: Icon(Icons.search_rounded),
      ),
      onChanged: widget.onSearchChanged,
    );
    const values = ['all', 'active', 'offline', 'maintenance'];
    final selected = values.indexOf(widget.statusFilter);
    final chips = ZFilterChips(
      labels: const ['All', 'Online', 'Offline', 'Maintenance'],
      counts: [null, active, offline, maintenance],
      selected: selected < 0 ? 0 : selected,
      onSelected: (i) => widget.onStatusFilterChanged(values[i]),
    );

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [search, const SizedBox(height: 10), chips],
      );
    }

    return Row(
      children: [
        Expanded(child: search),
        const SizedBox(width: 12),
        chips,
      ],
    );
  }

  Widget _buildRow(Device device, {required bool compact}) {
    final colorScheme = Theme.of(context).colorScheme;
    final isMobile = compact;
    final now = DateTime.now();
    final heartbeat = _heartbeatFor(device);
    final status = _effectiveStatus(device);
    final seen = DeviceHeartbeatService.lastSeen(device, widget.heartbeats);
    final hasName = (device.deviceName ?? '').trim().isNotEmpty;
    final subtitleParts = <String>[
      if (hasName) device.deviceId,
      if (device.location != null && device.location!.trim().isNotEmpty)
        device.location!,
      if (!device.hasPin) 'No pin',
      if (status == 'active' && seen != null)
        'Seen ${_ago(seen, now)}'
      else
        _lastSeenLine(seen, now),
      if ((heartbeat?.ip ?? '').isNotEmpty && heartbeat!.ip != 'Unknown')
        heartbeat.ip!,
      if (heartbeat?.rssi != null) '${heartbeat!.rssi} dBm',
    ];

    final title = hasName ? device.deviceName! : device.deviceId;
    final text = _deviceText(
      colorScheme,
      title: title,
      monoTitle: !hasName,
      subtitle: subtitleParts.join(' · '),
    );

    // Tapping the row edits the device (1 tap); Enroll / Enrolled stay visible.
    if (isMobile) {
      return InkWell(
        onTap: () => _showFormDialog(device: device),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ZIconBox(Icons.fingerprint, size: 36),
                  const SizedBox(width: 12),
                  Expanded(child: text),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: Icon(
                      Icons.more_vert_rounded,
                      color: colorScheme.onSurfaceVariant,
                      size: 20,
                    ),
                    onSelected: (v) {
                      if (v == 'edit') _showFormDialog(device: device);
                      if (v == 'delete') _confirmDelete(device);
                    },
                    itemBuilder:
                        (_) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.edit_outlined, size: 20),
                              title: Text('Edit'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.delete_outline,
                                size: 20,
                                color: colorScheme.error,
                              ),
                              title: Text(
                                'Delete',
                                style: TextStyle(color: colorScheme.error),
                              ),
                            ),
                          ),
                        ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 48, right: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _scannerTag(status),
                    ElevatedButton.icon(
                      onPressed: () => _enrollDirect(device),
                      icon: const Icon(Icons.person_add_alt_1, size: 16),
                      label: const Text('Enroll'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openEnrollments(device),
                      icon: const Icon(Icons.list_alt_rounded, size: 16),
                      label: const Text('Enrolled'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return InkWell(
      onTap: () => _showFormDialog(device: device),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            const ZIconBox(Icons.fingerprint, size: 36),
            const SizedBox(width: 12),
            Expanded(child: text),
            const SizedBox(width: 12),
            _scannerTag(status),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: () => _enrollDirect(device),
              icon: const Icon(Icons.person_add_alt_1, size: 16),
              label: const Text('Enroll'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _openEnrollments(device),
              icon: const Icon(Icons.list_alt_rounded, size: 16),
              label: const Text('Enrolled'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            ZRowAction(
              icon: Icons.edit_outlined,
              tooltip: 'Edit scanner',
              onPressed: () => _showFormDialog(device: device),
            ),
            ZRowAction(
              icon: Icons.delete_outline,
              tooltip: 'Delete scanner',
              danger: true,
              onPressed: () => _confirmDelete(device),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deviceText(
    ColorScheme colorScheme, {
    required String title,
    required String subtitle,
    bool monoTitle = false,
  }) {
    final titleStyle = TextStyle(
      color: colorScheme.onSurface,
      fontWeight: FontWeight.w600,
      fontSize: 15,
      letterSpacing: -0.15,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style:
              monoTitle
                  ? AppTheme.mono(fontSize: 14, color: colorScheme.onSurface)
                  : titleStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }

  void _openEnrollments(Device device) {
    if (widget.onOpenEnrollmentsInShell != null) {
      widget.onOpenEnrollmentsInShell!(device);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => DeviceEnrollmentsScreen(
              device: device,
              school: widget.school,
              teachers: widget.teachers,
              workers: widget.workers,
              users: widget.users,
            ),
      ),
    );
  }

  /// Device card -> Enroll -> tap a person. Two taps, no screen in between.
  Future<void> _enrollDirect(Device device) async {
    final result = await DeviceEnrollmentsScreen.showEnrollDialog(
      context,
      device: device,
      school: widget.school,
      teachers: widget.teachers,
      workers: widget.workers,
      users: widget.users,
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${result.name} enrolled · slot ${result.slotId}')),
    );
    widget.onChanged();
  }

  void _showFormDialog({Device? device}) {
    final deviceIdController = TextEditingController(
      text: device?.deviceId ?? '',
    );
    final nameController = TextEditingController(
      text: device?.deviceName ?? '',
    );
    final locationController = TextEditingController(
      text: device?.location ?? '',
    );
    String deviceType = device?.deviceType ?? 'fingerprint_scanner';
    String status = device?.status ?? 'offline';
    LatLng? pin =
        device != null && device.hasPin
            ? LatLng(device.latitude!, device.longitude!)
            : null;
    bool isSaving = false;
    final isEdit = device != null;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogCtx) => StatefulBuilder(
            builder: (dialogCtx, setStateDialog) {
              InputDecoration field(String label, {bool required = false}) =>
                  InputDecoration(labelText: required ? '$label *' : label);

              return AlertDialog(
                title: Text(isEdit ? 'Edit scanner' : 'Add scanner'),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: deviceIdController,
                          enabled: !isEdit,
                          decoration: field('Device ID', required: true),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: nameController,
                          decoration: field('Name'),
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: deviceType,
                          decoration: field('Type'),
                          items: const [
                            DropdownMenuItem(
                              value: 'fingerprint_scanner',
                              child: Text('Fingerprint Scanner'),
                            ),
                            DropdownMenuItem(
                              value: 'attendance_terminal',
                              child: Text('Attendance Terminal'),
                            ),
                            DropdownMenuItem(
                              value: 'other',
                              child: Text('Other'),
                            ),
                          ],
                          onChanged:
                              (v) => setStateDialog(
                                () => deviceType = v ?? 'fingerprint_scanner',
                              ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: locationController,
                          decoration: field('Location'),
                        ),
                        const SizedBox(height: 16),
                        _CheckInPointRow(
                          pin: pin,
                          onPick:
                              isSaving
                                  ? null
                                  : () async {
                                    final picked = await showLocationPicker(
                                      dialogCtx,
                                      initial: pin,
                                    );
                                    if (picked == null || !dialogCtx.mounted) {
                                      return;
                                    }
                                    setStateDialog(() => pin = picked);
                                  },
                          onClear:
                              isSaving
                                  ? null
                                  : () => setStateDialog(() => pin = null),
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: status,
                          decoration: field('Status'),
                          items: const [
                            DropdownMenuItem(
                              value: 'active',
                              child: Text('Active'),
                            ),
                            DropdownMenuItem(
                              value: 'offline',
                              child: Text('Offline'),
                            ),
                            DropdownMenuItem(
                              value: 'maintenance',
                              child: Text('Maintenance'),
                            ),
                          ],
                          onChanged:
                              (v) =>
                                  setStateDialog(() => status = v ?? 'offline'),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed:
                        isSaving
                            ? null
                            : () async {
                              if (deviceIdController.text.trim().isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Device ID required'),
                                  ),
                                );
                                return;
                              }
                              setStateDialog(() => isSaving = true);
                              try {
                                final updated = Device(
                                  id: device?.id,
                                  deviceId: deviceIdController.text.trim(),
                                  deviceName:
                                      nameController.text.trim().isEmpty
                                          ? null
                                          : nameController.text.trim(),
                                  deviceType: deviceType,
                                  schoolId:
                                      widget.school?.id ?? device?.schoolId,
                                  isActive: status == 'active',
                                  lastSeen: device?.lastSeen,
                                  isOnline: device?.isOnline,
                                  ip: device?.ip,
                                  rssi: device?.rssi,
                                  location:
                                      locationController.text.trim().isEmpty
                                          ? null
                                          : locationController.text.trim(),
                                  status: status,
                                  latitude: pin?.latitude,
                                  longitude: pin?.longitude,
                                );
                                if (isEdit) {
                                  await FirebaseService.updateDevice(updated);
                                } else {
                                  await FirebaseService.addDevice(updated);
                                }
                                if (!mounted || !dialogCtx.mounted) return;
                                Navigator.pop(dialogCtx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isEdit
                                          ? 'Scanner updated'
                                          : 'Scanner added',
                                    ),
                                  ),
                                );
                                widget.onChanged();
                              } catch (e) {
                                setStateDialog(() => isSaving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Error: $e')),
                                );
                              }
                            },
                    child: Text(
                      isSaving ? 'Saving…' : (isEdit ? 'Save' : 'Add'),
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }

  void _confirmDelete(Device device) {
    showDialog(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            title: Text('Delete ${device.deviceName ?? device.deviceId}?'),
            content: const Text('This can\'t be undone.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  try {
                    await FirebaseService.deleteDevice(device.id!);
                    if (!mounted || !dialogCtx.mounted) return;
                    Navigator.pop(dialogCtx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Scanner deleted')),
                    );
                    widget.onChanged();
                  } catch (e) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('Error: $e')));
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
  }
}
