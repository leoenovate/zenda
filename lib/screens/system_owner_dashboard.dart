import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:provider/provider.dart';
import '../models/school.dart';
import '../models/device.dart';
import '../models/user.dart' as app_user;
import '../models/session.dart';
import '../services/app_update/update_service.dart';
import '../services/fast_read.dart';
import '../widgets/z_loading.dart';
import '../widgets/app_update/update_overlay.dart';
import '../services/firebase_service.dart';
import '../services/auth_service.dart';
import '../services/app_ready.dart';
import '../services/auth_storage_service.dart';
import '../services/device_heartbeat_service.dart';
import '../services/live_location_service.dart';
import '../services/role_constants.dart';
import '../services/shift_board_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../utils/responsive_builder.dart';
import '../widgets/map/location_picker.dart';
import '../widgets/navigation/mobile_bottom_nav_shell.dart';
import '../widgets/navigation/mobile_nav_sheet.dart';
import '../widgets/theme/theme_switcher.dart';
import '../widgets/zenda_logo.dart';
import 'admin/teachers_screen.dart';
import 'admin/classes_screen.dart';
import 'admin/parents_screen.dart';
import 'reports_screen.dart';
import 'admin/sessions_screen.dart';
import 'admin/workers_screen.dart';
import 'admin/staff_time_off_screen.dart';
import 'admin/system_config_screen.dart';
import 'admin/device_enrollments_screen.dart';

class SystemOwnerDashboard extends StatefulWidget {
  const SystemOwnerDashboard({super.key});

  @override
  State<SystemOwnerDashboard> createState() => _SystemOwnerDashboardState();
}

class _SystemOwnerDashboardState extends State<SystemOwnerDashboard> {
  int _selectedIndex = 0;
  bool _sidebarCollapsed = false;
  bool _isLoading = true;

  List<School> schools = [];
  List<Device> devices = [];
  List<app_user.AppUser> users = [];

  /// All shifts (sessions); today's are picked with [ShiftBoardService].
  List<Session> sessions = [];

  // Scanner heartbeats (the one status rule), refreshed every 30 s.
  Map<String, DeviceHeartbeat> _heartbeats = const {};
  DateTime? _heartbeatsAt;
  bool _heartbeatBusy = false;
  Timer? _tick;

  // Today's shift boards, keyed by "sessionId@yyyy-mm-dd".
  final Map<String, ShiftBoard> _boards = {};
  final Map<String, DateTime> _boardsAt = {};
  final Set<String> _boardsLoading = {};
  final Set<String> _boardsFailed = {};
  bool _boardsScheduled = false;

  // "On my way" positions per organisation (first Now rows only).
  final Map<String, StreamSubscription<List<LiveLocation>>> _liveSubs = {};
  final Map<String, List<LiveLocation>> _onTheWay = {};

  // Schools view state
  String _searchQuery = '';
  final _schoolSearch = TextEditingController();
  _MobileSchoolDetail? _mobileSchoolDetail;

  @override
  void initState() {
    super.initState();
    // Reopen the section the user was going to when an update reloaded.
    final resume = UpdateService.instance.takeResumeSection('owner');
    _selectedIndex = int.tryParse(resume ?? '') ?? _selectedIndex;
    _loadData();
    // Background refresh found newer server data: re-read (from cache).
    FastRead.changes.addListener(_loadData);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _onTick());
  }

  @override
  void dispose() {
    FastRead.changes.removeListener(_loadData);
    _tick?.cancel();
    for (final sub in _liveSubs.values) {
      sub.cancel();
    }
    _liveSubs.clear();
    _schoolSearch.dispose();
    _deviceSearch.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final results = await Future.wait([
        FirebaseService.getSchools(),
        FirebaseService.getDevices(),
        FirebaseService.getUsers(),
        // Optional: without shifts the Now list just says "No shift today".
        FirebaseService.getSessions().catchError((_) => <Session>[]),
      ]);
      if (!mounted) {
        AppReady.release();
        return;
      }

      setState(() {
        schools = results[0] as List<School>;
        devices = results[1] as List<Device>;
        users = results[2] as List<app_user.AppUser>;
        sessions = results[3] as List<Session>;
        _isLoading = false;
        AppReady.release();
      });
      _refreshHeartbeats();
    } catch (e) {
      AppReady.release();
      if (!mounted) return;
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading data: $e')));
      }
    }
  }

  Future<void> _logout() async {
    await AuthService.signOut();
    await AuthStorageService.clearStoredLogin();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = context.isMobile;
    final isTablet = context.isTablet;
    final controller = context.watch<ThemeController>();
    // This dashboard was authored as a light-mode screen; we force a light
    // theme but let the primary hue follow the user's teal/orange choice.
    return Theme(
      data: AppTheme.light(primary: controller.primary),
      child:
          isMobile
              ? _buildMobileLayout()
              : Scaffold(
                body: Row(
                  children: [
                    _buildSidebar(isTablet: isTablet),
                    Expanded(child: _buildMainContent()),
                  ],
                ),
              ),
    );
  }

  // Phone bottom bar (Shift board order): Now · organisations · shifts ·
  // scanners are one tap each; everything else sits one level down in the
  // "More" sheet (2 taps).
  List<MobileNavDestination> get _mobileDestinations => [
    const MobileNavDestination(
      icon: Icons.schedule_outlined,
      selectedIcon: Icons.schedule_rounded,
      label: 'Now',
    ),
    MobileNavDestination(
      icon: Icons.apartment_outlined,
      selectedIcon: Icons.apartment_rounded,
      label: T.v.orgs,
    ),
    MobileNavDestination(
      icon: Icons.calendar_today_outlined,
      selectedIcon: Icons.calendar_today_rounded,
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
    switch (_selectedIndex) {
      case 0:
        return 0;
      case 1:
        return 1;
      case 6:
        return 2;
      case 2:
        return 3;
      default:
        return 4;
    }
  }

  String get _mobileSectionTitle {
    if (_mobileSchoolDetail != null) {
      return _mobileSchoolDetail!.school.name;
    }
    switch (_selectedIndex) {
      case 0:
        return 'Now';
      case 1:
        return T.v.orgs;
      case 2:
        return 'Scanners';
      case 3:
        return T.v.leads;
      case 4:
        return T.v.groups;
      case 5:
        return T.v.contacts;
      case 6:
        return T.v.shifts;
      case 7:
        return T.v.workers;
      case 8:
        return T.v.leave;
      case 9:
        return 'Reports';
      case 10:
        return 'System';
      default:
        return 'Zenda';
    }
  }

  void _onMobileNavTap(int index) {
    if (index == 4) {
      _showMobileMoreSheet();
      return;
    }
    final sectionIndex = switch (index) {
      0 => 0,
      1 => 1,
      2 => 6,
      3 => 2,
      _ => _selectedIndex,
    };
    if (sectionIndex == _selectedIndex && _mobileSchoolDetail == null) return;
    _goTo(sectionIndex);
  }

  /// Opens a shell section (sidebar, bottom bar, More sheet, dashboard links).
  void _goTo(int index) {
    // A waiting update switches here and reopens [index] on the new build.
    UpdateService.instance.navigated('owner', '$index');
    setState(() {
      _selectedIndex = index;
      _mobileSchoolDetail = null;
    });
    // "On my way" watches run only while Now is open.
    if (index != 0) _syncLiveWatch(on: false);
    // Scanner status shown on arrival is at most ~25 s old.
    final at = _heartbeatsAt;
    if (_statusSections.contains(index) &&
        (at == null ||
            DateTime.now().difference(at) > const Duration(seconds: 25))) {
      _refreshHeartbeats();
    }
  }

  void _showMobileMoreSheet() {
    showMobileNavSheet(
      context,
      title: 'More',
      // People first: they are the most-used sections after the bottom bar.
      // No group headers: seven rows read fine without them.
      items: [
        _moreItem(Icons.supervisor_account_outlined, T.v.leads, 3),
        _moreItem(Icons.engineering_outlined, T.v.workers, 7),
        _moreItem(Icons.contact_phone_outlined, T.v.contacts, 5),
        _moreItem(Icons.event_busy_outlined, T.v.leave, 8),
        _moreItem(Icons.groups_outlined, T.v.groups, 4),
        _moreItem(Icons.insights_rounded, 'Reports', 9),
        _moreItem(Icons.settings_outlined, 'System', 10),
      ],
      footerWidgets: [
        const Divider(height: 12),
        const ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          title: Text('Theme'),
          leading: Icon(Icons.palette_outlined),
          trailing: ThemeSwitcher(onAppBar: false),
        ),
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: const Icon(Icons.logout),
          title: const Text('Log out'),
          onTap: _logout,
        ),
      ],
    );
  }

  MobileNavSheetItem _moreItem(IconData icon, String label, int index) {
    return MobileNavSheetItem(
      icon: icon,
      label: label,
      selected: _selectedIndex == index,
      onTap: () => _goTo(index),
    );
  }

  Widget _buildMobileLayout() {
    final showingSchoolDetail = _mobileSchoolDetail != null;
    // Basalt app bar (from the theme) with the brand tile and the section
    // title, like the Shift board top bar. System Back closes an open
    // organisation first.
    return PopScope(
      canPop: !showingSchoolDetail,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _mobileSchoolDetail = null);
      },
      child: MobileBottomNavShell(
      appBar: AppBar(
        leading:
            showingSchoolDetail
                ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _mobileSchoolDetail = null),
                )
                : null,
        titleSpacing: showingSchoolDetail ? 0 : 16,
        title: Row(
          children: [
            if (!showingSchoolDetail) ...[
              _buildBrandMark(size: 28),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                _mobileSectionTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        automaticallyImplyLeading: showingSchoolDetail,
      ),
      body: _buildMainContent(),
      destinations: _mobileDestinations,
      selectedIndex: _mobileNavIndex,
      onDestinationSelected: _onMobileNavTap,
      ),
    );
  }

  Widget _buildSidebar({bool isTablet = false}) {
    // Auto-collapse sidebar on tablet, allow manual toggle on desktop
    final collapsed = _sidebarCollapsed;
    final sidebarWidth =
        isTablet ? (collapsed ? 76.0 : 220.0) : (collapsed ? 76.0 : 260.0);
    const faint = AppColors.onShellMuted;
    final hairline = AppColors.cream.withValues(alpha: 0.1);

    return Container(
      width: sidebarWidth,
      color: AppColors.ink,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Brand + collapse toggle
          Padding(
            padding: EdgeInsets.fromLTRB(collapsed ? 0 : 6, 0, 0, 10),
            child: Row(
              mainAxisAlignment:
                  collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                if (!collapsed) ...[
                  _buildBrandMark(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Zenda ',
                            style: TextStyle(
                              color: AppColors.cream,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const TextSpan(
                            text: 'admin',
                            style: TextStyle(
                              color: AppColors.onShellMuted,
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                IconButton(
                  icon: Icon(
                    collapsed ? Icons.chevron_right : Icons.chevron_left,
                    color: faint,
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() => _sidebarCollapsed = !_sidebarCollapsed);
                  },
                  tooltip: collapsed ? 'Expand' : 'Collapse',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          // Navigation items, grouped like the prototype shell
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _buildNavLabel('Overview'),
                _buildNavItem(Icons.schedule_outlined, 'Now', 0),
                _buildNavItem(Icons.insights_rounded, 'Reports', 9),
                _buildNavLabel(T.v.org),
                _buildNavItem(Icons.apartment_outlined, T.v.orgs, 1),
                _buildNavItem(Icons.fingerprint, 'Scanners', 2),
                _buildNavItem(Icons.calendar_today_outlined, T.v.shifts, 6),
                _buildNavItem(Icons.groups_outlined, T.v.groups, 4),
                _buildNavLabel(T.v.people),
                _buildNavItem(
                  Icons.supervisor_account_outlined,
                  T.v.leads,
                  3,
                ),
                _buildNavItem(Icons.contact_phone_outlined, T.v.contacts, 5),
                _buildNavItem(Icons.engineering_outlined, T.v.workers, 7),
                _buildNavItem(Icons.event_busy_outlined, T.v.leave, 8),
                _buildNavLabel('Platform'),
                _buildNavItem(Icons.settings_outlined, 'System', 10),
              ],
            ),
          ),
          // User profile section
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: hairline)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!collapsed)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: ThemeSwitcher(compact: true),
                  ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment:
                      collapsed
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: AppColors.shell2,
                        shape: BoxShape.circle,
                      ),
                      child: const Text(
                        'SO',
                        style: TextStyle(
                          color: AppColors.cream,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (!collapsed) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'System Owner',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.cream,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.logout, color: faint, size: 18),
                        onPressed: _logout,
                        tooltip: 'Log out',
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment:
                      collapsed ? Alignment.center : Alignment.centerLeft,
                  child: AppVersionTag(color: faint, compact: collapsed),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Basalt tile carrying the Zenda mark in hi-vis (sidebar + app bar).
  Widget _buildBrandMark({double size = 30}) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.shell2,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: ZendaLogo(size: size * 0.6, color: AppColors.hivis),
    );
  }

  Widget _buildNavLabel(String label) {
    if (_sidebarCollapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        child: Divider(
          height: 1,
          color: AppColors.cream.withValues(alpha: 0.1),
        ),
      );
    }
    // Sentence-case group label (no all-caps).
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.onShellMuted,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  /// Sidebar item: the selected one sits on a lighter basalt bar with a
  /// hi-vis icon (same mark as the phone bottom bar).
  Widget _buildNavItem(IconData icon, String label, int index) {
    final isSelected = _selectedIndex == index;
    final collapsed = _sidebarCollapsed;
    final fg = isSelected ? AppColors.cream : AppColors.onShellMuted;
    final item = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: isSelected ? AppColors.shell2 : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.cream.withValues(alpha: 0.06),
          onTap: () => _goTo(index),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 0 : 12,
              vertical: 10,
            ),
            child: Row(
              mainAxisAlignment:
                  collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  color: isSelected ? AppColors.hivis : fg,
                  size: 19,
                ),
                if (!collapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return collapsed ? Tooltip(message: label, child: item) : item;
  }

  Widget _buildMainContent() {
    if (_isLoading) return const ZLoading();

    // Phones: an organisation opened from Now or the list shows in place
    // (back returns to where it was opened).
    if (_mobileSchoolDetail != null) {
      final detail = _mobileSchoolDetail!;
      return _SchoolDetailsPanel(
        embedded: true,
        onClose: () => setState(() => _mobileSchoolDetail = null),
        onEdit: () {
          setState(() => _mobileSchoolDetail = null);
          _showEditSchoolDialog(detail.school);
        },
        school: detail.school,
        schoolDevices: detail.schoolDevices,
        schoolAdmins: detail.schoolAdmins,
        schoolSessions: detail.schoolSessions,
        heartbeats: _heartbeats,
        statusReady: _statusReady,
        onAddAdmin: () => _showAddAdminDialog(detail.school.id!),
        onEditAdmin: (admin) => _showEditAdminDialog(admin),
        onResetPassword: (admin) => _showResetPasswordDialog(admin),
        onDeactivateAdmin: (admin) => _showDeactivateAdminDialog(admin),
      );
    }

    switch (_selectedIndex) {
      case 0:
        return _buildDashboard();
      case 1:
        return _buildSchoolsView();
      case 2:
        return _buildDevicesView();
      case 3:
        return TeachersScreen(schools: schools, onDataChanged: _loadData);
      case 4:
        return ClassesScreen(schools: schools, onDataChanged: _loadData);
      case 5:
        return ParentsScreen(schools: schools, onDataChanged: _loadData);
      case 6:
        return SessionsScreen(schools: schools, onDataChanged: _loadData);
      case 7:
        return WorkersScreen(schools: schools, onDataChanged: _loadData);
      case 8:
        return StaffTimeOffScreen(schools: schools, onDataChanged: _loadData);
      case 9:
        return const ReportsView();
      case 10:
        return const SystemConfigScreen();
      default:
        return _buildDashboard();
    }
  }

  // ---------------------------------------------------------------------
  // Scanner status: the ONE rule (heartbeat freshness), never device.status
  // ---------------------------------------------------------------------

  /// Sections that show scanner status (Now, organisations, scanners).
  static const _statusSections = {0, 1, 2};

  /// True once the first heartbeat read finished (before that a scanner's
  /// status is unknown, never guessed).
  bool get _statusReady => _heartbeatsAt != null;

  /// `'active' | 'offline' | 'maintenance'` from the heartbeat.
  String _statusOf(Device d) =>
      DeviceHeartbeatService.effectiveStatus(d, _heartbeats);

  /// Status for display: null while the first heartbeat read is running.
  String? _shownStatus(Device d) => _statusReady ? _statusOf(d) : null;

  DateTime? _seenOf(Device d) => DeviceHeartbeatService.lastSeen(d, _heartbeats);

  /// Every 30 s while a status section is open: heartbeats, and on Now the
  /// shift boards older than 2 min.
  void _onTick() {
    if (!mounted || !_statusSections.contains(_selectedIndex)) return;
    _refreshHeartbeats();
    if (_selectedIndex == 0) {
      _ensureBoards(maxAge: const Duration(minutes: 2));
    }
  }

  Future<void> _refreshHeartbeats() async {
    if (_heartbeatBusy) return;
    if (devices.isEmpty) {
      if (mounted) setState(() => _heartbeatsAt = DateTime.now());
      return;
    }
    _heartbeatBusy = true;
    try {
      final heartbeats = await DeviceHeartbeatService.fetchHeartbeatsSafe(
        devices,
      );
      if (!mounted) return;
      setState(() {
        _heartbeats = heartbeats;
        _heartbeatsAt = DateTime.now();
      });
    } finally {
      _heartbeatBusy = false;
    }
  }

  String _deviceTitle(Device d) {
    final name = (d.deviceName ?? '').trim();
    return name.isNotEmpty ? name : d.deviceId;
  }

  String? _schoolNameFor(String? schoolId) {
    if (schoolId == null) return null;
    for (final school in schools) {
      if (school.id == schoolId) return school.name;
    }
    return null;
  }

  /// Offline first (most recently lost first), then maintenance, then online.
  List<Device> _byUrgency(Iterable<Device> list) {
    int rank(Device d) => switch (_shownStatus(d)) {
      'offline' => 0,
      'maintenance' => 1,
      _ => 2,
    };
    final out = list.toList();
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      final sa = _seenOf(a);
      final sb = _seenOf(b);
      if (sa != null && sb != null && sa != sb) return sb.compareTo(sa);
      if (sa != null && sb == null) return -1;
      if (sa == null && sb != null) return 1;
      return _deviceTitle(a).toLowerCase().compareTo(
        _deviceTitle(b).toLowerCase(),
      );
    });
    return out;
  }

  // ---------------------------------------------------------------------
  // Today's shift per organisation (read-only, lazy)
  // ---------------------------------------------------------------------

  /// Boards are loaded for at most this many organisations (the first rows).
  static const _boardLimit = 6;

  static DateTime? _clock(DateTime day, String? hhmm) {
    if (hhmm == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hhmm.trim());
    if (m == null) return null;
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
    );
  }

  /// 0 running now · 1 later today · 2 ended · 3 no shift today.
  static int _shiftPhase(Session? shift, DateTime now) {
    if (shift == null) return 3;
    final t = shift.effectiveTimesFor(now);
    final start = _clock(now, t.startTime);
    var end = _clock(now, t.endTime);
    if (start != null && end != null && end.isBefore(start)) {
      end = end.add(const Duration(days: 1)); // overnight shift
    }
    if (start != null && now.isBefore(start)) return 1;
    if (end != null && now.isAfter(end)) return 2;
    return 0;
  }

  String _boardKey(Session shift, DateTime now) =>
      '${shift.id}@${ShiftBoardService.dateKey(now)}';

  /// One row per organisation with today's best shift, running ones first.
  List<_OrgNow> _orgRows(DateTime now) {
    final byOrg = <String, List<Session>>{};
    for (final s in sessions) {
      byOrg.putIfAbsent(s.schoolId, () => []).add(s);
    }
    final rows = <_OrgNow>[];
    for (final school in schools) {
      final today = ShiftBoardService.shiftsForToday(
        byOrg[school.id] ?? const [],
        now: now,
      );
      final shift = today.isEmpty ? null : today.first;
      rows.add(_OrgNow(school, shift, _shiftPhase(shift, now)));
    }
    rows.sort((a, b) {
      final p = a.phase.compareTo(b.phase);
      if (p != 0) return p;
      return a.school.name.toLowerCase().compareTo(b.school.name.toLowerCase());
    });
    return rows;
  }

  /// Loads the boards of the first [_boardLimit] rows that have a shift.
  /// With [maxAge], boards older than that are reloaded (kept on screen
  /// meanwhile).
  void _ensureBoards({Duration? maxAge}) {
    final now = DateTime.now();
    for (final row in _orgRows(now).take(_boardLimit)) {
      final shift = row.shift;
      if (shift == null || shift.id == null) continue;
      final key = _boardKey(shift, now);
      if (_boardsLoading.contains(key)) continue;
      final at = _boardsAt[key];
      final due = at == null || (maxAge != null && now.difference(at) > maxAge);
      if (due) _loadBoard(shift, key);
    }
  }

  Future<void> _loadBoard(Session shift, String key) async {
    _boardsLoading.add(key);
    try {
      final board = await ShiftBoardService.load(shift);
      if (!mounted) return;
      setState(() {
        _boards[key] = board;
        _boardsFailed.remove(key);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _boardsFailed.add(key));
    } finally {
      _boardsAt[key] = DateTime.now();
      _boardsLoading.remove(key);
    }
  }

  /// Watches "On my way" positions for the organisations whose boards are
  /// loaded (the first [_boardLimit] Now rows); [on] false stops them all.
  void _syncLiveWatch({bool on = true}) {
    final wanted = <String>{
      if (on)
        for (final r in _orgRows(DateTime.now()).take(_boardLimit))
          if ((r.school.id ?? '').isNotEmpty) r.school.id!,
    };
    for (final id in _liveSubs.keys.toList()) {
      if (wanted.contains(id)) continue;
      _liveSubs.remove(id)?.cancel();
      _onTheWay.remove(id);
    }
    for (final id in wanted) {
      if (_liveSubs.containsKey(id)) continue;
      _liveSubs[id] = LiveLocationService.watchSchool(id).listen(
        (list) {
          if (!mounted) return;
          setState(() => _onTheWay[id] = list);
        },
        // Optional: without it the row just shows no "on the way" count.
        onError: (_) {},
      );
    }
  }

  /// People sharing a fresh position for [schoolId] (rechecked on rebuild,
  /// so a position that went stale drops out on the 30 s tick).
  int _onTheWayCount(String? schoolId) {
    final list = schoolId == null ? null : _onTheWay[schoolId];
    if (list == null) return 0;
    return list.where((l) => l.isFresh).length;
  }

  // ---------------------------------------------------------------------
  // Now (owner dashboard)
  // ---------------------------------------------------------------------

  Widget _buildDashboard() {
    final now = DateTime.now();
    final mobile = context.isMobile;
    if (!_boardsScheduled) {
      _boardsScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _boardsScheduled = false;
        if (mounted && _selectedIndex == 0) {
          _ensureBoards();
          _syncLiveWatch();
        }
      });
    }

    final padding =
        mobile
            ? const EdgeInsets.fromLTRB(12, 12, 12, 20)
            : context.isTablet
            ? const EdgeInsets.fromLTRB(20, 18, 20, 24)
            : const EdgeInsets.fromLTRB(28, 22, 28, 28);

    final offline =
        _byUrgency(
          devices.where((d) => _shownStatus(d) == 'offline'),
        ).toList();
    final orgs = _buildOrgsNow(_orgRows(now), now);
    final scanners = _buildScannersNow();

    return SingleChildScrollView(
      padding: padding,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Phones: the app bar already says "Now"; actions sit last.
              if (!mobile) ...[
                ZPageHeader(title: 'Now', actions: _dashboardActions()),
                const SizedBox(height: 16),
              ],
              ..._buildOfflineAlerts(offline),
              LayoutBuilder(
                builder: (context, c) {
                  if (c.maxWidth < 900) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [orgs, const SizedBox(height: 4), scanners],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: orgs),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: scanners),
                    ],
                  );
                },
              ),
              if (mobile) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: _dashboardActions(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Working shortcuts only, as small outlined buttons; rare maintenance
  /// jobs sit in one overflow menu.
  List<Widget> _dashboardActions() {
    final v = T.v;
    final s = Theme.of(context).colorScheme;
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    return [
      OutlinedButton.icon(
        onPressed: _showAddSchoolDialog,
        style: style,
        icon: const Icon(Icons.add_rounded, size: 16),
        label: Text('Add ${v.l(v.org)}'),
      ),
      OutlinedButton.icon(
        onPressed: () => _showDeviceFormDialog(),
        style: style,
        icon: const Icon(Icons.fingerprint, size: 16),
        label: const Text('Add scanner'),
      ),
      OutlinedButton.icon(
        onPressed: () => _goTo(9),
        style: style,
        icon: const Icon(Icons.insights_rounded, size: 16),
        label: const Text('Reports'),
      ),
      PopupMenuButton<String>(
        tooltip: 'Maintenance',
        icon: Icon(Icons.more_horiz_rounded, color: s.onSurfaceVariant),
        style: IconButton.styleFrom(
          fixedSize: const Size(36, 36),
          minimumSize: const Size(36, 36),
          side: BorderSide(color: s.outlineVariant),
        ),
        onSelected: (value) {
          if (value == 'periods') _runPeriodsMigration();
          if (value == 'roles') _runWorkerRolesMigration();
        },
        itemBuilder:
            (context) => [
              const PopupMenuItem(
                value: 'periods',
                child: Text('Migrate period data'),
              ),
              PopupMenuItem(
                value: 'roles',
                child: Text('Migrate ${v.l(v.worker)} roles'),
              ),
            ],
      ),
    ];
  }

  /// Section label with an optional link on the right ("All").
  Widget _sectionLabel(String title, {VoidCallback? onAll}) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 0, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: s.onSurfaceVariant,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onAll != null)
            TextButton(
              onPressed: onAll,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('All'),
            ),
        ],
      ),
    );
  }

  /// Basalt alert strips for offline scanners (one per scanner, or one
  /// summary strip when more than three are down).
  List<Widget> _buildOfflineAlerts(List<Device> offline) {
    if (offline.isEmpty) return const [];
    void check() {
      setState(() => _deviceStatusFilter = 'offline');
      _goTo(2);
    }

    if (offline.length > 3) {
      final names = offline.take(3).map(_deviceTitle).join(', ');
      return [
        _alertStrip(
          title: '${offline.length} scanners offline',
          meta: '$names…',
          onCheck: check,
        ),
        const SizedBox(height: 10),
      ];
    }
    return [
      for (final d in offline) ...[
        _alertStrip(
          title: '${_deviceTitle(d)} offline',
          meta: [
            if (_schoolNameFor(d.schoolId) != null) _schoolNameFor(d.schoolId)!,
            _seenLabel(_seenOf(d)),
          ].join(' · '),
          onCheck: check,
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  Widget _alertStrip({
    required String title,
    required String meta,
    required VoidCallback onCheck,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(12),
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
          const SizedBox(width: 10),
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
                  meta,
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
            onPressed: onCheck,
            style: ElevatedButton.styleFrom(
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
    );
  }

  /// "Organisations now": one row per organisation with its current shift.
  Widget _buildOrgsNow(List<_OrgNow> rows, DateTime now) {
    final v = T.v;
    final children = <Widget>[
      _sectionLabel('${v.orgs} now', onAll: schools.isEmpty ? null : () => _goTo(1)),
    ];
    if (schools.isEmpty) {
      children.add(
        ZEmpty(
          icon: Icons.apartment_rounded,
          title: 'No ${v.l(v.orgs)} yet',
          action: ElevatedButton.icon(
            onPressed: _showAddSchoolDialog,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text('Add ${v.l(v.org)}'),
          ),
        ),
      );
    } else {
      final shown = rows.take(_boardLimit).toList();
      children.add(
        ZListCard(
          children: [
            for (final r in shown)
              KeyedSubtree(
                key: ValueKey('now-${r.school.id ?? r.school.name}'),
                child: _buildOrgNowRow(r, now),
              ),
            if (rows.length > shown.length)
              InkWell(
                onTap: () => _goTo(1),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Text(
                    '+${rows.length - shown.length} more',
                    style: TextStyle(color: zMeta(context), fontSize: 13),
                  ),
                ),
              ),
          ],
        ),
      );
      // Nobody works a shift today: teach the next step.
      if (rows.every((r) => r.shift == null)) {
        children.add(
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: () => _goTo(6),
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('Set up ${v.l(v.shifts)}'),
              ),
            ),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _buildOrgNowRow(_OrgNow row, DateTime now) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final shift = row.shift;
    final key = shift == null ? null : _boardKey(shift, now);
    final board = key == null ? null : _boards[key];
    final failed = key != null && _boardsFailed.contains(key);
    final waiting =
        shift != null && shift.id != null && board == null && !failed;
    final notStarted =
        board != null && row.phase == 1 && board.clockIns.isEmpty;
    final mono = AppTheme.mono(fontSize: 12.5, color: s.onSurface);

    // Meta line: "Day shift · 06:00–14:00" or "No shift today".
    final metaSpans = <InlineSpan>[];
    if (shift == null) {
      metaSpans.add(TextSpan(text: 'No ${T.v.l(T.v.shift)} today'));
    } else {
      final t = shift.effectiveTimesFor(now);
      final name = (shift.name ?? '').trim();
      metaSpans.add(TextSpan(text: name.isEmpty ? T.v.shift : name));
      if (t.startTime != null) {
        metaSpans.add(const TextSpan(text: ' · '));
        metaSpans.add(
          TextSpan(
            text:
                t.endTime == null
                    ? t.startTime
                    : '${t.startTime}–${t.endTime}',
            style: AppTheme.mono(fontSize: 12, color: meta),
          ),
        );
      }
    }
    // "· 3 on the way": people sharing their position ("On my way").
    final onTheWay = _onTheWayCount(row.school.id);
    if (onTheWay > 0) {
      metaSpans.add(const TextSpan(text: ' · '));
      metaSpans.add(
        TextSpan(
          text: '$onTheWay on the way',
          style: AppTheme.mono(fontSize: 12, color: s.onSurface),
        ),
      );
    }

    // Trailing counts: "38 in · 4 late · 6 out".
    Widget? counts;
    if (board != null) {
      if (board.total == 0) {
        counts = Text(
          'No ${T.v.l(T.v.people)}',
          style: TextStyle(color: meta, fontSize: 12.5),
        );
      } else if (notStarted) {
        counts = Text('${board.total} expected', style: mono);
      } else {
        final sep = TextSpan(text: ' · ', style: TextStyle(color: meta));
        counts = Text.rich(
          TextSpan(
            style: mono,
            children: [
              TextSpan(text: '${board.onSite} in'),
              sep,
              TextSpan(
                text: '${board.late} late',
                style:
                    board.late > 0
                        ? const TextStyle(color: AppColors.orangeDeep)
                        : TextStyle(color: meta),
              ),
              sep,
              TextSpan(
                text: '${board.notIn} out',
                style:
                    board.notIn > 0
                        ? const TextStyle(color: AppColors.orangeAction)
                        : TextStyle(color: meta),
              ),
            ],
          ),
          maxLines: 1,
        );
      }
    } else if (waiting) {
      counts = _skeleton(width: 96, height: 10);
    } else if (failed) {
      counts = Text('—', style: mono);
    }

    Widget? bar;
    if (board != null && board.total > 0) {
      bar =
          notStarted
              ? _stackBar(0, 0, 0)
              : _stackBar(board.onSite, board.late, board.notIn);
    } else if (waiting) {
      bar = _stackBar(0, 0, 0);
    }

    return InkWell(
      onTap: () => _showSchoolDetails(row.school),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.school.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: s.onSurface,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (counts != null) ...[const SizedBox(width: 10), counts],
              ],
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: metaSpans),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: meta, fontSize: 12.5),
            ),
            if (bar != null) ...[const SizedBox(height: 8), bar],
          ],
        ),
      ),
    );
  }

  /// Thin stacked bar: on time (ink) · late (orangeMid) · not in (orange).
  Widget _stackBar(int onSite, int late, int notIn) {
    final s = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: ColoredBox(
          color: s.surfaceContainer,
          child: Row(
            children: [
              if (onSite > 0)
                Expanded(
                  flex: onSite,
                  child: const ColoredBox(color: AppColors.ink),
                ),
              if (late > 0)
                Expanded(
                  flex: late,
                  child: const ColoredBox(color: AppColors.orangeMid),
                ),
              if (notIn > 0)
                Expanded(
                  flex: notIn,
                  child: const ColoredBox(color: AppColors.orangeAction),
                ),
              if (onSite + late + notIn == 0) const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeleton({required double width, required double height}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }

  /// Compact scanners list: offline first, at most five rows.
  Widget _buildScannersNow() {
    const shown = 5;
    final list = _byUrgency(devices);
    final children = <Widget>[
      _sectionLabel('Scanners', onAll: devices.isEmpty ? null : () => _goTo(2)),
    ];
    if (devices.isEmpty) {
      children.add(
        ZEmpty(
          icon: Icons.fingerprint,
          title: 'No scanners yet',
          action: OutlinedButton.icon(
            onPressed: () => _showDeviceFormDialog(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add scanner'),
          ),
        ),
      );
    } else {
      children.add(
        ZListCard(
          children: [
            for (final d in list.take(shown))
              KeyedSubtree(
                key: ValueKey('scan-${d.id ?? d.deviceId}'),
                child: _buildScannerNowRow(d),
              ),
            if (list.length > shown)
              InkWell(
                onTap: () => _goTo(2),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Text(
                    '+${list.length - shown} more',
                    style: TextStyle(color: zMeta(context), fontSize: 13),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _buildScannerNowRow(Device device) {
    return ZListRow(
      onTap: () => _goTo(2),
      title: _deviceTitle(device),
      subtitleWidget: _scannerMeta(device),
      trailing: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: _ScannerStatus(
          status: _shownStatus(device),
          seen: _seenOf(device),
        ),
      ),
    );
  }

  /// One meta line: `Organisation · location · No pin · ID(mono)`.
  Widget _scannerMeta(
    Device device, {
    bool withLocation = false,
    bool withPin = false,
  }) {
    final s = Theme.of(context).colorScheme;
    final hasName = (device.deviceName ?? '').trim().isNotEmpty;
    final location = (device.location ?? '').trim();
    final parts = <InlineSpan>[];
    void add(InlineSpan span) {
      if (parts.isNotEmpty) parts.add(const TextSpan(text: ' · '));
      parts.add(span);
    }

    add(TextSpan(text: _schoolNameFor(device.schoolId) ?? 'Unassigned'));
    if (withLocation && location.isNotEmpty) add(TextSpan(text: location));
    // No check-in point yet: attendees get no map / travel time for it.
    if (withPin && !device.hasPin) add(const TextSpan(text: 'No pin'));
    if (hasName) {
      add(
        TextSpan(
          text: device.deviceId,
          style: AppTheme.mono(fontSize: 12, color: s.onSurfaceVariant),
        ),
      );
    }
    return Text.rich(
      TextSpan(children: parts),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12.5, color: s.onSurfaceVariant, height: 1.3),
    );
  }

  Future<void> _runWorkerRolesMigration() async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text('Migrate ${T.v.l(T.v.worker)} roles?'),
            content: const Text('Safe to run again.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Run'),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    messenger.showSnackBar(
      const SnackBar(content: Text('Migrating roles…')),
    );
    try {
      final summary = await FirebaseService.migrateRoleStringsToRoleIds();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${summary['rolesCreated']} roles · '
            '${summary['workersMigrated']} moved · '
            '${summary['workersSkipped']} skipped',
          ),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Role migration failed: $e')),
      );
    }
  }

  Future<void> _runPeriodsMigration() async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Migrate period data?'),
            content: const Text('Safe to run again.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Run'),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    messenger.showSnackBar(
      const SnackBar(content: Text('Migrating…')),
    );
    try {
      final summary = await FirebaseService.migrateSchoolPeriodsToSessions();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${summary['schools']} ${T.v.l(T.v.orgs)} · '
            '${summary['sessions']} ${T.v.l(T.v.shifts)} · '
            '${summary['students']} ${T.v.l(T.v.members)}',
          ),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Migration failed: $e')));
    }
  }

  // Organisations filter: 0 all · 1 with scanners · 2 no scanner · 3 no location.
  int _schoolFilter = 0;

  static bool _schoolHasLocation(School s) =>
      (s.address?.trim().isNotEmpty ?? false) ||
      (s.city?.trim().isNotEmpty ?? false);

  static String _count(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  Widget _buildSchoolsView() {
    // Filter schools based on search query
    final searchedSchools =
        _searchQuery.isEmpty
            ? schools
            : schools.where((school) {
              final query = _searchQuery.toLowerCase();
              return school.name.toLowerCase().contains(query) ||
                  (school.address?.toLowerCase().contains(query) ?? false) ||
                  (school.email?.toLowerCase().contains(query) ?? false) ||
                  (school.phone?.contains(query) ?? false);
            }).toList();

    // Scanners per organisation.
    final Map<String, List<Device>> devicesByOrg = {};
    for (final device in devices) {
      if (device.schoolId != null) {
        devicesByOrg.putIfAbsent(device.schoolId!, () => []).add(device);
      }
    }

    int devicesOf(School s) => devicesByOrg[s.id ?? '']?.length ?? 0;
    final withDevices = schools.where((s) => devicesOf(s) > 0).length;
    final noDevices = schools.length - withDevices;
    final missingLocation = schools.where((s) => !_schoolHasLocation(s)).length;

    final filteredSchools =
        searchedSchools.where((s) {
          switch (_schoolFilter) {
            case 1:
              return devicesOf(s) > 0;
            case 2:
              return devicesOf(s) == 0;
            case 3:
              return !_schoolHasLocation(s);
            default:
              return true;
          }
        }).toList();

    // Responsive padding
    final padding =
        context.isMobile
            ? const EdgeInsets.fromLTRB(16, 14, 16, 16)
            : const EdgeInsets.fromLTRB(22, 18, 22, 20);
    final v = T.v;
    final addOrgLabel = 'Add ${v.l(v.org)}';

    final search = TextField(
      controller: _schoolSearch,
      onChanged: (value) => setState(() => _searchQuery = value),
      decoration: InputDecoration(
        hintText: 'Search name, place or email',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon:
            _searchQuery.isNotEmpty
                ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Clear search',
                  onPressed: () {
                    _schoolSearch.clear();
                    setState(() => _searchQuery = '');
                  },
                )
                : null,
      ),
    );
    final chips = ZFilterChips(
      labels: const ['All', 'With scanners', 'No scanner', 'No location'],
      counts: [schools.length, withDevices, noDevices, missingLocation],
      selected: _schoolFilter,
      onSelected: (i) => setState(() => _schoolFilter = i),
    );

    return SingleChildScrollView(
      padding: padding,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ZPageHeader(
                title: v.orgs,
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => _loadData(),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Refresh'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddSchoolDialog(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(addOrgLabel),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Phones: search gets its own full-width line, chips below.
              // Wide screens: search and chips share one line.
              LayoutBuilder(
                builder: (context, c) {
                  if (c.maxWidth < 900) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [search, const SizedBox(height: 10), chips],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 5, child: search),
                      const SizedBox(width: 12),
                      Flexible(flex: 6, child: chips),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),

              // Organisations list
              if (filteredSchools.isEmpty)
                ZEmpty(
                  icon: Icons.apartment_rounded,
                  title:
                      schools.isEmpty ? 'No ${v.l(v.orgs)} yet' : 'No matches',
                  action:
                      schools.isEmpty
                          ? ElevatedButton.icon(
                            onPressed: () => _showAddSchoolDialog(),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(addOrgLabel),
                          )
                          : OutlinedButton(
                            onPressed: () {
                              _schoolSearch.clear();
                              setState(() {
                                _searchQuery = '';
                                _schoolFilter = 0;
                              });
                            },
                            child: const Text('Show all'),
                          ),
                )
              else
                ZListCard(
                  children: [
                    for (final school in filteredSchools)
                      KeyedSubtree(
                        key: ValueKey(school.id ?? school.name),
                        child: _buildSchoolCard(
                          school,
                          devicesByOrg[school.id ?? ''] ?? const [],
                        ),
                      ),
                  ],
                ),

              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  /// One organisation row: name · `place · N scanners · CODE` · one status
  /// tag · one overflow menu (edit, delete). Row tap opens the details.
  Widget _buildSchoolCard(School school, List<Device> orgDevices) {
    final scheme = Theme.of(context).colorScheme;
    final compact = zIsCompact(context);
    final location = [
      school.address,
      school.city,
    ].where((p) => p != null && p.trim().isNotEmpty).join(', ');

    final parts = <InlineSpan>[];
    void add(InlineSpan span) {
      if (parts.isNotEmpty) parts.add(const TextSpan(text: ' · '));
      parts.add(span);
    }

    add(
      location.isNotEmpty
          ? TextSpan(text: location)
          : TextSpan(
            text: 'No location',
            style: TextStyle(
              color: ZToneColors.of(context, ZTone.warn).fg,
              fontWeight: FontWeight.w600,
            ),
          ),
    );
    add(TextSpan(text: _count(orgDevices.length, 'scanner', 'scanners')));
    if (school.code?.trim().isNotEmpty ?? false) {
      add(
        TextSpan(
          text: school.code!.trim(),
          style: AppTheme.mono(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      );
    }

    // One single-hue status tag (scanner status from the heartbeat).
    final offline =
        orgDevices.where((d) => _shownStatus(d) == 'offline').length;
    final Widget tag;
    if (!school.isActive) {
      tag = const ZTag('Inactive');
    } else if (orgDevices.isEmpty) {
      tag = const ZTag('No scanner', tone: ZTone.warn);
    } else if (!_statusReady) {
      tag = const ZTag('Checking');
    } else if (offline > 0) {
      tag = ZTag('$offline offline', tone: ZTone.bad);
    } else {
      tag = const ZTag('Online', tone: ZTone.good);
    }

    void open() => _showSchoolDetails(school);

    final menu = PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
      style: IconButton.styleFrom(
        fixedSize: const Size(36, 36),
        minimumSize: const Size(36, 36),
      ),
      onSelected: (value) {
        if (value == 'edit') _showEditSchoolDialog(school);
        if (value == 'delete') _showDeleteSchoolDialog(school);
      },
      itemBuilder:
          (context) => [
            const PopupMenuItem(
              value: 'edit',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(Icons.edit_outlined),
                title: Text('Edit'),
              ),
            ),
            PopupMenuItem(
              value: 'delete',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Delete',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          ],
    );

    return ZListRow(
      onTap: open,
      leading: ZAvatar(school.name, size: compact ? 34 : 36),
      title: school.name,
      subtitleWidget: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          children: parts,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [tag, const SizedBox(width: 2), menu],
      ),
    );
  }

  void _showAddSchoolDialog() {
    _showSchoolDialog();
  }

  void _showEditSchoolDialog(School school) {
    _showSchoolDialog(school: school);
  }

  void _showSchoolDialog({School? school}) {
    final nameController = TextEditingController(text: school?.name ?? '');
    final codeController = TextEditingController(text: school?.code ?? '');
    final addressController = TextEditingController(
      text: school?.address ?? '',
    );
    final phoneController = TextEditingController(text: school?.phone ?? '');
    final emailController = TextEditingController(text: school?.email ?? '');
    final v = T.v;

    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(
              school == null ? 'Add ${v.l(v.org)}' : 'Edit ${v.l(v.org)}',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      autofocus: school == null,
                      decoration: const InputDecoration(
                        labelText: 'Name *',
                        prefixIcon: Icon(Icons.apartment_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: codeController,
                      decoration: const InputDecoration(
                        labelText: 'Code',
                        prefixIcon: Icon(Icons.tag_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: addressController,
                      decoration: const InputDecoration(
                        labelText: 'Address',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.mail_outline_rounded),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (nameController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Name required')),
                    );
                    return;
                  }

                  try {
                    final newSchool = School(
                      id: school?.id,
                      name: nameController.text.trim(),
                      code:
                          codeController.text.trim().isEmpty
                              ? null
                              : codeController.text.trim(),
                      address:
                          addressController.text.trim().isEmpty
                              ? null
                              : addressController.text.trim(),
                      phone:
                          phoneController.text.trim().isEmpty
                              ? null
                              : phoneController.text.trim(),
                      email:
                          emailController.text.trim().isEmpty
                              ? null
                              : emailController.text.trim(),
                      isActive: school?.isActive ?? true,
                      createdAt: school?.createdAt ?? DateTime.now(),
                    );

                    if (school == null) {
                      // Add new school
                      await FirebaseService.addSchool(newSchool);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${v.org} added')),
                      );
                    } else {
                      // Update existing school
                      await FirebaseService.updateSchool(newSchool);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${v.org} updated')),
                      );
                    }

                    Navigator.pop(context);
                    _loadData();
                  } catch (e) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('Error: $e')));
                  }
                },
                child: Text(school == null ? 'Add' : 'Save'),
              ),
            ],
          ),
    );
  }

  void _showDeleteSchoolDialog(School school) {
    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            title: Text(
              'Delete ${school.name}?',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            content: Text(
              "This can't be undone.",
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Cancel',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  try {
                    await FirebaseService.deleteSchool(school.id!);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${T.v.org} deleted')),
                    );
                    Navigator.pop(context);
                    _loadData();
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

  void _showSchoolDetails(School school) async {
    final schoolDevices = _byUrgency(
      devices.where((d) => d.schoolId == school.id),
    );
    final schoolAdmins =
        users
            .where(
              (u) => u.schoolId == school.id && AuthRoles.isSchoolAdmin(u.role),
            )
            .toList();

    // Shifts are already loaded (newest first); read them only if missing.
    var schoolSessions =
        sessions.where((s) => s.schoolId == school.id).toList();
    if (schoolSessions.isEmpty && school.id != null) {
      try {
        schoolSessions = await FirebaseService.getSchoolSessions(school.id!);
      } catch (_) {
        // Continue without shifts if the read fails.
      }
    }

    if (!mounted) return;
    if (context.isMobile) {
      setState(() {
        _mobileSchoolDetail = _MobileSchoolDetail(
          school: school,
          schoolDevices: schoolDevices,
          schoolAdmins: schoolAdmins,
          schoolSessions: schoolSessions,
        );
      });
      return;
    }

    final heartbeats = _heartbeats;
    final statusReady = _statusReady;
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder:
            (context, animation, secondaryAnimation) => _SchoolDetailsPanel(
              school: school,
              schoolDevices: schoolDevices,
              schoolAdmins: schoolAdmins,
              schoolSessions: schoolSessions,
              heartbeats: heartbeats,
              statusReady: statusReady,
              onAddAdmin: () => _showAddAdminDialog(school.id!),
              onEditAdmin: (admin) => _showEditAdminDialog(admin),
              onResetPassword: (admin) => _showResetPasswordDialog(admin),
              onDeactivateAdmin: (admin) => _showDeactivateAdminDialog(admin),
              // Close the (snapshot) panel first so the list refreshes
              // with the saved values.
              onEdit: () {
                Navigator.pop(context);
                _showEditSchoolDialog(school);
              },
            ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(1.0, 0.0);
          const end = Offset.zero;
          const curve = Curves.ease;

          var tween = Tween(
            begin: begin,
            end: end,
          ).chain(CurveTween(curve: curve));

          return SlideTransition(
            position: animation.drive(tween),
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 300),
        opaque: false,
        barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.4),
      ),
    );
  }

  void _showAddAdminDialog(String schoolId) {
    _showAdminFormDialog(schoolId: schoolId);
  }

  void _showEditAdminDialog(app_user.AppUser admin) {
    _showAdminFormDialog(admin: admin, schoolId: admin.schoolId);
  }

  void _showAdminFormDialog({app_user.AppUser? admin, String? schoolId}) {
    final nameController = TextEditingController(text: admin?.name ?? '');
    final emailController = TextEditingController(text: admin?.email ?? '');
    final phoneController = TextEditingController(text: admin?.phone ?? '');
    final passwordController = TextEditingController();
    String role = admin?.role ?? AuthRoles.admin;
    bool isActive = admin?.isActive ?? true;
    bool isSaving = false;
    final isEdit = admin != null;
    final v = T.v;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogCtx) => StatefulBuilder(
            builder: (dialogCtx, setStateDialog) {
              InputDecoration field(String label, {bool required = false}) =>
                  InputDecoration(
                    labelText: required ? '$label *' : label,
                    labelStyle: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  );

              return AlertDialog(
                backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
                title: Text(
                  isEdit ? 'Edit ${v.l(v.admin)}' : 'Add ${v.l(v.admin)}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: nameController,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          decoration: field('Name', required: true),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: emailController,
                          enabled: !isEdit,
                          keyboardType: TextInputType.emailAddress,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          decoration: field('Email', required: true),
                        ),
                        if (!isEdit) ...[
                          const SizedBox(height: 16),
                          TextField(
                            controller: passwordController,
                            obscureText: true,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: field('Password', required: true),
                          ),
                        ],
                        const SizedBox(height: 16),
                        TextField(
                          controller: phoneController,
                          keyboardType: TextInputType.phone,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          decoration: field('Phone'),
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          value: role,
                          decoration: field('Role', required: true),
                          dropdownColor:
                              Theme.of(dialogCtx).colorScheme.surface,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          items: [
                            DropdownMenuItem(
                              value: AuthRoles.admin,
                              child: Text(v.admin),
                            ),
                            DropdownMenuItem(
                              value: AuthRoles.teacher,
                              child: Text(v.lead),
                            ),
                            const DropdownMenuItem(
                              value: AuthRoles.staff,
                              child: Text('Staff'),
                            ),
                          ],
                          onChanged:
                              (v) => setStateDialog(
                                () => role = v ?? AuthRoles.admin,
                              ),
                        ),
                        if (isEdit) ...[
                          const SizedBox(height: 12),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: isActive,
                            activeColor: Theme.of(context).colorScheme.primary,
                            title: Text(
                              'Active',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            onChanged:
                                (v) => setStateDialog(() => isActive = v),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  ElevatedButton(
                    onPressed:
                        isSaving
                            ? null
                            : () async {
                              final name = nameController.text.trim();
                              final email = emailController.text.trim();
                              final phone = phoneController.text.trim();
                              final password = passwordController.text;

                              if (name.isEmpty || email.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Name and email required'),
                                  ),
                                );
                                return;
                              }
                              if (!isEdit && password.length < 6) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Password: min. 6 characters'),
                                  ),
                                );
                                return;
                              }

                              setStateDialog(() => isSaving = true);
                              try {
                                if (isEdit) {
                                  final updated = app_user.AppUser(
                                    id: admin.id,
                                    email: admin.email,
                                    name: name,
                                    role: role,
                                    schoolId: schoolId ?? admin.schoolId,
                                    phone: phone.isEmpty ? null : phone,
                                    isActive: isActive,
                                    createdAt: admin.createdAt,
                                    lastLogin: admin.lastLogin,
                                  );
                                  await FirebaseService.updateAdmin(updated);
                                } else {
                                  await FirebaseService.addAdmin(
                                    email: email,
                                    password: password,
                                    role: role,
                                    name: name,
                                    schoolId: schoolId,
                                    phone: phone.isEmpty ? null : phone,
                                  );
                                }
                                if (!mounted) return;
                                Navigator.pop(dialogCtx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isEdit
                                          ? '${v.admin} updated'
                                          : '${v.admin} added',
                                    ),
                                  ),
                                );
                                _loadData();
                              } catch (e) {
                                setStateDialog(() => isSaving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Error: $e')),
                                );
                              }
                            },
                    child: Text(
                      isSaving ? 'Saving...' : (isEdit ? 'Update' : 'Create'),
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }

  void _showResetPasswordDialog(app_user.AppUser admin) {
    final passwordController = TextEditingController();
    showDialog(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
            title: Text(
              'Reset password',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            content: SizedBox(
              width: 360,
              child: TextField(
                controller: passwordController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'New password *',
                  labelStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(
                  'Cancel',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  final password = passwordController.text;
                  if (password.length < 6) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Password: min. 6 characters'),
                      ),
                    );
                    return;
                  }
                  try {
                    await FirebaseService.resetAdminPassword(
                      admin.id!,
                      password,
                    );
                    if (!mounted) return;
                    Navigator.pop(dialogCtx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Password reset for ${admin.email}'),
                      ),
                    );
                  } catch (e) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('Error: $e')));
                  }
                },
                child: const Text('Reset'),
              ),
            ],
          ),
    );
  }

  void _showDeactivateAdminDialog(app_user.AppUser admin) {
    final willDeactivate = admin.isActive;
    showDialog(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
            title: Text(
              willDeactivate
                  ? 'Deactivate ${admin.name ?? admin.email}?'
                  : 'Reactivate ${admin.name ?? admin.email}?',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(
                  'Cancel',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  try {
                    await FirebaseService.setAdminActive(
                      admin.id!,
                      !willDeactivate,
                    );
                    if (!mounted) return;
                    Navigator.pop(dialogCtx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          willDeactivate
                              ? '${T.v.admin} deactivated'
                              : '${T.v.admin} reactivated',
                        ),
                      ),
                    );
                    _loadData();
                  } catch (e) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('Error: $e')));
                  }
                },
                style:
                    willDeactivate
                        ? ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor:
                              Theme.of(context).colorScheme.onError,
                        )
                        : null,
                child: Text(willDeactivate ? 'Deactivate' : 'Reactivate'),
              ),
            ],
          ),
    );
  }

  // --- Devices view ---

  String _deviceSearchQuery = '';
  final _deviceSearch = TextEditingController();
  String _deviceStatusFilter = 'all';
  String _deviceSchoolFilter = 'all';

  /// Device whose people are being loaded for the Enroll dialog (spinner).
  String? _enrollLoadingKey;

  /// True from the Enroll tap until the dialog closes (blocks double taps).
  bool _enrollBusy = false;

  /// Devices → Enroll → tap a person = 2 clicks. The owner dashboard only
  /// keeps users in memory, so the device organisation's supervisors and
  /// workers are loaded on tap, then the shared enroll dialog opens.
  Future<void> _enrollOnDevice(Device device) async {
    if (_enrollBusy) return;
    final v = T.v;
    final schoolId = device.schoolId ?? '';
    if (schoolId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No ${v.l(v.org)} assigned'),
          action: SnackBarAction(
            label: 'Edit device',
            onPressed: () => _showDeviceFormDialog(device: device),
          ),
        ),
      );
      return;
    }
    School? school;
    for (final s in schools) {
      if (s.id == schoolId) {
        school = s;
        break;
      }
    }

    _enrollBusy = true;
    setState(() => _enrollLoadingKey = device.id ?? device.deviceId);
    try {
      final (teachers, workers) =
          await (
            FirebaseService.getTeachers(schoolId: schoolId),
            FirebaseService.getWorkers(schoolId: schoolId),
          ).wait;
      final orgUsers = users.where((u) => u.schoolId == schoolId).toList();
      if (!mounted) return;
      setState(() => _enrollLoadingKey = null);
      final result = await DeviceEnrollmentsScreen.showEnrollDialog(
        context,
        device: device,
        school: school,
        teachers: teachers,
        workers: workers,
        users: orgUsers,
      );
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${result.name} enrolled · slot ${result.slotId}'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load ${v.l(v.people)}: $e')),
      );
    } finally {
      _enrollBusy = false;
      if (mounted && _enrollLoadingKey != null) {
        setState(() => _enrollLoadingKey = null);
      }
    }
  }

  Widget _buildDevicesView() {
    final padding =
        context.isMobile
            ? const EdgeInsets.fromLTRB(16, 14, 16, 16)
            : const EdgeInsets.fromLTRB(22, 18, 22, 20);
    final compact = zIsCompact(context);
    final v = T.v;

    final filtered = _byUrgency(
      devices.where((d) {
        if (_deviceStatusFilter != 'all' &&
            _shownStatus(d) != _deviceStatusFilter) {
          return false;
        }
        if (_deviceSchoolFilter != 'all' && d.schoolId != _deviceSchoolFilter) {
          return false;
        }
        if (_deviceSearchQuery.isNotEmpty) {
          final q = _deviceSearchQuery.toLowerCase();
          final name = (d.deviceName ?? '').toLowerCase();
          final id = d.deviceId.toLowerCase();
          final loc = (d.location ?? '').toLowerCase();
          if (!name.contains(q) && !id.contains(q) && !loc.contains(q)) {
            return false;
          }
        }
        return true;
      }),
    );

    // Counts from the heartbeat only (none until the first read is done).
    int? countStatus(String status) =>
        _statusReady
            ? devices.where((d) => _statusOf(d) == status).length
            : null;

    const statusKeys = ['all', 'active', 'offline', 'maintenance'];
    final statusIndex = statusKeys.indexOf(_deviceStatusFilter);

    final statusChips = ZFilterChips(
      labels: const ['All', 'Online', 'Offline', 'Maintenance'],
      counts: [
        devices.length,
        countStatus('active'),
        countStatus('offline'),
        countStatus('maintenance'),
      ],
      selected: statusIndex < 0 ? 0 : statusIndex,
      onSelected: (i) => setState(() => _deviceStatusFilter = statusKeys[i]),
    );
    final schoolDropdown = _buildDeviceDropdown(
      value: _deviceSchoolFilter,
      expand: compact,
      items: [
        DropdownMenuItem(value: 'all', child: Text('All ${v.l(v.orgs)}')),
        ...schools.map(
          (s) => DropdownMenuItem(
            value: s.id,
            child: Text(s.name, overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
      onChanged:
          (value) => setState(() => _deviceSchoolFilter = value ?? 'all'),
    );
    final search = TextField(
      controller: _deviceSearch,
      decoration: InputDecoration(
        hintText: 'Search name, ID or place',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon:
            _deviceSearchQuery.isNotEmpty
                ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Clear search',
                  onPressed: () {
                    _deviceSearch.clear();
                    setState(() => _deviceSearchQuery = '');
                  },
                )
                : null,
      ),
      onChanged: (value) => setState(() => _deviceSearchQuery = value),
    );

    return SingleChildScrollView(
      padding: padding,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ZPageHeader(
                title: 'Scanners',
                actions: [
                  ElevatedButton.icon(
                    onPressed: () => _showDeviceFormDialog(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add scanner'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Phones: search on its own full-width line, then chips, then
              // the organisation filter. Wide screens: all three on one line.
              LayoutBuilder(
                builder: (context, c) {
                  final w = c.maxWidth;
                  if (compact || w < 600) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        search,
                        const SizedBox(height: 10),
                        statusChips,
                        const SizedBox(height: 10),
                        schoolDropdown,
                      ],
                    );
                  }
                  if (w >= 1000) {
                    return Row(
                      children: [
                        Flexible(child: statusChips),
                        const SizedBox(width: 12),
                        SizedBox(width: 300, child: search),
                        const SizedBox(width: 12),
                        SizedBox(width: 220, child: schoolDropdown),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: search),
                          const SizedBox(width: 12),
                          SizedBox(width: 240, child: schoolDropdown),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Align(alignment: Alignment.centerLeft, child: statusChips),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                ZEmpty(
                  icon: Icons.fingerprint,
                  title: devices.isEmpty ? 'No scanners yet' : 'No matches',
                  action:
                      devices.isEmpty
                          ? ElevatedButton.icon(
                            onPressed: () => _showDeviceFormDialog(),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add scanner'),
                          )
                          : OutlinedButton(
                            onPressed: () {
                              _deviceSearch.clear();
                              setState(() {
                                _deviceSearchQuery = '';
                                _deviceStatusFilter = 'all';
                                _deviceSchoolFilter = 'all';
                              });
                            },
                            child: const Text('Show all'),
                          ),
                )
              else
                ZListCard(
                  children: [
                    for (final d in filtered)
                      KeyedSubtree(
                        key: ValueKey(d.id ?? d.deviceId),
                        child: _buildDeviceListRow(d),
                      ),
                  ],
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceDropdown({
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
    bool expand = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.only(left: 16, right: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: scheme.onSurfaceVariant,
          ),
          borderRadius: BorderRadius.circular(14),
          dropdownColor: scheme.surface,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  /// One scanner row: name · `organisation · place · ID` · seen + status
  /// tag · Enroll (2 clicks to enroll a person) · one overflow menu.
  Widget _buildDeviceListRow(Device device) {
    final scheme = Theme.of(context).colorScheme;
    final compact = zIsCompact(context);
    final enrollLoading = _enrollLoadingKey == (device.id ?? device.deviceId);

    // IP / signal stay one hover away (troubleshooting an offline scanner).
    final hb = _heartbeats[device.deviceId];
    final ip = hb?.ip ?? device.ip;
    final rssi = hb?.rssi ?? device.rssi;
    final detail = [
      if (ip != null && ip.isNotEmpty) 'IP $ip',
      if (rssi != null) '$rssi dBm',
    ].join(' · ');

    final enroll = OutlinedButton.icon(
      // Double taps are ignored by the _enrollBusy guard.
      onPressed: enrollLoading ? () {} : () => _enrollOnDevice(device),
      icon:
          enrollLoading
              ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: scheme.onSurface,
                ),
              )
              : const Icon(Icons.person_add_alt_1, size: 16),
      label: Text(enrollLoading ? 'Loading…' : 'Enroll'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );

    final menu = PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
      style: IconButton.styleFrom(
        fixedSize: const Size(36, 36),
        minimumSize: const Size(36, 36),
      ),
      onSelected: (value) {
        if (value == 'edit') _showDeviceFormDialog(device: device);
        if (value == 'delete') _showDeleteDeviceDialog(device);
      },
      itemBuilder:
          (context) => [
            const PopupMenuItem(
              value: 'edit',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(Icons.edit_outlined),
                title: Text('Edit'),
              ),
            ),
            PopupMenuItem(
              value: 'delete',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Delete',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          ],
    );

    return ZListRow(
      title: _deviceTitle(device),
      subtitleWidget: _scannerMeta(device, withLocation: true, withPin: true),
      // Phones: Enroll goes under the meta line so the name keeps its room.
      below: compact ? [enroll] : const [],
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ScannerStatus(
            status: _shownStatus(device),
            seen: _seenOf(device),
            detail: detail.isEmpty ? null : detail,
          ),
          if (!compact) ...[const SizedBox(width: 12), enroll],
          const SizedBox(width: 2),
          menu,
        ],
      ),
    );
  }

  void _showDeviceFormDialog({Device? device}) {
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
    String? schoolId = device?.schoolId;
    // Check-in point on the map (attendees' travel time is measured to it).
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
                  InputDecoration(
                    labelText: required ? '$label *' : label,
                    labelStyle: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  );

              return AlertDialog(
                backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
                title: Text(
                  isEdit ? 'Edit device' : 'Add device',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: deviceIdController,
                          enabled: !isEdit,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          decoration: field('Device ID', required: true),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: nameController,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          decoration: field('Name'),
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          value: deviceType,
                          decoration: field('Type'),
                          dropdownColor:
                              Theme.of(dialogCtx).colorScheme.surface,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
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
                        DropdownButtonFormField<String?>(
                          value: schoolId,
                          decoration: field(T.v.org),
                          dropdownColor:
                              Theme.of(dialogCtx).colorScheme.surface,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Unassigned'),
                            ),
                            ...schools.map(
                              (s) => DropdownMenuItem<String?>(
                                value: s.id,
                                child: Text(s.name),
                              ),
                            ),
                          ],
                          onChanged: (v) => setStateDialog(() => schoolId = v),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: locationController,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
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
                          value: status,
                          decoration: field('Status'),
                          dropdownColor:
                              Theme.of(dialogCtx).colorScheme.surface,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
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
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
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
                                  schoolId: schoolId,
                                  isActive: status == 'active',
                                  lastSeen: device?.lastSeen,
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
                                if (!mounted) return;
                                Navigator.pop(dialogCtx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isEdit
                                          ? 'Device updated'
                                          : 'Device added',
                                    ),
                                  ),
                                );
                                _loadData();
                              } catch (e) {
                                setStateDialog(() => isSaving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Error: $e')),
                                );
                              }
                            },
                    child: Text(
                      isSaving ? 'Saving...' : (isEdit ? 'Update' : 'Add'),
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }

  void _showDeleteDeviceDialog(Device device) {
    showDialog(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
            title: Text(
              'Delete ${device.deviceName ?? device.deviceId}?',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            content: Text(
              "This can't be undone.",
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(
                  'Cancel',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  try {
                    await FirebaseService.deleteDevice(device.id!);
                    if (!mounted) return;
                    Navigator.pop(dialogCtx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Device deleted')),
                    );
                    _loadData();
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

class _MobileSchoolDetail {
  final School school;
  final List<Device> schoolDevices;
  final List<app_user.AppUser> schoolAdmins;
  final List<Session> schoolSessions;

  const _MobileSchoolDetail({
    required this.school,
    required this.schoolDevices,
    required this.schoolAdmins,
    required this.schoolSessions,
  });
}

class _SchoolDetailsPanel extends StatelessWidget {
  final School school;
  final List<Device> schoolDevices;
  final List<app_user.AppUser> schoolAdmins;
  final List<Session> schoolSessions;

  /// Scanner heartbeats: status comes from these, never `device.status`.
  final Map<String, DeviceHeartbeat> heartbeats;

  /// False until the first heartbeat read finished ("Checking").
  final bool statusReady;
  final VoidCallback onAddAdmin;
  final Function(app_user.AppUser) onEditAdmin;
  final Function(app_user.AppUser) onResetPassword;
  final Function(app_user.AppUser) onDeactivateAdmin;
  final bool embedded;
  final VoidCallback? onClose;

  /// Optional "Edit" in the header (row tap → Edit = 2 clicks).
  final VoidCallback? onEdit;

  const _SchoolDetailsPanel({
    required this.school,
    required this.schoolDevices,
    required this.schoolAdmins,
    required this.schoolSessions,
    required this.heartbeats,
    required this.statusReady,
    required this.onAddAdmin,
    required this.onEditAdmin,
    required this.onResetPassword,
    required this.onDeactivateAdmin,
    this.embedded = false,
    this.onClose,
    this.onEdit,
  });

  void _close(BuildContext context) {
    if (embedded) {
      onClose?.call();
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final panelWidth =
        embedded
            ? null
            : (context.isMobile
                ? MediaQuery.of(context).size.width
                : (context.isTablet
                    ? MediaQuery.of(context).size.width * 0.6
                    : MediaQuery.of(context).size.width * 0.5));

    final panel = Container(
      width: panelWidth,
      height: embedded ? null : MediaQuery.of(context).size.height,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShadow:
            embedded
                ? null
                : [
                  BoxShadow(
                    color: Theme.of(
                      context,
                    ).colorScheme.shadow.withValues(alpha: 0.2),
                    blurRadius: 20,
                    offset: const Offset(-5, 0),
                  ),
                ],
      ),
      child: _buildPanelBody(context),
    );

    if (embedded) {
      return SizedBox.expand(child: panel);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Row(
        children: [
          // Backdrop - tap to close
          Expanded(
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(color: Colors.transparent),
            ),
          ),
          panel,
        ],
      ),
    );
  }

  Widget _buildPanelBody(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final hasTagline = school.tagline?.trim().isNotEmpty ?? false;
    final hasDescription = school.description?.trim().isNotEmpty ?? false;
    final hasCode = school.code?.trim().isNotEmpty ?? false;
    final v = T.v;
    final compact = zIsCompact(context);
    final gap = compact ? 10.0 : 12.0;

    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
          decoration: BoxDecoration(
            color: s.surface,
            border: Border(bottom: BorderSide(color: s.outlineVariant)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ZAvatar(school.name, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      school.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: s.onSurface,
                        fontSize: 20,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (hasTagline) ...[
                      const SizedBox(height: 2),
                      Text(
                        school.tagline!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: s.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (!school.isActive || hasCode) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!school.isActive) const ZTag('Inactive'),
                          if (hasCode)
                            Text(
                              school.code!.trim(),
                              style: AppTheme.mono(
                                fontSize: 12.5,
                                color: s.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (onEdit != null) ...[
                const SizedBox(width: 8),
                compact
                    ? ZRowAction(
                      icon: Icons.edit_outlined,
                      tooltip: 'Edit ${v.l(v.org)}',
                      onPressed: onEdit,
                    )
                    : OutlinedButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ),
              ],
              if (!embedded)
                ZRowAction(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  onPressed: () => _close(context),
                ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 14 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Admins first, with "Add" in the section title: row tap →
                // Add = 2 clicks, no scrolling.
                _buildSection(
                  context,
                  v.admins,
                  count: schoolAdmins.length,
                  trailing: ElevatedButton.icon(
                    onPressed: onAddAdmin,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (schoolAdmins.isEmpty)
                        _buildEmptyLine(context, 'No ${v.l(v.admins)} yet')
                      else
                        for (final admin in schoolAdmins)
                          _buildAdminCard(context, admin),
                    ],
                  ),
                ),
                SizedBox(height: gap),

                // Assigned scanners (status from the heartbeat)
                _buildSection(
                  context,
                  'Scanners',
                  count: schoolDevices.length,
                  child:
                      schoolDevices.isEmpty
                          ? _buildEmptyLine(context, 'No scanners')
                          : Column(
                            children: [
                              for (final device in schoolDevices)
                                _buildDeviceRow(context, device),
                            ],
                          ),
                ),
                SizedBox(height: gap),

                // Shifts (sessions)
                _buildSection(
                  context,
                  v.shifts,
                  count: schoolSessions.length,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (schoolSessions.isEmpty)
                        _buildEmptyLine(context, 'No ${v.l(v.shifts)} yet')
                      else
                        for (final session in schoolSessions.take(10))
                          _buildSessionRow(context, session),
                      if (schoolSessions.length > 10)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '+${schoolSessions.length - 10} more',
                            style: TextStyle(
                              color: zMeta(context),
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: gap),

                // Contact information
                _buildSection(
                  context,
                  'Contact',
                  child: Column(
                    children: [
                      _buildInfoRow(
                        context,
                        Icons.location_on_outlined,
                        'Address',
                        school.address,
                      ),
                      _buildInfoRow(
                        context,
                        Icons.location_city_outlined,
                        'City',
                        school.city,
                      ),
                      _buildInfoRow(
                        context,
                        Icons.flag_outlined,
                        'Country',
                        school.country,
                      ),
                      _buildInfoRow(
                        context,
                        Icons.phone_outlined,
                        'Phone',
                        school.phone,
                        mono: true,
                      ),
                      _buildInfoRow(
                        context,
                        Icons.mail_outline_rounded,
                        'Email',
                        school.email,
                      ),
                      _buildInfoRow(
                        context,
                        Icons.language_rounded,
                        'Website',
                        school.website,
                        last: true,
                      ),
                    ],
                  ),
                ),
                // Description (only when there is one).
                if (hasDescription) ...[
                  SizedBox(height: gap),
                  _buildSection(
                    context,
                    'About',
                    child: Text(
                      school.description!,
                      style: TextStyle(
                        color: s.onSurfaceVariant,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sessionDate = DateTime(date.year, date.month, date.day);

    if (sessionDate == today) {
      return 'Today';
    } else if (sessionDate == today.add(const Duration(days: 1))) {
      return 'Tomorrow';
    } else if (sessionDate == today.subtract(const Duration(days: 1))) {
      return 'Yesterday';
    } else {
      // Format as "Mon, Jan 15, 2024"
      final months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}, ${date.year}';
    }
  }

  /// A titled [ZCard] section of the details panel.
  Widget _buildSection(
    BuildContext context,
    String title, {
    int? count,
    Widget? trailing,
    required Widget child,
  }) {
    return ZCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSectionTitle(context, title, count: count, trailing: trailing),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildSectionTitle(
    BuildContext context,
    String title, {
    int? count,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (count != null) ...[const SizedBox(width: 8), ZCount(count)],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing],
      ],
    );
  }

  Widget _buildEmptyLine(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(text, style: TextStyle(color: zMeta(context), fontSize: 14)),
    );
  }

  Widget _buildInfoRow(
    BuildContext context,
    IconData icon,
    String label,
    String? value, {
    bool mono = false,
    bool last = false,
  }) {
    final s = Theme.of(context).colorScheme;
    final has = value != null && value.trim().isNotEmpty;
    final text = has ? value : '—';
    final color = has ? s.onSurface : zMeta(context);
    // The icon names the field (label in its tooltip), so no label text.
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 9),
      child: Row(
        children: [
          Tooltip(message: label, child: ZIconBox(icon, size: 30)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  mono && has
                      ? AppTheme.mono(fontSize: 13.5, color: color)
                      : TextStyle(
                        color: color,
                        fontSize: 13.5,
                        fontWeight: has ? FontWeight.w600 : FontWeight.w400,
                      ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceRow(BuildContext context, Device device) {
    final s = Theme.of(context).colorScheme;
    // The one status rule: heartbeat freshness (never device.status alone).
    final status =
        statusReady
            ? DeviceHeartbeatService.effectiveStatus(device, heartbeats)
            : null;
    final hasName = (device.deviceName ?? '').trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hasName ? device.deviceName! : device.deviceId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: s.onSurface,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (hasName)
                  Text(
                    device.deviceId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _ScannerStatus(
            status: status,
            seen: DeviceHeartbeatService.lastSeen(device, heartbeats),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionRow(BuildContext context, Session session) {
    final s = Theme.of(context).colorScheme;
    final details = <String>[
      if ((session.name ?? '').trim().isNotEmpty) session.name!.trim(),
      if (session.className != null) session.className!,
      if (session.startTime != null && session.endTime != null)
        '${session.startTime}–${session.endTime}',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          ZDateBox(session.date),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _formatDate(session.date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: s.onSurface,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    details.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: s.onSurfaceVariant, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
          if (!session.isActive) ...[
            const SizedBox(width: 8),
            const ZTag('Inactive'),
          ],
        ],
      ),
    );
  }

  Widget _buildAdminCard(BuildContext context, app_user.AppUser admin) {
    final s = Theme.of(context).colorScheme;
    final name = admin.name ?? 'Unknown';
    final hasPhone = admin.phone?.trim().isNotEmpty ?? false;

    // One compact row: tap it to edit (1 click from the panel); reset
    // password and (de)activate sit in one overflow menu (2 clicks).
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: s.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onEditAdmin(admin),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            child: Row(
              children: [
                ZAvatar(name, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: s.onSurface,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (!admin.isActive) ...[
                            const SizedBox(width: 6),
                            const ZTag('Inactive'),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        hasPhone ? '${admin.email} · ${admin.phone}' : admin.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: s.onSurfaceVariant,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: s.onSurfaceVariant,
                  ),
                  onSelected: (value) {
                    if (value == 'reset') onResetPassword(admin);
                    if (value == 'active') onDeactivateAdmin(admin);
                  },
                  itemBuilder:
                      (context) => [
                        const PopupMenuItem(
                          value: 'reset',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            leading: Icon(Icons.lock_reset_rounded),
                            title: Text('Reset password'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'active',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            leading: Icon(
                              admin.isActive
                                  ? Icons.block_rounded
                                  : Icons.restart_alt_rounded,
                              color:
                                  admin.isActive
                                      ? Theme.of(context).colorScheme.error
                                      : null,
                            ),
                            title: Text(
                              admin.isActive ? 'Deactivate' : 'Reactivate',
                              style:
                                  admin.isActive
                                      ? TextStyle(
                                        color:
                                            Theme.of(
                                              context,
                                            ).colorScheme.error,
                                      )
                                      : null,
                            ),
                          ),
                        ),
                      ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Device form: the scanner's check-in point ("Pinned · lat, lng" or
/// "Not pinned") with one button that opens the map picker.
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
    final p = pin;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        border: Border.all(color: s.outlineVariant),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Icon(
            p == null ? Icons.location_off_outlined : Icons.place_outlined,
            size: 20,
            color: s.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Check-in point',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: s.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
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
                          style: AppTheme.mono(
                            fontSize: 12,
                            color: s.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: s.onSurfaceVariant, fontSize: 12.5),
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
              padding: const EdgeInsets.symmetric(horizontal: 12),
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

/// One "Organisations now" row: the organisation and today's best shift.
class _OrgNow {
  final School school;
  final Session? shift;

  /// 0 running now · 1 later today · 2 ended · 3 no shift today.
  final int phase;
  const _OrgNow(this.school, this.shift, this.phase);
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "just now" · "9 min ago" · "9 h ago" · "3 d ago" · "21 Apr".
String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.isNegative || d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 30) return '${d.inDays} d ago';
  return '${t.day} ${_months[t.month - 1]}';
}

/// "Seen 9 h ago" / "Never seen" (from [DeviceHeartbeatService.lastSeen]).
String _seenLabel(DateTime? t) => t == null ? 'Never seen' : 'Seen ${_ago(t)}';

/// Single-hue scanner tag; `null` status = first heartbeat read running.
(String, ZTone) _scannerTag(String? status) => switch (status) {
  'active' => ('Online', ZTone.good),
  'maintenance' => ('Maintenance', ZTone.warn),
  'offline' => ('Offline', ZTone.bad),
  _ => ('Checking', ZTone.neutral),
};

/// Trailing status of a scanner row: "Seen 9 h ago" over the status tag
/// (online scanners show the tag only).
class _ScannerStatus extends StatelessWidget {
  final String? status;
  final DateTime? seen;

  /// Optional hover text (IP, signal).
  final String? detail;

  const _ScannerStatus({required this.status, this.seen, this.detail});

  @override
  Widget build(BuildContext context) {
    final meta = zMeta(context);
    final (label, tone) = _scannerTag(status);
    final showSeen = status != null && status != 'active';
    final block = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSeen) ...[
          Text.rich(
            seen == null
                ? const TextSpan(text: 'Never seen')
                : TextSpan(
                  children: [
                    const TextSpan(text: 'Seen '),
                    TextSpan(
                      text: _ago(seen!),
                      style: AppTheme.mono(fontSize: 12, color: meta),
                    ),
                  ],
                ),
            maxLines: 1,
            style: TextStyle(color: meta, fontSize: 12),
          ),
          const SizedBox(height: 3),
        ],
        ZTag(label, tone: tone),
      ],
    );
    return detail == null ? block : Tooltip(message: detail!, child: block);
  }
}
