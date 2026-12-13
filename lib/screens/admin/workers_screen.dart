import 'dart:async';

import 'package:flutter/material.dart';
import '../../models/role.dart';
import '../../models/school.dart';
import '../../models/worker.dart';
import '../../services/device_enrollment_lookup_service.dart';
import '../../services/firebase_service.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';
import '../../widgets/admin/enrolled_badge.dart';
import '../../widgets/admin/enrollment_participant.dart';
import '../../widgets/admin/person_device_enroll_dialog.dart';
import '../../widgets/admin/pin_dialog.dart';

/// Screen for `workers/` records, shown to users as [Vocab.workers].
class WorkersScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;

  const WorkersScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
  });

  @override
  State<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends State<WorkersScreen> {
  bool _isLoading = true;
  List<Worker> _workers = [];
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
        FirebaseService.getWorkers(),
        FirebaseService.getRoles(),
      ]);
      if (!mounted) return;
      setState(() {
        _workers = results[0] as List<Worker>;
        _roles = results[1] as List<Role>;
        _isLoading = false;
      });
      unawaited(_loadEnrollments());
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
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
    } catch (_) {}
  }

  /// Display label for [w]'s role: prefers a lookup of `roleId → Role.name`
  /// in the loaded role list, falls back to the legacy free-form text for
  /// not-yet-migrated workers.
  String? _roleLabel(Worker w) {
    if (w.roleId != null && w.roleId!.isNotEmpty) {
      for (final role in _roles) {
        if (role.id == w.roleId) return role.name;
      }
    }
    return w.legacyRoleName;
  }

  List<Worker> get _filtered {
    return _workers.where((w) {
      if (_schoolFilter != 'all' && w.schoolId != _schoolFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final label = (_roleLabel(w) ?? '').toLowerCase();
        final match =
            w.name.toLowerCase().contains(q) ||
            label.contains(q) ||
            (w.employeeId ?? '').toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  bool _isEnrolled(Worker w) =>
      w.fingerprintData != null ||
      _enrollments.findEnrollments([w.employeeId, w.id]).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AdminListSkeleton();
    }

    final filtered = _filtered;
    final scoped = _schoolFilter == 'all'
        ? _workers
        : _workers.where((w) => w.schoolId == _schoolFilter).toList();
    final enrollable = filtered.where((w) => w.isActive).toList();
    final enrolled = enrollable.where(_isEnrolled).length;
    final v = T.v;
    return AdminListScaffold(
      title: adminCountTitle(scoped.length, v.worker, v.workers),
      searchHint: 'Search name, role or ID',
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
      listContent:
          filtered.isEmpty
              ? (_workers.isEmpty
                  ? ZEmpty(
                    icon: Icons.engineering_outlined,
                    title: 'No ${v.l(v.workers)} yet',
                    action: OutlinedButton.icon(
                      onPressed: () => _showFormDialog(),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text('Add ${v.l(v.worker)}'),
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
                  for (final w in filtered)
                    KeyedSubtree(
                      key: ValueKey(w.id ?? w.name),
                      child: _buildRow(w),
                    ),
                ],
              ),
    );
  }

  /// avatar · name / `role · ID` · Enrolled or Enroll · ⋮
  Widget _buildRow(Worker w) {
    final schoolName = widget.schools
        .where((s) => s.id == w.schoolId)
        .map((s) => s.name)
        .firstOrNull;
    final hits = _enrollments.findEnrollments([w.employeeId, w.id]);
    final enrolled = _isEnrolled(w);
    final hasId = (w.employeeId ?? '').trim().isNotEmpty;

    return AdminPersonRow(
      onTap: () => _showFormDialog(worker: w),
      name: w.name,
      meta: [
        _roleLabel(w) ?? 'No role',
        if (w.hasPin) 'PIN',
        if (widget.showSchoolFilter && widget.schools.length > 1) schoolName,
      ],
      code: w.employeeId,
      trailing: w.isActive
          ? EnrollTrailing(
              enrolled: enrolled,
              enrollments: hits,
              onEnroll: () => _enroll(w),
            )
          : const ZTag('Inactive', tone: ZTone.warn),
      menu: [
        if (enrolled && w.isActive)
          AdminRowMenuItem(
            label: 'Enroll again',
            icon: Icons.fingerprint_rounded,
            onSelected: () => _enroll(w),
          ),
        AdminRowMenuItem(
          label: 'Sign-in PIN',
          icon: Icons.pin_outlined,
          enabled: w.id != null && hasId,
          tooltip: hasId ? null : 'Add an ID first',
          onSelected: () async {
            final changed = await showSetPinDialog(
              context,
              kind: 'worker',
              personId: w.id!,
              name: w.name,
              hasPin: w.hasPin,
            );
            if (changed != null && mounted) _load();
          },
        ),
        AdminRowMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onSelected: () => _confirmDelete(w),
        ),
      ],
    );
  }

  /// Person-first fingerprint enrollment: Enroll → tap a device (2 taps).
  Future<void> _enroll(Worker w) async {
    if (!w.isActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${w.name} is inactive')),
      );
      return;
    }
    final result = await enrollPersonOnDevice(
      context,
      participant: EnrollmentParticipant.fromWorker(w),
      schoolId: w.schoolId,
    );
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${w.name} enrolled')),
    );
    unawaited(_loadEnrollments());
  }

  Future<void> _showFormDialog({Worker? worker}) async {
    final saved = await showWorkerFormDialog(
      context,
      worker: worker,
      schools: widget.schools,
      roles: _roles,
    );
    if (!saved || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  Future<void> _confirmDelete(Worker w) async {
    final deleted = await confirmDeleteWorker(context, w);
    if (!deleted || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }
}

/// Add / edit form for a `workers/` record (shown as [Vocab.worker]).
/// Shared by the workers screen and the People page. Resolves to true once
/// the record was saved.
Future<bool> showWorkerFormDialog(
  BuildContext context, {
  Worker? worker,
  required List<School> schools,
  required List<Role> roles,
}) async {
    final v = T.v;
    // Active roles available for assignment. The roles list is already
    // school-scoped server-side via `getRoles()`; we don't re-filter by
    // `appliesTo` because any role can be assigned to any kind, nor by
    // strict `schoolId` equality (legacy roles may have empty schoolId).
    List<Role> rolesForSchool(String? schoolId) =>
        roles.where((role) => role.isActive).toList();
    List<DropdownMenuItem<String?>> roleDropdownItems(String? schoolId) => [
      const DropdownMenuItem<String?>(
        value: null,
        child: Text('No role'),
      ),
      for (final role in rolesForSchool(schoolId))
        DropdownMenuItem<String?>(value: role.id, child: Text(role.name)),
    ];

    final nameController = TextEditingController(text: worker?.name ?? '');
    final employeeIdController = TextEditingController(
      text: worker?.employeeId ?? '',
    );
    final phoneController = TextEditingController(text: worker?.phone ?? '');
    final emailController = TextEditingController(text: worker?.email ?? '');
    String? schoolId = worker?.schoolId;
    String? selectedRoleId = worker?.roleId;
    bool isActive = worker?.isActive ?? true;
    bool isSaving = false;
    final isEdit = worker != null;

    if (schoolId == null && schools.isNotEmpty) {
      schoolId = schools.first.id;
    }
    if (selectedRoleId != null &&
        !rolesForSchool(schoolId).any((r) => r.id == selectedRoleId)) {
      selectedRoleId = null;
    }

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogCtx) => StatefulBuilder(
            builder:
                (dialogCtx, setStateDialog) => AlertDialog(
                  backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
                  title: Text(
                    isEdit ? 'Edit ${v.l(v.worker)}' : 'Add ${v.l(v.worker)}',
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
                            decoration: adminInputDecoration(
                              'Name',
                              required: true,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (schools.length > 1) ...[
                            DropdownButtonFormField<String?>(
                              initialValue: schoolId,
                              decoration: adminInputDecoration(
                                v.org,
                                required: true,
                              ),
                              dropdownColor:
                                  Theme.of(dialogCtx).colorScheme.surface,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              items:
                                  schools
                                      .map(
                                        (s) => DropdownMenuItem<String?>(
                                          value: s.id,
                                          child: Text(s.name),
                                        ),
                                      )
                                      .toList(),
                              onChanged:
                                  (v) => setStateDialog(() {
                                    schoolId = v;
                                    if (selectedRoleId != null &&
                                        !rolesForSchool(schoolId).any(
                                          (r) => r.id == selectedRoleId,
                                        )) {
                                      selectedRoleId = null;
                                    }
                                  }),
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextField(
                            controller: employeeIdController,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: adminInputDecoration('Employee ID'),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String?>(
                            key: ValueKey(
                              'worker-role-$schoolId-$selectedRoleId',
                            ),
                            initialValue: selectedRoleId,
                            decoration: adminInputDecoration('Role'),
                            dropdownColor:
                                Theme.of(dialogCtx).colorScheme.surface,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            items: roleDropdownItems(schoolId),
                            onChanged: (v) =>
                                setStateDialog(() => selectedRoleId = v),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: phoneController,
                            keyboardType: TextInputType.phone,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: adminInputDecoration('Phone'),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: emailController,
                            keyboardType: TextInputType.emailAddress,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: adminInputDecoration('Email'),
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: isActive,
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
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed:
                          isSaving ? null : () => Navigator.pop(dialogCtx),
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
                                if (nameController.text.trim().isEmpty ||
                                    schoolId == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Name and ${v.l(v.org)} required',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                setStateDialog(() => isSaving = true);
                                try {
                                  final updated = Worker(
                                    id: worker?.id,
                                    name: nameController.text.trim(),
                                    schoolId: schoolId!,
                                    roleId: selectedRoleId,
                                    employeeId:
                                        employeeIdController.text.trim().isEmpty
                                            ? null
                                            : employeeIdController.text.trim(),
                                    phone:
                                        phoneController.text.trim().isEmpty
                                            ? null
                                            : phoneController.text.trim(),
                                    email:
                                        emailController.text.trim().isEmpty
                                            ? null
                                            : emailController.text.trim(),
                                    fingerprintData: worker?.fingerprintData,
                                    fingerprintTimestamp:
                                        worker?.fingerprintTimestamp,
                                    isActive: isActive,
                                    createdAt: worker?.createdAt,
                                  );
                                  if (isEdit) {
                                    await FirebaseService.updateWorker(updated);
                                  } else {
                                    await FirebaseService.addWorker(updated);
                                  }
                                  if (!dialogCtx.mounted) return;
                                  Navigator.pop(dialogCtx, true);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        isEdit
                                            ? '${v.worker} updated'
                                            : '${v.worker} added',
                                      ),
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
                      child: Text(
                        isSaving ? 'Saving…' : (isEdit ? 'Save' : 'Add'),
                      ),
                    ),
                  ],
                ),
          ),
    );
    return saved == true;
}

/// Confirm + delete a `workers/` record. Resolves to true once deleted.
Future<bool> confirmDeleteWorker(BuildContext context, Worker w) async {
    final v = T.v;
    final deleted = await showDialog<bool>(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
            title: Text(
              'Delete ${w.name}?',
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
                    await FirebaseService.deleteWorker(w.id!);
                    if (!dialogCtx.mounted) return;
                    Navigator.pop(dialogCtx, true);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${v.worker} deleted')),
                    );
                  } catch (e) {
                    if (!context.mounted) return;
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
    return deleted == true;
}
