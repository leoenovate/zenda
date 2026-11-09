import 'package:flutter/material.dart';

import '../../models/role.dart';
import '../../models/school.dart';
import '../../services/auth_service.dart';
import '../../services/firebase_service.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';
import 'role_employees_screen.dart';

/// Admin-list screen for managing custom role definitions for a school.
/// Distinct from built-in system roles (admin/teacher/parent/worker/student);
/// these are free-form labels schools can attach to staff.
class CustomRolesScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;
  final String? focusedRoleId;
  final String? titleOverride;
  final String? subtitleOverride;

  /// Optional callback fired with `(focusForm: true)` shortly after mount when
  /// the caller wants the create dialog to open immediately (e.g. when
  /// arriving from the sidebar's "Add new role" button).
  final bool autoOpenForm;

  const CustomRolesScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
    this.focusedRoleId,
    this.titleOverride,
    this.subtitleOverride,
    this.autoOpenForm = false,
  });

  @override
  State<CustomRolesScreen> createState() => _CustomRolesScreenState();
}

class _CustomRolesScreenState extends State<CustomRolesScreen> {
  bool _isLoading = true;
  List<Role> _roles = [];
  String _searchQuery = '';
  String _schoolFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.autoOpenForm && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showFormDialog();
        });
      }
    });
  }

  Future<void> _load() async {
    try {
      final roles = await FirebaseService.getRoles();
      if (!mounted) return;
      setState(() {
        _roles = roles;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Load failed: $e')));
    }
  }

  List<School> get _effectiveSchools {
    if (widget.schools.isNotEmpty) return widget.schools;
    final sessionId = AuthService.currentSchoolId;
    if (sessionId != null && sessionId.isNotEmpty) {
      return [School(id: sessionId, name: 'Your ${T.v.l(T.v.org)}')];
    }
    return const [];
  }

  List<Role> get _filtered {
    return _roles.where((r) {
      if (widget.focusedRoleId != null && r.id != widget.focusedRoleId) {
        return false;
      }
      if (_schoolFilter != 'all' && r.schoolId != _schoolFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match =
            r.name.toLowerCase().contains(q) ||
            (r.description ?? '').toLowerCase().contains(q);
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
    return AdminListScaffold(
      title:
          widget.titleOverride ??
          adminCountTitle(_roles.length, 'custom role', 'custom roles'),
      searchHint: 'Search roles',
      searchQuery: _searchQuery,
      onSearchChanged: (v) => setState(() => _searchQuery = v),
      schools: _effectiveSchools,
      schoolFilter: _schoolFilter,
      onSchoolFilterChanged: (v) => setState(() => _schoolFilter = v),
      showSchoolFilter:
          widget.showSchoolFilter && _effectiveSchools.length > 1,
      onAddPressed: _showFormDialog,
      listContent:
          filtered.isEmpty
              ? (_roles.isEmpty
                  ? ZEmpty(
                    icon: Icons.badge_outlined,
                    title: 'No roles yet',
                    action: OutlinedButton.icon(
                      onPressed: _showFormDialog,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add role'),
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
                  for (final r in filtered)
                    KeyedSubtree(
                      key: ValueKey(r.id ?? r.name),
                      child: _buildRow(r),
                    ),
                ],
              ),
    );
  }

  void _openRoleEmployees(Role role) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => Scaffold(
              appBar: AppBar(title: Text(role.name)),
              body: RoleEmployeesScreen(
                role: role,
                allRoles: _roles,
                schools: _effectiveSchools,
                onDataChanged: () {
                  _load();
                  widget.onDataChanged?.call();
                },
              ),
            ),
      ),
    );
  }

  /// icon · role name / description · Inactive tag · ⋮ (edit, delete).
  /// Row tap opens the people who hold the role.
  Widget _buildRow(Role role) {
    final schoolName = _effectiveSchools
        .where((s) => s.id == role.schoolId)
        .map((s) => s.name)
        .firstOrNull;

    return AdminPersonRow(
      onTap: () => _openRoleEmployees(role),
      leading: const ZIconBox(Icons.badge_outlined, size: 32),
      name: role.name,
      meta: [
        role.description,
        if (widget.showSchoolFilter && _effectiveSchools.length > 1)
          schoolName,
      ],
      trailing:
          role.isActive ? null : const ZTag('Inactive', tone: ZTone.warn),
      menu: [
        AdminRowMenuItem(
          label: 'Edit',
          icon: Icons.edit_outlined,
          onSelected: () => _showFormDialog(role: role),
        ),
        AdminRowMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onSelected: () => _confirmDelete(role),
        ),
      ],
    );
  }

  // ----------------------------------------------------------------------
  // Dialogs
  // ----------------------------------------------------------------------

  String? _resolveSchoolId({Role? role}) {
    final fromRole = role?.schoolId;
    if (fromRole != null && fromRole.isNotEmpty) return fromRole;
    for (final s in _effectiveSchools) {
      final id = s.id;
      if (id != null && id.isNotEmpty) return id;
    }
    final sessionId = AuthService.currentSchoolId;
    if (sessionId != null && sessionId.isNotEmpty) return sessionId;
    return null;
  }

  void _showFormDialog({Role? role}) {
    final nameController = TextEditingController(text: role?.name ?? '');
    final descriptionController = TextEditingController(
      text: role?.description ?? '',
    );
    String? schoolId = _resolveSchoolId(role: role);
    bool isActive = role?.isActive ?? true;
    bool isSaving = false;
    String? formError;
    final isEdit = role != null;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogCtx) => StatefulBuilder(
            builder:
                (dialogCtx, setStateDialog) => AlertDialog(
                  backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
                  title: Text(
                    isEdit ? 'Edit role' : 'Add role',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: nameController,
                            autofocus: true,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: adminInputDecoration(
                              'Name',
                              required: true,
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: descriptionController,
                            maxLines: 2,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: adminInputDecoration('Description'),
                          ),
                          if (_effectiveSchools.length > 1) ...[
                            const SizedBox(height: 16),
                            DropdownButtonFormField<String?>(
                              value: schoolId,
                              decoration: adminInputDecoration(
                                T.v.org,
                                required: true,
                              ),
                              dropdownColor:
                                  Theme.of(dialogCtx).colorScheme.surface,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              items:
                                  _effectiveSchools
                                      .map(
                                        (s) => DropdownMenuItem<String?>(
                                          value: s.id,
                                          child: Text(s.name),
                                        ),
                                      )
                                      .toList(),
                              onChanged:
                                  (v) => setStateDialog(() => schoolId = v),
                            ),
                          ],
                          if (isEdit) ...[
                            const SizedBox(height: 16),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: isActive,
                              title: Text(
                                'Active',
                                style: TextStyle(
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              onChanged:
                                  (v) => setStateDialog(() => isActive = v),
                            ),
                          ],
                          if (formError != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              formError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 13,
                              ),
                            ),
                          ],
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
                                final name = nameController.text.trim();
                                final description =
                                    descriptionController.text.trim();
                                final effectiveSchoolId =
                                    schoolId ?? _resolveSchoolId(role: role);
                                if (name.isEmpty) {
                                  setStateDialog(
                                    () => formError = 'Name required',
                                  );
                                  return;
                                }
                                if (effectiveSchoolId == null ||
                                    effectiveSchoolId.isEmpty) {
                                  setStateDialog(
                                    () =>
                                        formError =
                                            'Unknown ${T.v.l(T.v.org)}. Sign in again.',
                                  );
                                  return;
                                }
                                setStateDialog(() {
                                  formError = null;
                                  isSaving = true;
                                });
                                try {
                                  if (isEdit) {
                                    final updated = role.copyWith(
                                      name: name,
                                      description:
                                          description.isEmpty
                                              ? null
                                              : description,
                                      schoolId: effectiveSchoolId,
                                      isActive: isActive,
                                    );
                                    await FirebaseService.updateRole(updated);
                                  } else {
                                    await FirebaseService.addRole(
                                      Role(
                                        name: name,
                                        description:
                                            description.isEmpty
                                                ? null
                                                : description,
                                        schoolId: effectiveSchoolId,
                                      ),
                                    );
                                  }
                                  if (!context.mounted) return;
                                  Navigator.pop(dialogCtx);
                                  final msg =
                                      isEdit ? 'Role updated' : 'Role created';
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text(msg)));
                                  await _load();
                                  widget.onDataChanged?.call();
                                } catch (e) {
                                  if (!dialogCtx.mounted) return;
                                  setStateDialog(() {
                                    isSaving = false;
                                    formError = e.toString().replaceFirst(
                                      'Exception: ',
                                      '',
                                    );
                                  });
                                }
                              },
                      child: Text(
                        isSaving ? 'Saving…' : (isEdit ? 'Save' : 'Create'),
                      ),
                    ),
                  ],
                ),
          ),
    );
  }

  void _confirmDelete(Role role) {
    showDialog<void>(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
            title: Text(
              'Delete ${role.name}?',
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
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (role.id == null) {
                    Navigator.pop(dialogCtx);
                    return;
                  }
                  try {
                    final cleared = await FirebaseService.clearRoleAssignments(
                      roleId: role.id!,
                      schoolId: role.schoolId,
                    );
                    await FirebaseService.deleteRole(role.id!);
                    if (!mounted) return;
                    Navigator.pop(dialogCtx);
                    final msg =
                        cleared > 0
                            ? 'Role deleted · $cleared unassigned'
                            : 'Role deleted';
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(msg)));
                    await _load();
                    widget.onDataChanged?.call();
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
