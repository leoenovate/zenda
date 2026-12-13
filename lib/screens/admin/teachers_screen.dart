import 'dart:async';

import 'package:flutter/material.dart';
import '../../models/role.dart';
import '../../models/school.dart';
import '../../models/teacher.dart';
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
import '../../widgets/admin/role_dropdown.dart';

/// Label for a lead's free-text `subject` field: "Subject" for schools,
/// "Speciality" for every other kind of organisation.
String leadSubjectLabel() =>
    T.v.type == OrgType.school ? 'Subject' : 'Speciality';

/// Screen for `teachers/` records, shown to users as [Vocab.leads].
class TeachersScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;

  const TeachersScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
  });

  @override
  State<TeachersScreen> createState() => _TeachersScreenState();
}

class _TeachersScreenState extends State<TeachersScreen> {
  bool _isLoading = true;
  List<Teacher> _teachers = [];
  List<Role> _roles = [];
  String _searchQuery = '';
  String _schoolFilter = 'all';
  DeviceEnrollmentLookup _enrollments =
      const DeviceEnrollmentLookup.empty();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        FirebaseService.getTeachers(),
        FirebaseService.getRoles(),
      ]);
      if (!mounted) return;
      setState(() {
        _teachers = results[0] as List<Teacher>;
        _roles = results[1] as List<Role>;
        _isLoading = false;
      });
      // Refresh enrollment badges in the background — slow HTTP queries
      // against each device shouldn't block the list from rendering.
      unawaited(_loadEnrollments());
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Load failed: $e')),
      );
    }
  }

  Future<void> _loadEnrollments() async {
    try {
      final devices = await FirebaseService.getDevices();
      final lookup = await DeviceEnrollmentLookup.fetch(devices);
      if (!mounted) return;
      setState(() => _enrollments = lookup);
    } catch (_) {
      // Silently leave the badge off if we can't reach the device API.
    }
  }

  /// Display label for [t]'s custom role: looks up `roleId → Role.name`.
  String? _roleLabel(Teacher t) {
    if (t.roleId == null || t.roleId!.isEmpty) return null;
    for (final r in _roles) {
      if (r.id == t.roleId) return r.name;
    }
    return null;
  }

  List<Teacher> get _filtered {
    return _teachers.where((t) {
      if (_schoolFilter != 'all' && t.schoolId != _schoolFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = t.name.toLowerCase().contains(q) ||
            (t.email ?? '').toLowerCase().contains(q) ||
            (t.subject ?? '').toLowerCase().contains(q) ||
            (t.employeeId ?? '').toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AdminListSkeleton();
    }

    final filtered = _filtered;
    final scoped = _schoolFilter == 'all'
        ? _teachers
        : _teachers.where((t) => t.schoolId == _schoolFilter).toList();
    final enrollable = filtered.where((t) => t.isActive).toList();
    final enrolled = enrollable
        .where((t) =>
            _enrollments.findEnrollments([t.employeeId, t.id]).isNotEmpty)
        .length;

    final v = T.v;
    return AdminListScaffold(
      title: adminCountTitle(scoped.length, v.lead, v.leads),
      searchHint: 'Search name or ID',
      searchQuery: _searchQuery,
      onSearchChanged: (v) => setState(() => _searchQuery = v),
      schools: widget.schools,
      schoolFilter: _schoolFilter,
      onSchoolFilterChanged: (v) => setState(() => _schoolFilter = v),
      showSchoolFilter: widget.showSchoolFilter && widget.schools.length > 1,
      onAddPressed: () => _showFormDialog(),
      countLine: enrollable.isEmpty
          ? null
          : AdminCountLine([
              (enrolled, 'enrolled'),
              (enrolled == enrollable.length
                  ? null
                  : enrollable.length - enrolled, 'to enroll'),
            ]),
      listContent: filtered.isEmpty
          ? (_teachers.isEmpty
              ? ZEmpty(
                  icon: Icons.supervisor_account_outlined,
                  title: 'No ${v.l(v.leads)} yet',
                  action: OutlinedButton.icon(
                    onPressed: () => _showFormDialog(),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text('Add ${v.l(v.lead)}'),
                  ),
                )
              : ZEmpty(
                  icon: Icons.search_off_rounded,
                  title: 'No matches',
                  action: OutlinedButton(
                    onPressed: () => setState(() {
                      _searchQuery = '';
                      _schoolFilter = 'all';
                    }),
                    child: const Text('Clear filters'),
                  ),
                ))
          : ZListCard(
              children: [
                for (final t in filtered)
                  KeyedSubtree(
                    key: ValueKey(t.id ?? t.name),
                    child: _buildRow(t),
                  ),
              ],
            ),
    );
  }

  /// avatar · name / `role · speciality · ID` · Enrolled or Enroll · ⋮
  Widget _buildRow(Teacher t) {
    final schoolName = widget.schools
        .where((s) => s.id == t.schoolId)
        .map((s) => s.name)
        .firstOrNull;
    final hits = _enrollments.findEnrollments([t.employeeId, t.id]);
    final enrolled = hits.isNotEmpty;
    final hasId = (t.employeeId ?? '').trim().isNotEmpty;

    return AdminPersonRow(
      onTap: () => _showFormDialog(teacher: t),
      name: t.name,
      meta: [
        _roleLabel(t),
        t.subject,
        if (t.hasPin) 'PIN',
        if (widget.showSchoolFilter && widget.schools.length > 1) schoolName,
      ],
      code: t.employeeId,
      trailing: t.isActive
          ? EnrollTrailing(
              enrolled: enrolled,
              enrollments: hits,
              onEnroll: () => _enroll(t),
            )
          : const ZTag('Inactive', tone: ZTone.warn),
      menu: [
        if (enrolled && t.isActive)
          AdminRowMenuItem(
            label: 'Enroll again',
            icon: Icons.fingerprint_rounded,
            onSelected: () => _enroll(t),
          ),
        AdminRowMenuItem(
          label: 'Sign-in PIN',
          icon: Icons.pin_outlined,
          enabled: t.id != null && hasId,
          tooltip: hasId ? null : 'Add an ID first',
          onSelected: () async {
            final changed = await showSetPinDialog(
              context,
              kind: AuthRoles.kindTeacher,
              personId: t.id!,
              name: t.name,
              hasPin: t.hasPin,
            );
            if (changed != null && mounted) _load();
          },
        ),
        AdminRowMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onSelected: () => _confirmDelete(t),
        ),
      ],
    );
  }

  /// Person-first fingerprint enrollment: Enroll → tap a device (2 taps).
  Future<void> _enroll(Teacher t) async {
    if (!t.isActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${t.name} is inactive')),
      );
      return;
    }
    final result = await enrollPersonOnDevice(
      context,
      participant: EnrollmentParticipant.fromTeacher(t),
      schoolId: t.schoolId,
    );
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${t.name} enrolled')),
    );
    unawaited(_loadEnrollments());
  }

  Future<void> _showFormDialog({Teacher? teacher}) async {
    final saved = await showTeacherFormDialog(
      context,
      teacher: teacher,
      schools: widget.schools,
      roles: _roles,
    );
    if (!saved || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  Future<void> _confirmDelete(Teacher t) async {
    final deleted = await confirmDeleteTeacher(context, t);
    if (!deleted || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }
}

/// Add / edit form for a `teachers/` record (shown as [Vocab.lead]).
/// Shared by the leads screen and the People page. Resolves to true once
/// the record was saved.
Future<bool> showTeacherFormDialog(
  BuildContext context, {
  Teacher? teacher,
  required List<School> schools,
  required List<Role> roles,
}) async {
    final nameController = TextEditingController(text: teacher?.name ?? '');
    final emailController = TextEditingController(text: teacher?.email ?? '');
    final phoneController = TextEditingController(text: teacher?.phone ?? '');
    final subjectController = TextEditingController(text: teacher?.subject ?? '');
    final employeeIdController = TextEditingController(text: teacher?.employeeId ?? '');
    String? schoolId = teacher?.schoolId;
    String? selectedRoleId = teacher?.roleId;
    bool isActive = teacher?.isActive ?? true;
    bool isSaving = false;
    final isEdit = teacher != null;
    final v = T.v;

    if (schoolId == null && schools.isNotEmpty) {
      schoolId = schools.first.id;
    }
    // Clear the selection only if the role no longer exists in the
    // loaded list. Don't gate on appliesTo (any role can be assigned
    // to any kind) or strict schoolId equality (legacy data may have
    // mismatched schoolId fields).
    if (selectedRoleId != null &&
        !roles.any((r) => r.id == selectedRoleId)) {
      selectedRoleId = null;
    }

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setStateDialog) => AlertDialog(
          backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
          title: Text(
            isEdit ? 'Edit ${v.l(v.lead)}' : 'Add ${v.l(v.lead)}',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Name', required: true),
                  ),
                  const SizedBox(height: 16),
                  if (schools.length > 1) ...[
                    DropdownButtonFormField<String?>(
                      initialValue: schoolId,
                      decoration: adminInputDecoration(v.org, required: true),
                      dropdownColor: Theme.of(dialogCtx).colorScheme.surface,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      items: schools
                          .map((s) => DropdownMenuItem<String?>(
                                value: s.id,
                                child: Text(s.name),
                              ))
                          .toList(),
                      onChanged: (v) => setStateDialog(() => schoolId = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Email'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Phone'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: subjectController,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration(leadSubjectLabel()),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: employeeIdController,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Employee ID'),
                  ),
                  const SizedBox(height: 16),
                  RoleDropdown(
                    roles: roles,
                    kind: AuthRoles.kindTeacher,
                    schoolId: schoolId,
                    selectedRoleId: selectedRoleId,
                    onChanged: (v) => setStateDialog(() => selectedRoleId = v),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isActive,
                    title: Text('Active', style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
                    onChanged: (v) => setStateDialog(() => isActive = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
              child: Text('Cancel', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (nameController.text.trim().isEmpty || schoolId == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Name and ${v.l(v.org)} required')),
                        );
                        return;
                      }
                      setStateDialog(() => isSaving = true);
                      try {
                        final updated = Teacher(
                          id: teacher?.id,
                          name: nameController.text.trim(),
                          schoolId: schoolId!,
                          email: emailController.text.trim().isEmpty
                              ? null
                              : emailController.text.trim(),
                          phone: phoneController.text.trim().isEmpty
                              ? null
                              : phoneController.text.trim(),
                          subject: subjectController.text.trim().isEmpty
                              ? null
                              : subjectController.text.trim(),
                          employeeId: employeeIdController.text.trim().isEmpty
                              ? null
                              : employeeIdController.text.trim(),
                          roleId: selectedRoleId,
                          isActive: isActive,
                          createdAt: teacher?.createdAt,
                        );
                        if (isEdit) {
                          await FirebaseService.updateTeacher(updated);
                        } else {
                          await FirebaseService.addTeacher(updated);
                        }
                        if (!dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx, true);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(isEdit ? '${v.lead} updated' : '${v.lead} added'),
                          ),
                        );
                      } catch (e) {
                        if (dialogCtx.mounted) {
                          setStateDialog(() => isSaving = false);
                        }
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Error: $e')),
                        );
                      }
                    },
              child: Text(isSaving ? 'Saving…' : (isEdit ? 'Save' : 'Add')),
            ),
          ],
        ),
      ),
    );
    return saved == true;
}

/// Confirm + delete a `teachers/` record. Resolves to true once deleted.
Future<bool> confirmDeleteTeacher(BuildContext context, Teacher t) async {
  final v = T.v;
  final deleted = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
      title: Text('Delete ${t.name}?', style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
      content: Text(
        "This can't be undone.",
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx),
          child: Text('Cancel', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
        ElevatedButton(
          onPressed: () async {
            try {
              await FirebaseService.deleteTeacher(t.id!);
              if (!dialogCtx.mounted) return;
              Navigator.pop(dialogCtx, true);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${v.lead} deleted')),
              );
            } catch (e) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Error: $e')),
              );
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
  return deleted == true;
}
