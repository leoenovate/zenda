import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/device.dart';
import '../../models/device_enrollment.dart';
import '../../models/parent.dart' as app_parent;
import '../../models/role.dart';
import '../../models/school.dart';
import '../../models/student.dart';
import '../../models/teacher.dart';
import '../../models/user.dart' as app_user;
import '../../models/worker.dart';
import '../../services/device_enrollment_lookup_service.dart';
import '../../services/firebase_service.dart';
import '../../services/role_constants.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';
import '../../widgets/admin/enrolled_badge.dart';
import '../../widgets/admin/enrollment_participant.dart';
import '../../widgets/admin/person_device_enroll_dialog.dart';
import '../../widgets/admin/pin_dialog.dart';
import '../../widgets/admin/student_attendance_dialog.dart';
import '../../widgets/admin/student_fingerprint_dialog.dart';
import 'admins_screen.dart';
import 'custom_roles_screen.dart';
import 'parents_screen.dart';
import 'students_screen.dart';
import 'teachers_screen.dart';
import 'workers_screen.dart';

const String _kindStudent = 'student';
const String _kindParent = 'parent';

/// Kind filter values (chip order). `admins` covers admin + staff accounts.
const List<String> _kindFilters = [
  'all',
  _kindStudent,
  AuthRoles.kindTeacher,
  AuthRoles.kindWorker,
  'admins',
  _kindParent,
];

/// The one-stop People page: everyone in the organisation in one list.
///
/// Click budget from the open page: Add = 1 (header button follows the
/// selected kind chip; other kinds via ▾), edit = 1 (tap the row),
/// delete = 2 + confirm (⋮ → Delete), enroll fingerprint = 2 (Enroll → tap a
/// device; 1 when there is a single device), attendance = 2 (⋮ → Attendance).
class AllPeopleScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;

  const AllPeopleScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
  });

  @override
  State<AllPeopleScreen> createState() => _AllPeopleScreenState();
}

class _SchoolPerson {
  final String kind;
  final String id;
  final String name;

  /// Meta line parts after the kind word (custom role, speciality…).
  final List<String> meta;

  /// ID shown in mono at the end of the meta line.
  final String? code;

  /// Extra text matched by search only (phones, emails).
  final String search;
  final List<String?> cardCandidates;
  final Student? student;
  final Teacher? teacher;
  final Worker? worker;
  final app_user.AppUser? user;
  final app_parent.Parent? parent;

  const _SchoolPerson({
    required this.kind,
    required this.id,
    required this.name,
    this.meta = const [],
    this.code,
    this.search = '',
    this.cardCandidates = const [],
    this.student,
    this.teacher,
    this.worker,
    this.user,
    this.parent,
  });

  bool get canEnrollOnDevice =>
      kind == AuthRoles.kindTeacher ||
      kind == AuthRoles.kindWorker ||
      kind == AuthRoles.kindAdmin ||
      kind == AuthRoles.kindStaff;

  bool get canEnrollFingerprint => kind == _kindStudent;

  bool get canEnroll => canEnrollOnDevice || canEnrollFingerprint;

  bool get canViewAttendance => kind == _kindStudent || kind == _kindParent;

  /// `worker` / `teacher` / `student` for records that can sign in with
  /// their ID + a PIN (sign-in accounts and contacts use passwords).
  String? get pinKind =>
      worker != null
          ? AuthRoles.kindWorker
          : teacher != null
          ? AuthRoles.kindTeacher
          : student != null
          ? _kindStudent
          : null;

  bool get hasPin =>
      worker?.hasPin ?? teacher?.hasPin ?? student?.hasPin ?? false;

  /// The ID number they sign in with (employee / member ID).
  bool get hasIdNumber => (code ?? '').trim().isNotEmpty;

  bool get isInactive =>
      (teacher != null && !teacher!.isActive) ||
      (worker != null && !worker!.isActive) ||
      (user != null && !user!.isActive) ||
      (parent != null && !parent!.isActive);
}

class _AllPeopleScreenState extends State<AllPeopleScreen> {
  bool _isLoading = true;
  List<_SchoolPerson> _people = [];
  List<Device> _devices = [];
  List<Role> _roles = [];
  Map<String, Set<int>> _usedSlotsByDevice = {};
  String _searchQuery = '';
  String _kindFilter = 'all';
  DeviceEnrollmentLookup _enrollments = const DeviceEnrollmentLookup.empty();

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// [silent] keeps the list on screen while refreshing (after an edit).
  Future<void> _load({bool silent = false}) async {
    // Keep current rows visible while refreshing (data is cache-first).
    try {
      final results = await Future.wait([
        FirebaseService.getStudents(),
        FirebaseService.getTeachers(),
        FirebaseService.getWorkers(),
        FirebaseService.getUsers(),
        FirebaseService.getParents(),
        FirebaseService.getDevices(),
        FirebaseService.getRoles(),
        FirebaseService.getDeviceEnrollments(),
      ]);
      if (!mounted) return;

      final students = results[0] as List<Student>;
      final teachers = results[1] as List<Teacher>;
      final workers = results[2] as List<Worker>;
      final users = results[3] as List<app_user.AppUser>;
      final parents = results[4] as List<app_parent.Parent>;
      final devices = results[5] as List<Device>;
      final roles = results[6] as List<Role>;
      final allEnrollments = results[7] as List<DeviceEnrollment>;

      final roleNames = {
        for (final r in roles)
          if (r.id != null) r.id!: r.name,
      };

      final usedSlots = <String, Set<int>>{};
      for (final e in allEnrollments) {
        usedSlots.putIfAbsent(e.deviceId, () => {}).add(e.slotId);
      }

      setState(() {
        _people = _buildPeople(
          students: students,
          teachers: teachers,
          workers: workers,
          users: users,
          parents: parents,
          roleNames: roleNames,
        );
        _devices = devices;
        _roles = roles;
        _usedSlotsByDevice = usedSlots;
        _isLoading = false;
      });
      unawaited(_loadEnrollments(devices));
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Load failed: $e')),
      );
    }
  }

  Future<void> _loadEnrollments(List<Device> devices) async {
    try {
      final lookup = await DeviceEnrollmentLookup.fetch(devices);
      if (!mounted) return;
      setState(() => _enrollments = lookup);
    } catch (_) {}
  }

  List<_SchoolPerson> _buildPeople({
    required List<Student> students,
    required List<Teacher> teachers,
    required List<Worker> workers,
    required List<app_user.AppUser> users,
    required List<app_parent.Parent> parents,
    required Map<String, String> roleNames,
  }) {
    final out = <_SchoolPerson>[];

    for (final s in students) {
      if (s.id == null) continue;
      out.add(
        _SchoolPerson(
          kind: _kindStudent,
          id: s.id!,
          name: s.name,
          code: s.registrationNumber,
          search: [s.fatherPhone, s.motherPhone].whereType<String>().join(' '),
          student: s,
        ),
      );
    }

    for (final t in teachers) {
      if (t.id == null) continue;
      final roleName = t.roleId != null ? roleNames[t.roleId!] : null;
      out.add(
        _SchoolPerson(
          kind: AuthRoles.kindTeacher,
          id: t.id!,
          name: t.name,
          meta: [
            if (roleName != null) roleName,
            if ((t.subject ?? '').isNotEmpty) t.subject!,
          ],
          code: t.employeeId,
          search: [t.phone, t.email].whereType<String>().join(' '),
          cardCandidates: [t.employeeId, t.id],
          teacher: t,
        ),
      );
    }

    for (final w in workers) {
      if (w.id == null) continue;
      final roleName =
          (w.roleId != null ? roleNames[w.roleId!] : null) ?? w.legacyRoleName;
      out.add(
        _SchoolPerson(
          kind: AuthRoles.kindWorker,
          id: w.id!,
          name: w.name,
          meta: [if ((roleName ?? '').isNotEmpty) roleName!],
          code: w.employeeId,
          search: [w.phone, w.email].whereType<String>().join(' '),
          cardCandidates: [w.employeeId, w.id],
          worker: w,
        ),
      );
    }

    for (final u in users) {
      if (u.id == null) continue;
      final kind = AuthRoles.kindForUserRole(u.role);
      if (kind == null) continue;
      final sid = u.schoolId;
      if (sid == null || sid.isEmpty) continue;
      final displayName =
          (u.name != null && u.name!.trim().isNotEmpty)
              ? u.name!.trim()
              : u.email;
      final roleName = u.roleId != null ? roleNames[u.roleId!] : null;
      out.add(
        _SchoolPerson(
          kind: kind,
          id: u.id!,
          name: displayName,
          meta: [roleName ?? u.email],
          search: [u.email, u.phone].whereType<String>().join(' '),
          cardCandidates: [u.id],
          user: u,
        ),
      );
    }

    for (final p in parents) {
      if (p.id == null) continue;
      final relation = (p.relationship ?? '').trim();
      out.add(
        _SchoolPerson(
          kind: _kindParent,
          id: p.id!,
          name: (p.name != null && p.name!.trim().isNotEmpty)
              ? p.name!.trim()
              : p.phone,
          meta: [
            if (relation.isNotEmpty)
              relation[0].toUpperCase() + relation.substring(1),
          ],
          code: p.phone,
          search: p.email ?? '',
          parent: p,
        ),
      );
    }

    out.sort((a, b) {
      final kindOrder = _kindSortIndex(a.kind).compareTo(_kindSortIndex(b.kind));
      if (kindOrder != 0) return kindOrder;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  int _kindSortIndex(String kind) {
    const order = [
      _kindStudent,
      AuthRoles.kindTeacher,
      AuthRoles.kindWorker,
      AuthRoles.kindAdmin,
      AuthRoles.kindStaff,
      _kindParent,
    ];
    final idx = order.indexOf(kind);
    return idx < 0 ? order.length : idx;
  }

  String _kindLabel(String kind) {
    final v = T.v;
    switch (kind) {
      case _kindStudent:
        return v.member;
      case _kindParent:
        return v.contact;
      case AuthRoles.kindTeacher:
        return v.lead;
      case AuthRoles.kindWorker:
        return v.worker;
      case AuthRoles.kindAdmin:
        return v.admin;
      case AuthRoles.kindStaff:
        return 'Staff';
      default:
        return kind;
    }
  }

  IconData _kindIcon(String kind) {
    switch (kind) {
      case _kindStudent:
        return Icons.person_outline_rounded;
      case _kindParent:
        return Icons.contact_phone_outlined;
      case AuthRoles.kindTeacher:
        return Icons.supervisor_account_outlined;
      case AuthRoles.kindWorker:
        return Icons.engineering_outlined;
      case AuthRoles.kindAdmin:
        return Icons.admin_panel_settings_outlined;
      case AuthRoles.kindStaff:
        return Icons.badge_outlined;
      default:
        return Icons.person_outline;
    }
  }

  String _filterLabel(String filter) {
    final v = T.v;
    switch (filter) {
      case _kindStudent:
        return v.members;
      case AuthRoles.kindTeacher:
        return v.leads;
      case AuthRoles.kindWorker:
        return v.workers;
      case 'admins':
        return v.admins;
      case _kindParent:
        return v.contacts;
      default:
        return 'Everyone';
    }
  }

  bool _matchesKind(_SchoolPerson p, String filter) {
    if (filter == 'all') return true;
    if (filter == 'admins') {
      return p.kind == AuthRoles.kindAdmin || p.kind == AuthRoles.kindStaff;
    }
    return p.kind == filter;
  }

  List<_SchoolPerson> get _filtered {
    return _people.where((p) {
      if (!_matchesKind(p, _kindFilter)) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match =
            p.name.toLowerCase().contains(q) ||
            p.meta.any((m) => m.toLowerCase().contains(q)) ||
            (p.code ?? '').toLowerCase().contains(q) ||
            _kindLabel(p.kind).toLowerCase().contains(q) ||
            p.search.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  String get _schoolId =>
      widget.schools.isNotEmpty ? (widget.schools.first.id ?? '') : '';

  void _openCustomRoles() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (routeCtx) => Scaffold(
              appBar: AppBar(title: const Text('Custom roles')),
              body: CustomRolesScreen(
                schools: widget.schools,
                onDataChanged: () {
                  _load(silent: true);
                  widget.onDataChanged?.call();
                },
                showSchoolFilter: false,
              ),
            ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Add / edit / delete — reuse each kind's own form dialog.
  // ------------------------------------------------------------------

  /// Kinds that can be created from this page (staff accounts are created
  /// from a custom role's "Create new").
  static const List<String> _addableKinds = [
    _kindStudent,
    AuthRoles.kindTeacher,
    AuthRoles.kindWorker,
    AuthRoles.kindAdmin,
    _kindParent,
  ];

  /// Kind created by the header's primary button: follows the selected
  /// chip, members by default.
  String get _primaryAddKind {
    switch (_kindFilter) {
      case 'all':
        return _kindStudent;
      case 'admins':
        return AuthRoles.kindAdmin;
      default:
        return _kindFilter;
    }
  }

  Future<void> _afterChange(bool changed) async {
    if (!changed || !mounted) return;
    await _load(silent: true);
    widget.onDataChanged?.call();
  }

  Future<void> _add(String kind) async {
    final bool saved;
    switch (kind) {
      case _kindStudent:
        saved = await showAddStudentDialog(context);
      case AuthRoles.kindTeacher:
        saved = await showTeacherFormDialog(
          context,
          schools: widget.schools,
          roles: _roles,
        );
      case AuthRoles.kindWorker:
        saved = await showWorkerFormDialog(
          context,
          schools: widget.schools,
          roles: _roles,
        );
      case AuthRoles.kindAdmin:
        saved = await showAdminFormDialog(
          context,
          schools: widget.schools,
          roles: _roles,
        );
      case _kindParent:
        saved = await showParentFormDialog(context, schools: widget.schools);
      default:
        return;
    }
    await _afterChange(saved);
  }

  Future<void> _edit(_SchoolPerson p) async {
    var saved = false;
    if (p.student != null) {
      saved = await showEditStudentDialog(context, p.student!);
    } else if (p.teacher != null) {
      saved = await showTeacherFormDialog(
        context,
        teacher: p.teacher,
        schools: widget.schools,
        roles: _roles,
      );
    } else if (p.worker != null) {
      saved = await showWorkerFormDialog(
        context,
        worker: p.worker,
        schools: widget.schools,
        roles: _roles,
      );
    } else if (p.user != null) {
      saved = await showAdminFormDialog(
        context,
        admin: p.user,
        schools: widget.schools,
        roles: _roles,
      );
    } else if (p.parent != null) {
      saved = await showParentFormDialog(
        context,
        parent: p.parent,
        schools: widget.schools,
      );
    }
    await _afterChange(saved);
  }

  /// Delete (or, for sign-in accounts, deactivate / reactivate) after a
  /// confirm dialog.
  Future<void> _remove(_SchoolPerson p) async {
    var done = false;
    if (p.student != null) {
      done = await confirmDeleteStudent(context, p.student!);
    } else if (p.teacher != null) {
      done = await confirmDeleteTeacher(context, p.teacher!);
    } else if (p.worker != null) {
      done = await confirmDeleteWorker(context, p.worker!);
    } else if (p.user != null) {
      done = await confirmToggleAdminActive(context, p.user!);
    } else if (p.parent != null) {
      done = await confirmDeleteParent(context, p.parent!);
    }
    await _afterChange(done);
  }

  // ------------------------------------------------------------------
  // Enroll / attendance
  // ------------------------------------------------------------------

  Future<void> _enroll(_SchoolPerson person) async {
    final v = T.v;
    if (person.kind == _kindParent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Not for ${v.l(v.contacts)}'),
        ),
      );
      return;
    }

    if (!person.canEnroll) return;

    if (person.kind == _kindStudent && person.student != null) {
      final saved = await showStudentFingerprintDialog(
        context: context,
        student: person.student!,
      );
      if (saved) {
        await _load(silent: true);
        widget.onDataChanged?.call();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fingerprint saved')),
        );
      }
      return;
    }

    EnrollmentParticipant? participant;
    if (person.teacher != null && person.teacher!.isActive) {
      participant = EnrollmentParticipant.fromTeacher(person.teacher!);
    } else if (person.worker != null && person.worker!.isActive) {
      participant = EnrollmentParticipant.fromWorker(person.worker!);
    } else if (person.user != null && person.user!.isActive) {
      participant = EnrollmentParticipant.fromAdminUser(person.user!);
    }
    if (participant == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inactive or missing ID')),
      );
      return;
    }

    // The rows may come from the cache; take used slots from the server's
    // exact list so a free slot is never someone else's fingerprint.
    var usedSlots = _usedSlotsByDevice;
    try {
      final fresh = await FirebaseService.getDeviceEnrollments(fresh: true);
      usedSlots = <String, Set<int>>{};
      for (final e in fresh) {
        usedSlots.putIfAbsent(e.deviceId, () => {}).add(e.slotId);
      }
    } catch (_) {}
    if (!mounted) return;

    final result = await showPersonDeviceEnrollDialog(
      context: context,
      participant: participant,
      devices: _devices,
      schoolId: _schoolId,
      usedSlotsByDevice: usedSlots,
    );
    if (result != null) {
      await _load(silent: true);
      widget.onDataChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${person.name} enrolled')),
      );
    }
  }

  List<Student> _linkedStudentsForParent(app_parent.Parent parent) {
    if (parent.studentIds.isEmpty) return const [];
    final ids = parent.studentIds.toSet();
    return _people
        .where((p) => p.student?.id != null && ids.contains(p.student!.id))
        .map((p) => p.student!)
        .toList();
  }

  Future<void> _viewAttendance(_SchoolPerson person) async {
    final v = T.v;
    if (person.kind == _kindStudent && person.student != null) {
      await showStudentAttendanceDialog(context, person.student!);
      return;
    }

    if (person.kind == _kindParent && person.parent != null) {
      final linked = _linkedStudentsForParent(person.parent!);
      if (linked.isEmpty) {
        await _showAttendanceUnavailableDialog(
          person.name,
          'No linked ${v.l(v.members)}.',
        );
        return;
      }
      if (linked.length == 1) {
        await showStudentAttendanceDialog(context, linked.first);
        return;
      }
      final picked = await showDialog<Student>(
        context: context,
        builder: (dialogCtx) {
          final colorScheme = Theme.of(dialogCtx).colorScheme;
          return AlertDialog(
            title: Text(person.name),
            content: SizedBox(
              width: 360,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: linked.length,
                separatorBuilder:
                    (_, __) => Divider(
                      height: 1,
                      color: colorScheme.outlineVariant,
                    ),
                itemBuilder: (_, i) {
                  final student = linked[i];
                  return ListTile(
                    leading: ZAvatar(student.name, size: 32),
                    title: Text(student.name),
                    subtitle: Text(student.registrationNumber ?? '—'),
                    onTap: () => Navigator.pop(dialogCtx, student),
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      );
      if (picked != null && mounted) {
        await showStudentAttendanceDialog(context, picked);
      }
      return;
    }

    await _showAttendanceUnavailableDialog(
      person.name,
      '${v.members} only.',
    );
  }

  Future<void> _showAttendanceUnavailableDialog(
    String personName,
    String message,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return showDialog(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            title: Text(personName),
            content: Text(
              message,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('OK'),
              ),
            ],
          ),
    );
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------

  bool _isEnrolled(_SchoolPerson p) =>
      (p.kind == _kindStudent && p.student?.fingerprintData != null) ||
      (p.cardCandidates.isNotEmpty &&
          _enrollments.findEnrollments(p.cardCandidates).isNotEmpty);

  void _clearFilters() => setState(() {
    _searchQuery = '';
    _kindFilter = 'all';
  });

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AdminListSkeleton();
    }

    final v = T.v;
    final filtered = _filtered;
    final compact = zIsCompact(context);
    final total = _people.length;
    // One count line for the rows on screen: who still needs a fingerprint.
    final enrollable =
        filtered.where((p) => p.canEnroll && !p.isInactive).toList();
    final enrolled = enrollable.where(_isEnrolled).length;
    final toEnroll = enrollable.length - enrolled;
    final selectedFilter = _kindFilters.indexOf(_kindFilter);

    return AdminListScaffold(
      title: total == 1 ? '1 person' : '$total ${v.l(v.people)}',
      searchHint: 'Search name or ID',
      searchQuery: _searchQuery,
      onSearchChanged: (q) => setState(() => _searchQuery = q),
      schools: widget.schools,
      schoolFilter: 'all',
      onSchoolFilterChanged: (_) {},
      showSchoolFilter: false,
      // One split button: "+ Add <kind>" (1 tap) | ▾ for every other kind.
      headerExtras: _buildAddSplitButton(),
      chips: Row(
        children: [
          Expanded(
            child: ZFilterChips(
              labels: [for (final f in _kindFilters) _filterLabel(f)],
              counts: [
                for (final f in _kindFilters)
                  f == 'all'
                      ? null
                      : _people.where((p) => _matchesKind(p, f)).length,
              ],
              selected: selectedFilter < 0 ? 0 : selectedFilter,
              onSelected:
                  (i) => setState(() => _kindFilter = _kindFilters[i]),
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: _openCustomRoles,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            child: Text(compact ? 'Roles' : 'Custom roles'),
          ),
        ],
      ),
      countLine:
          enrollable.isEmpty
              ? null
              : AdminCountLine([
                (enrolled, 'enrolled'),
                (toEnroll == 0 ? null : toEnroll, 'to enroll'),
              ]),
      listContent:
          filtered.isEmpty
              ? _buildEmpty()
              : ZListCard(
                children: [for (final p in filtered) _buildRow(p)],
              ),
    );
  }

  /// Empty states teach the next step: add someone, or clear the filters.
  Widget _buildEmpty() {
    final v = T.v;
    if (_searchQuery.isEmpty) {
      final kind = _primaryAddKind;
      return ZEmpty(
        icon: Icons.groups_outlined,
        title:
            _kindFilter == 'all'
                ? 'No one yet'
                : 'No ${v.l(_filterLabel(_kindFilter))} yet',
        action: OutlinedButton.icon(
          onPressed: () => _add(kind),
          icon: const Icon(Icons.add, size: 18),
          label: Text('Add ${v.l(_kindLabel(kind))}'),
        ),
      );
    }
    return ZEmpty(
      icon: Icons.search_off_rounded,
      title: 'No matches',
      action: OutlinedButton(
        onPressed: _clearFilters,
        child: const Text('Clear filters'),
      ),
    );
  }

  /// Primary add action as a split button: the left part adds the kind of
  /// the selected chip (members by default) in one tap; the ▾ part lists
  /// every kind that can be added.
  Widget _buildAddSplitButton() {
    const radius = Radius.circular(99);
    const inner = Radius.circular(6);
    final kind = _primaryAddKind;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ElevatedButton.icon(
          onPressed: () => _add(kind),
          icon: const Icon(Icons.add, size: 18),
          label: Text('Add ${T.v.l(_kindLabel(kind))}'),
          style: ElevatedButton.styleFrom(
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.horizontal(left: radius, right: inner),
            ),
          ),
        ),
        const SizedBox(width: 2),
        MenuAnchor(
          alignmentOffset: const Offset(0, 6),
          menuChildren: [
            for (final k in _addableKinds)
              MenuItemButton(
                leadingIcon: Icon(_kindIcon(k), size: 18),
                onPressed: () => _add(k),
                child: Text('Add ${T.v.l(_kindLabel(k))}'),
              ),
          ],
          builder:
              (context, controller, _) => Tooltip(
                message: 'Add someone else',
                child: ElevatedButton(
                  onPressed:
                      () =>
                          controller.isOpen
                              ? controller.close()
                              : controller.open(),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(40, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.horizontal(
                        left: inner,
                        right: radius,
                      ),
                    ),
                  ),
                  child: const Icon(Icons.expand_more_rounded, size: 20),
                ),
              ),
        ),
      ],
    );
  }

  /// One row: avatar · name / `kind · role · CODE` · Enrolled or Enroll
  /// (Inactive when paused) · ⋮ (attendance, sign-in PIN, reset password,
  /// delete).
  Widget _buildRow(_SchoolPerson person) {
    final hits = _enrollments.findEnrollments(person.cardCandidates);
    final enrolled = _isEnrolled(person);
    final user = person.user;

    final Widget? trailing;
    if (person.isInactive) {
      trailing = const ZTag('Inactive', tone: ZTone.warn);
    } else if (person.canEnroll) {
      trailing = EnrollTrailing(
        enrolled: enrolled,
        enrollments: hits,
        onEnroll: () => _enroll(person),
      );
    } else {
      trailing = null;
    }

    final removeLabel =
        user != null ? (user.isActive ? 'Deactivate' : 'Reactivate') : 'Delete';
    final removeIcon =
        user != null
            ? (user.isActive
                ? Icons.block_rounded
                : Icons.check_circle_outline_rounded)
            : Icons.delete_outline_rounded;

    return AdminPersonRow(
      key: ValueKey('person-${person.kind}-${person.id}'),
      name: person.name,
      meta: [_kindLabel(person.kind), ...person.meta, if (person.hasPin) 'PIN'],
      code: person.code,
      trailing: trailing,
      onTap: () => _edit(person),
      menu: [
        if (person.canViewAttendance)
          AdminRowMenuItem(
            label: 'Attendance',
            icon: Icons.event_note_outlined,
            onSelected: () => _viewAttendance(person),
          ),
        if (person.canEnroll && enrolled && !person.isInactive)
          AdminRowMenuItem(
            label: 'Enroll again',
            icon: Icons.fingerprint_rounded,
            onSelected: () => _enroll(person),
          ),
        if (person.pinKind != null)
          AdminRowMenuItem(
            label: 'Sign-in PIN',
            icon: Icons.pin_outlined,
            enabled: person.hasIdNumber,
            tooltip: person.hasIdNumber ? null : 'Add an ID first',
            onSelected: () async {
              final changed = await showSetPinDialog(
                context,
                kind: person.pinKind!,
                personId: person.id,
                name: person.name,
                hasPin: person.hasPin,
              );
              if (changed != null && mounted) _load(silent: true);
            },
          ),
        if (user != null)
          AdminRowMenuItem(
            label: 'Reset password',
            icon: Icons.lock_reset_rounded,
            onSelected: () => showResetAdminPasswordDialog(context, user),
          ),
        AdminRowMenuItem(
          label: removeLabel,
          icon: removeIcon,
          danger: user == null || user.isActive,
          onSelected: () => _remove(person),
        ),
      ],
    );
  }
}
