import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/role.dart';
import '../../models/school.dart';
import '../../models/user.dart' as app_user;
import '../../services/device_enrollment_lookup_service.dart';
import '../../services/firebase_service.dart';
import '../../services/role_constants.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';
import '../../widgets/admin/enrolled_badge.dart';
import '../../widgets/admin/enrollment_participant.dart';
import '../../widgets/admin/person_device_enroll_dialog.dart';
import '../../widgets/admin/role_dropdown.dart';

/// Admin-list screen showing every user with `role == 'admin'` for the
/// current scope (the school admin's `schoolId`, courtesy of
/// `FirebaseService._scoped`).
class AdminsScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;

  const AdminsScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
  });

  @override
  State<AdminsScreen> createState() => _AdminsScreenState();
}

class _AdminsScreenState extends State<AdminsScreen> {
  bool _isLoading = true;
  List<app_user.AppUser> _admins = [];
  List<Role> _roles = [];
  String _searchQuery = '';
  String _schoolFilter = 'all';
  DeviceEnrollmentLookup _enrollments = const DeviceEnrollmentLookup.empty();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        FirebaseService.getUsers(),
        FirebaseService.getRoles(),
      ]);
      if (!mounted) return;
      final users = results[0] as List<app_user.AppUser>;
      setState(() {
        _admins = users.where((u) => AuthRoles.isSchoolAdmin(u.role)).toList();
        _roles = results[1] as List<Role>;
        _isLoading = false;
      });
      // Enrolled / Enroll marks fill in once the device table is read.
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
    } catch (_) {}
  }

  String? _roleLabel(app_user.AppUser u) {
    if (u.roleId == null || u.roleId!.isEmpty) return null;
    for (final r in _roles) {
      if (r.id == u.roleId) return r.name;
    }
    return null;
  }

  List<app_user.AppUser> get _filtered {
    return _admins.where((a) {
      if (_schoolFilter != 'all' && a.schoolId != _schoolFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = (a.name ?? '').toLowerCase().contains(q) ||
            a.email.toLowerCase().contains(q) ||
            (a.phone ?? '').toLowerCase().contains(q);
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
        ? _admins
        : _admins.where((a) => a.schoolId == _schoolFilter).toList();
    final enrollable = filtered.where((a) => a.isActive).toList();
    final enrolled = enrollable
        .where((a) => _enrollments.findEnrollments([a.id]).isNotEmpty)
        .length;
    final v = T.v;
    return AdminListScaffold(
      title: adminCountTitle(scoped.length, v.admin, v.admins),
      searchHint: 'Search name or email',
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
          ? (_admins.isEmpty
              ? ZEmpty(
                  icon: Icons.admin_panel_settings_outlined,
                  title: 'No ${v.l(v.admins)} yet',
                  action: OutlinedButton.icon(
                    onPressed: () => _showFormDialog(),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text('Add ${v.l(v.admin)}'),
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
                for (final a in filtered)
                  KeyedSubtree(
                    key: ValueKey(a.id),
                    child: _buildRow(a),
                  ),
              ],
            ),
    );
  }

  /// avatar · name / `role · email` · Enrolled or Enroll · ⋮
  Widget _buildRow(app_user.AppUser admin) {
    final schoolName = widget.schools
        .where((s) => s.id == admin.schoolId)
        .map((s) => s.name)
        .firstOrNull;
    final displayName =
        admin.name?.isNotEmpty == true ? admin.name! : admin.email;
    final hits = _enrollments.findEnrollments([admin.id]);
    final enrolled = hits.isNotEmpty;

    return AdminPersonRow(
      onTap: () => _showFormDialog(admin: admin),
      name: displayName,
      meta: [
        _roleLabel(admin),
        if (displayName != admin.email) admin.email,
        if (widget.showSchoolFilter && widget.schools.length > 1) schoolName,
      ],
      trailing: admin.isActive
          ? EnrollTrailing(
              enrolled: enrolled,
              enrollments: hits,
              onEnroll: () => _enroll(admin),
            )
          : const ZTag('Inactive', tone: ZTone.warn),
      menu: [
        if (enrolled && admin.isActive)
          AdminRowMenuItem(
            label: 'Enroll again',
            icon: Icons.fingerprint_rounded,
            onSelected: () => _enroll(admin),
          ),
        AdminRowMenuItem(
          label: 'Reset password',
          icon: Icons.lock_reset_rounded,
          onSelected: () => _showResetPasswordDialog(admin),
        ),
        AdminRowMenuItem(
          label: admin.isActive ? 'Deactivate' : 'Reactivate',
          icon: admin.isActive
              ? Icons.block_rounded
              : Icons.check_circle_outline_rounded,
          danger: admin.isActive,
          onSelected: () => _toggleActive(admin),
        ),
      ],
    );
  }

  /// Person-first fingerprint enrollment: Enroll → tap a device (2 taps).
  Future<void> _enroll(app_user.AppUser admin) async {
    final name = admin.name?.isNotEmpty == true ? admin.name! : admin.email;
    if (!admin.isActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name is inactive')),
      );
      return;
    }
    final result = await enrollPersonOnDevice(
      context,
      participant: EnrollmentParticipant.fromAdminUser(admin),
      schoolId: admin.schoolId ?? '',
    );
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$name enrolled')),
    );
    unawaited(_loadEnrollments());
  }

  Future<void> _showFormDialog({app_user.AppUser? admin}) async {
    final saved = await showAdminFormDialog(
      context,
      admin: admin,
      schools: widget.schools,
      roles: _roles,
    );
    if (!saved || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  void _showResetPasswordDialog(app_user.AppUser admin) {
    showResetAdminPasswordDialog(context, admin);
  }

  Future<void> _toggleActive(app_user.AppUser admin) async {
    final changed = await confirmToggleAdminActive(context, admin);
    if (!changed || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }
}

/// Add / edit form for an admin `users/` record (shown as [Vocab.admin]).
/// Shared by the admins screen and the People page. Resolves to true once
/// the record was saved.
Future<bool> showAdminFormDialog(
  BuildContext context, {
  app_user.AppUser? admin,
  required List<School> schools,
  required List<Role> roles,
}) async {
    final v = T.v;
    final nameController = TextEditingController(text: admin?.name ?? '');
    final emailController = TextEditingController(text: admin?.email ?? '');
    final phoneController = TextEditingController(text: admin?.phone ?? '');
    final passwordController = TextEditingController();
    String? schoolId = admin?.schoolId;
    String? selectedRoleId = admin?.roleId;
    bool isActive = admin?.isActive ?? true;
    bool isSaving = false;
    final isEdit = admin != null;

    if (schoolId == null && schools.isNotEmpty) {
      schoolId = schools.first.id;
    }
    // Clear the selection only if the role no longer exists in the
    // loaded list. Don't gate on appliesTo or strict schoolId equality
    // — legacy data may have mismatched schoolId fields.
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
            isEdit ? 'Edit ${v.l(v.admin)}' : 'Add ${v.l(v.admin)}',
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
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration:
                        adminInputDecoration('Name', required: true),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: emailController,
                    enabled: !isEdit,
                    keyboardType: TextInputType.emailAddress,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Email', required: true),
                  ),
                  if (!isEdit) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      decoration: adminInputDecoration(
                        'Password',
                        required: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Phone'),
                  ),
                  if (schools.length > 1) ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String?>(
                      value: schoolId,
                      decoration:
                          adminInputDecoration(v.org, required: true),
                      dropdownColor: Theme.of(dialogCtx).colorScheme.surface,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      items: schools
                          .map((s) => DropdownMenuItem<String?>(
                                value: s.id,
                                child: Text(s.name),
                              ))
                          .toList(),
                      onChanged: (v) => setStateDialog(() {
                        schoolId = v;
                        if (selectedRoleId != null &&
                            !roles.any((r) => r.id == selectedRoleId)) {
                          selectedRoleId = null;
                        }
                      }),
                    ),
                  ],
                  const SizedBox(height: 16),
                  RoleDropdown(
                    roles: roles,
                    kind: AuthRoles.kindAdmin,
                    schoolId: schoolId,
                    selectedRoleId: selectedRoleId,
                    onChanged: (v) => setStateDialog(() => selectedRoleId = v),
                  ),
                  if (isEdit) ...[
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
                      onChanged: (v) => setStateDialog(() => isActive = v),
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
              onPressed: isSaving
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
                            content: Text('Min. 6 characters'),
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
                            role: admin.role ?? AuthRoles.admin,
                            schoolId: schoolId ?? admin.schoolId,
                            phone: phone.isEmpty ? null : phone,
                            roleId: selectedRoleId,
                            isActive: isActive,
                            createdAt: admin.createdAt,
                            lastLogin: admin.lastLogin,
                          );
                          await FirebaseService.updateAdmin(updated);
                        } else {
                          await FirebaseService.addAdmin(
                            email: email,
                            password: password,
                            role: AuthRoles.admin,
                            name: name,
                            schoolId: schoolId,
                            phone: phone.isEmpty ? null : phone,
                            roleId: selectedRoleId,
                          );
                        }
                        if (!dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx, true);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isEdit
                                  ? '${v.admin} updated'
                                  : '${v.admin} created',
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
                isSaving ? 'Saving…' : (isEdit ? 'Save' : 'Create'),
              ),
            ),
          ],
        ),
      ),
    );
    return saved == true;
}

/// Sets a new temporary password for an admin / staff account.
Future<void> showResetAdminPasswordDialog(
  BuildContext context,
  app_user.AppUser admin,
) {
    final passwordController = TextEditingController();
    return showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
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
            decoration: adminInputDecoration(
              'New password',
              required: true,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final password = passwordController.text;
              if (password.length < 6) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Min. 6 characters'),
                  ),
                );
                return;
              }
              try {
                await FirebaseService.resetAdminPassword(admin.id!, password);
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Password reset')),
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error: $e')),
                );
              }
            },
            child: const Text('Reset'),
          ),
        ],
      ),
    );
}

/// Confirm + deactivate / reactivate an admin or staff account. Resolves to
/// true once the change was saved.
Future<bool> confirmToggleAdminActive(
  BuildContext context,
  app_user.AppUser admin,
) async {
    final v = T.v;
    final willDeactivate = admin.isActive;
    final changed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
        title: Text(
          willDeactivate
              ? 'Deactivate ${admin.name ?? admin.email}?'
              : 'Reactivate ${admin.name ?? admin.email}?',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        ),
        content: willDeactivate
            ? Text(
                "They can't sign in.",
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                await FirebaseService.setAdminActive(
                  admin.id!,
                  !willDeactivate,
                );
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx, true);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      willDeactivate
                          ? '${v.admin} deactivated'
                          : '${v.admin} reactivated',
                    ),
                  ),
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error: $e')),
                );
              }
            },
            style: willDeactivate
                ? ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            child: Text(willDeactivate ? 'Deactivate' : 'Reactivate'),
          ),
        ],
      ),
    );
    return changed == true;
}
