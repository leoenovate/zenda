import 'package:flutter/material.dart';
import '../../models/school.dart';
import '../../models/parent.dart' as app_parent;
import '../../services/firebase_service.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';

/// Screen for `parents/` records, shown to users as [Vocab.contacts].
class ParentsScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;

  const ParentsScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
  });

  @override
  State<ParentsScreen> createState() => _ParentsScreenState();
}

class _ParentsScreenState extends State<ParentsScreen> {
  bool _isLoading = true;
  bool _isSyncing = false;
  List<app_parent.Parent> _parents = [];
  String _searchQuery = '';
  String _schoolFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final parents = await FirebaseService.getParents();
      if (!mounted) return;
      setState(() {
        _parents = parents;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Load failed: $e')),
      );
    }
  }

  Future<void> _syncFromStudents() async {
    setState(() => _isSyncing = true);
    try {
      final created = await FirebaseService.syncParentsFromStudents();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Synced $created'),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  List<app_parent.Parent> get _filtered {
    return _parents.where((p) {
      if (_schoolFilter != 'all' && p.schoolId != _schoolFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = (p.name ?? '').toLowerCase().contains(q) ||
            p.phone.toLowerCase().contains(q) ||
            (p.email ?? '').toLowerCase().contains(q);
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
        ? _parents
        : _parents.where((p) => p.schoolId == _schoolFilter).toList();
    final needsReview = filtered.where(_needsReview).length;

    final v = T.v;
    return AdminListScaffold(
      title: adminCountTitle(scoped.length, v.contact, v.contacts),
      searchHint: 'Search name or phone',
      searchQuery: _searchQuery,
      onSearchChanged: (v) => setState(() => _searchQuery = v),
      schools: widget.schools,
      schoolFilter: _schoolFilter,
      onSchoolFilterChanged: (v) => setState(() => _schoolFilter = v),
      showSchoolFilter: widget.showSchoolFilter && widget.schools.length > 1,
      onAddPressed: () => _showFormDialog(),
      countLine: needsReview == 0
          ? null
          : AdminCountLine([(needsReview, 'need review')]),
      headerExtras: Tooltip(
        message: 'Create ${v.l(v.contacts)} from ${v.l(v.member)} records',
        child: OutlinedButton.icon(
          onPressed: _isSyncing ? null : _syncFromStudents,
          icon: _isSyncing
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.sync_rounded, size: 18),
          label: Text(_isSyncing ? 'Syncing…' : 'Sync'),
        ),
      ),
      listContent: filtered.isEmpty
          ? (_parents.isEmpty
              ? ZEmpty(
                  icon: Icons.contact_phone_outlined,
                  title: 'No ${v.l(v.contacts)} yet',
                  action: OutlinedButton.icon(
                    onPressed: _isSyncing ? null : _syncFromStudents,
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: Text('Sync from ${v.l(v.members)}'),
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
                for (final p in filtered)
                  KeyedSubtree(
                    key: ValueKey(p.id ?? p.phone),
                    child: _buildRow(p),
                  ),
              ],
            ),
    );
  }

  static bool _needsReview(app_parent.Parent p) {
    final name = (p.name ?? '').trim().toLowerCase();
    return p.phone.trim().isEmpty || name.isEmpty || name == 'name';
  }

  /// avatar · name / `relation · N members · PHONE` · status tag · ⋮
  Widget _buildRow(app_parent.Parent p) {
    final v = T.v;
    final name = (p.name ?? '').trim();
    final relation = (p.relationship ?? '').trim();
    final kids = p.studentIds.length;
    final schoolName = widget.schools
        .where((s) => s.id == p.schoolId)
        .map((s) => s.name)
        .firstOrNull;
    final Widget? status = !p.isActive
        ? const ZTag('Inactive', tone: ZTone.warn)
        : _needsReview(p)
            ? const ZTag('Needs review', tone: ZTone.warn)
            : null;

    return AdminPersonRow(
      onTap: () => _showFormDialog(parent: p),
      leading: ZAvatar(name.isEmpty ? '?' : name, size: 32),
      name: name.isEmpty ? 'No name' : name,
      meta: [
        if (relation.isNotEmpty)
          relation[0].toUpperCase() + relation.substring(1),
        '$kids ${v.l(kids == 1 ? v.member : v.members)}',
        if (widget.showSchoolFilter && widget.schools.length > 1) schoolName,
        if (p.phone.isEmpty) 'No phone',
      ],
      code: p.phone,
      trailing: status,
      menu: [
        AdminRowMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onSelected: () => _confirmDelete(p),
        ),
      ],
    );
  }

  Future<void> _showFormDialog({app_parent.Parent? parent}) async {
    final saved = await showParentFormDialog(
      context,
      parent: parent,
      schools: widget.schools,
    );
    if (!saved || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  Future<void> _confirmDelete(app_parent.Parent p) async {
    final deleted = await confirmDeleteParent(context, p);
    if (!deleted || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }
}

/// Add / edit form for a `parents/` record (shown as [Vocab.contact]).
/// Shared by the contacts screen and the People page. Resolves to true once
/// the record was saved.
Future<bool> showParentFormDialog(
  BuildContext context, {
  app_parent.Parent? parent,
  required List<School> schools,
}) async {
    final v = T.v;
    final nameController = TextEditingController(text: parent?.name ?? '');
    final phoneController = TextEditingController(text: parent?.phone ?? '');
    final emailController = TextEditingController(text: parent?.email ?? '');
    String relationship = parent?.relationship ?? 'father';
    String? schoolId = parent?.schoolId;
    if (schoolId == null && schools.length == 1) {
      schoolId = schools.first.id;
    }
    bool isActive = parent?.isActive ?? true;
    bool isSaving = false;
    final isEdit = parent != null;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setStateDialog) => AlertDialog(
          backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
          title: Text(
            isEdit ? 'Edit ${v.l(v.contact)}' : 'Add ${v.l(v.contact)}',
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
                    decoration: adminInputDecoration('Name'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Phone', required: true),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    decoration: adminInputDecoration('Email'),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: relationship,
                    decoration: adminInputDecoration('Relationship'),
                    dropdownColor: Theme.of(dialogCtx).colorScheme.surface,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    items: const [
                      DropdownMenuItem(value: 'father', child: Text('Father')),
                      DropdownMenuItem(value: 'mother', child: Text('Mother')),
                      DropdownMenuItem(value: 'guardian', child: Text('Guardian')),
                    ],
                    onChanged: (v) => setStateDialog(() => relationship = v ?? 'father'),
                  ),
                  const SizedBox(height: 16),
                  if (schools.length > 1) ...[
                    DropdownButtonFormField<String?>(
                      value: schoolId,
                      decoration: adminInputDecoration(v.org),
                      dropdownColor: Theme.of(dialogCtx).colorScheme.surface,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('Unassigned')),
                        ...schools.map((s) =>
                            DropdownMenuItem<String?>(value: s.id, child: Text(s.name))),
                      ],
                      onChanged: (v) => setStateDialog(() => schoolId = v),
                    ),
                    const SizedBox(height: 12),
                  ],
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
                      if (phoneController.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Phone required')),
                        );
                        return;
                      }
                      setStateDialog(() => isSaving = true);
                      try {
                        final updated = app_parent.Parent(
                          id: parent?.id,
                          phone: phoneController.text.trim(),
                          name: nameController.text.trim().isEmpty
                              ? null
                              : nameController.text.trim(),
                          email: emailController.text.trim().isEmpty
                              ? null
                              : emailController.text.trim(),
                          relationship: relationship,
                          studentIds: parent?.studentIds ?? const [],
                          schoolId: schoolId,
                          isActive: isActive,
                          createdAt: parent?.createdAt,
                          lastLogin: parent?.lastLogin,
                        );
                        if (isEdit) {
                          await FirebaseService.updateParent(updated);
                        } else {
                          await FirebaseService.addParent(updated);
                        }
                        if (!dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx, true);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(isEdit ? '${v.contact} updated' : '${v.contact} added'),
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

/// Confirm + delete a `parents/` record. Resolves to true once deleted.
Future<bool> confirmDeleteParent(
  BuildContext context,
  app_parent.Parent p,
) async {
  final v = T.v;
  final deleted = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
      title: Text('Delete ${p.name ?? p.phone}?', style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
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
              await FirebaseService.deleteParent(p.id!);
              if (!dialogCtx.mounted) return;
              Navigator.pop(dialogCtx, true);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${v.contact} deleted')),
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
