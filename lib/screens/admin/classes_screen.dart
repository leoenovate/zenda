import 'package:flutter/material.dart';
import '../../widgets/z_loading.dart';
import '../../models/school.dart';
import '../../models/class_group.dart';
import '../../models/teacher.dart';
import '../../services/firebase_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';

class ClassesScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;

  const ClassesScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
  });

  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> {
  bool _isLoading = true;
  List<ClassGroup> _classes = [];
  List<Teacher> _teachers = [];
  String _searchQuery = '';
  String _schoolFilter = 'all';

  /// 'all' | 'noLead' | 'noOrg' (view-only filter chips).
  String _issueFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        FirebaseService.getClasses(),
        FirebaseService.getTeachers(),
      ]);
      if (!mounted) return;
      setState(() {
        _classes = results[0] as List<ClassGroup>;
        _teachers = results[1] as List<Teacher>;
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

  // Vocabulary shortcuts (lower-case, for running text).
  String get _group => T.v.l(T.v.group);
  String get _groups => T.v.l(T.v.groups);

  String _membersN(int n) => T.v.l(n == 1 ? T.v.member : T.v.members);

  /// "Grade" only reads right for schools; other organisations get "Code".
  bool get _isSchool => T.v.type == OrgType.school;
  String get _gradeLabel => _isSchool ? 'Grade' : 'Code';

  List<ClassGroup> get _filtered {
    return _classes.where((c) {
      if (_schoolFilter != 'all' && c.schoolId != _schoolFilter) return false;
      if (_issueFilter == 'noLead' && _teacherNameFor(c).isNotEmpty) return false;
      if (_issueFilter == 'noOrg' && _schoolFor(c) != null) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = c.name.toLowerCase().contains(q) ||
            (c.grade ?? '').toLowerCase().contains(q) ||
            (c.level ?? '').toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  School? _schoolFor(ClassGroup c) {
    for (final s in widget.schools) {
      if (s.id == c.schoolId) return s;
    }
    return null;
  }

  String _teacherNameFor(ClassGroup c) {
    final stored = (c.teacherName ?? '').trim();
    if (stored.isNotEmpty) return stored;
    if (c.teacherId == null) return '';
    return _teachers
        .firstWhere(
          (t) => t.id == c.teacherId,
          orElse: () => const Teacher(name: '', schoolId: ''),
        )
        .name
        .trim();
  }

  /// Filter chips for what needs fixing (only shown when something does):
  /// "All 12 · No supervisor 2 · No site 1". Replaces the old stat tiles.
  Widget? _buildIssueChips() {
    final inOrg = _classes
        .where((c) => _schoolFilter == 'all' || c.schoolId == _schoolFilter)
        .toList();
    final noLead = inOrg.where((c) => _teacherNameFor(c).isEmpty).length;
    final noOrg = inOrg.where((c) => _schoolFor(c) == null).length;
    final keys = <String>[
      'all',
      if (noLead > 0 || _issueFilter == 'noLead') 'noLead',
      if (noOrg > 0 || _issueFilter == 'noOrg') 'noOrg',
    ];
    if (keys.length == 1) return null;
    final labels = [
      for (final k in keys)
        switch (k) {
          'noLead' => 'No ${T.v.l(T.v.lead)}',
          'noOrg' => 'No ${T.v.l(T.v.org)}',
          _ => 'All',
        },
    ];
    final counts = [
      for (final k in keys)
        switch (k) {
          'noLead' => noLead,
          'noOrg' => noOrg,
          _ => inOrg.length,
        },
    ];
    return ZFilterChips(
      labels: labels,
      counts: counts,
      selected: keys.indexOf(_issueFilter).clamp(0, keys.length - 1),
      onSelected: (i) => setState(() => _issueFilter = keys[i]),
    );
  }

  /// Empty states teach the next step: add one, or widen the filter.
  Widget _buildEmpty() {
    if (_classes.isEmpty) {
      return ZEmpty(
        icon: Icons.groups_outlined,
        title: 'No $_groups yet',
        action: ElevatedButton.icon(
          onPressed: () => _showFormDialog(),
          icon: const Icon(Icons.add, size: 18),
          label: Text('Add $_group'),
        ),
      );
    }
    final canWiden = _issueFilter != 'all' || _schoolFilter != 'all';
    return ZEmpty(
      icon: Icons.search_off_rounded,
      title: 'No match',
      action: canWiden
          ? OutlinedButton(
              onPressed: () => setState(() {
                _issueFilter = 'all';
                _schoolFilter = 'all';
              }),
              child: const Text('Show all'),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const ZLoading();
    }

    final filtered = _filtered;
    final chips = _buildIssueChips();
    return AdminListScaffold(
      title: T.v.groups,
      subtitle: '',
      searchHint: 'Search',
      searchQuery: _searchQuery,
      onSearchChanged: (v) => setState(() => _searchQuery = v),
      schools: widget.schools,
      schoolFilter: _schoolFilter,
      onSchoolFilterChanged: (v) => setState(() => _schoolFilter = v),
      showSchoolFilter: widget.showSchoolFilter && widget.schools.length > 1,
      addButtonLabel: 'Add $_group',
      onAddPressed: () => _showFormDialog(),
      listContent: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chips != null) ...[chips, const SizedBox(height: 12)],
          if (filtered.isEmpty)
            _buildEmpty()
          else
            ZListCard(
              children: [
                for (final c in filtered)
                  KeyedSubtree(
                    key: ValueKey(c.id ?? c.name),
                    child: _buildRow(c),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Team row: name / "Lead · 12 members" / "[org ·] level · CODE",
  /// one trailing tag when something is off, one overflow menu.
  Widget _buildRow(ClassGroup c) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final warn = ZToneColors.of(context, ZTone.warn).fg;
    final school = _schoolFor(c);
    final showSchool = widget.showSchoolFilter && widget.schools.length > 1;
    final teacherName = _teacherNameFor(c);
    final grade = (c.grade ?? '').trim();
    final level = (c.level ?? '').trim();
    final count = c.studentIds.length;

    final line1 = Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 13, color: s.onSurfaceVariant),
        children: [
          if (teacherName.isNotEmpty)
            TextSpan(text: teacherName)
          else
            TextSpan(
              text: 'No ${T.v.l(T.v.lead)}',
              style: TextStyle(color: warn, fontWeight: FontWeight.w600),
            ),
          const TextSpan(text: '  ·  '),
          if (count == 0)
            TextSpan(text: 'No ${T.v.l(T.v.members)}')
          else ...[
            TextSpan(
              text: '$count',
              style: AppTheme.mono(fontSize: 12.5, color: s.onSurface),
            ),
            TextSpan(text: ' ${_membersN(count)}'),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final parts = <InlineSpan>[
      if (showSchool && school != null) TextSpan(text: school.name),
      if (level.isNotEmpty) TextSpan(text: level),
      if (grade.isNotEmpty)
        TextSpan(text: grade, style: AppTheme.mono(fontSize: 12, color: meta)),
    ];

    // Only exceptions get a tag (single hue): no org = warn, inactive = grey.
    final Widget? tag = school == null
        ? ZTag('No ${T.v.l(T.v.org)}', tone: ZTone.warn)
        : (!c.isActive ? const ZTag('Inactive') : null);

    // Whole row opens the edit form (1 click); Delete sits in the menu.
    return InkWell(
      onTap: () => _showFormDialog(group: c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            const ZIconBox(Icons.groups_rounded, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: c.isActive ? s.onSurface : s.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 3),
                  line1,
                  if (parts.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 12.5, color: meta),
                        children: [
                          for (var i = 0; i < parts.length; i++) ...[
                            if (i > 0) const TextSpan(text: '  ·  '),
                            parts[i],
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (tag != null) ...[const SizedBox(width: 8), tag],
            _rowMenu(c),
          ],
        ),
      ),
    );
  }

  /// One overflow menu per row (Edit / Delete).
  Widget _rowMenu(ClassGroup c) {
    final s = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_vert_rounded, color: s.onSurfaceVariant),
      onSelected: (v) {
        if (v == 'edit') {
          _showFormDialog(group: c);
        } else if (v == 'delete') {
          _confirmDelete(c);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'edit',
          child: Row(
            children: [
              Icon(Icons.edit_outlined, size: 18, color: s.onSurfaceVariant),
              const SizedBox(width: 12),
              const Text('Edit'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline_rounded, size: 18, color: s.error),
              const SizedBox(width: 12),
              Text('Delete', style: TextStyle(color: s.error)),
            ],
          ),
        ),
      ],
    );
  }

  void _showFormDialog({ClassGroup? group}) {
    final nameController = TextEditingController(text: group?.name ?? '');
    final gradeController = TextEditingController(text: group?.grade ?? '');
    final levelController = TextEditingController(text: group?.level ?? '');
    String? schoolId = group?.schoolId;
    String? teacherId = group?.teacherId;
    bool isActive = group?.isActive ?? true;
    bool isSaving = false;
    final isEdit = group != null;

    if (schoolId == null && widget.schools.isNotEmpty) {
      schoolId = widget.schools.first.id;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setStateDialog) {
          final teachersForSchool = _teachers.where((t) => t.schoolId == schoolId).toList();

          return AlertDialog(
            backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
            title: Text(
              isEdit ? 'Edit $_group' : 'Add $_group',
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
                    const SizedBox(height: 14),
                    if (widget.schools.length > 1) ...[
                      DropdownButtonFormField<String?>(
                        value: schoolId,
                        decoration: adminInputDecoration(T.v.org, required: true),
                        dropdownColor: Theme.of(dialogCtx).colorScheme.surface,
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                        items: widget.schools
                            .map((s) => DropdownMenuItem<String?>(
                                  value: s.id,
                                  child: Text(s.name),
                                ))
                            .toList(),
                        onChanged: (v) => setStateDialog(() {
                          schoolId = v;
                          teacherId = null;
                        }),
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextField(
                      controller: gradeController,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      decoration: adminInputDecoration(_gradeLabel),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: levelController,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      decoration: adminInputDecoration('Level'),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String?>(
                      value: teachersForSchool.any((t) => t.id == teacherId)
                          ? teacherId
                          : null,
                      decoration: adminInputDecoration(T.v.lead),
                      dropdownColor: Theme.of(dialogCtx).colorScheme.surface,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('Unassigned')),
                        ...teachersForSchool.map((t) => DropdownMenuItem<String?>(
                              value: t.id,
                              child: Text(t.name),
                            )),
                      ],
                      onChanged: (v) => setStateDialog(() => teacherId = v),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: isActive,
                      activeThumbColor: Theme.of(context).colorScheme.primary,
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
                            SnackBar(content: Text('Name and ${T.v.l(T.v.org)} required')),
                          );
                          return;
                        }
                        setStateDialog(() => isSaving = true);
                        try {
                          final teacher = teacherId == null
                              ? null
                              : _teachers.firstWhere(
                                  (t) => t.id == teacherId,
                                  orElse: () => const Teacher(name: '', schoolId: ''),
                                );
                          final updated = ClassGroup(
                            id: group?.id,
                            name: nameController.text.trim(),
                            schoolId: schoolId!,
                            grade: gradeController.text.trim().isEmpty
                                ? null
                                : gradeController.text.trim(),
                            level: levelController.text.trim().isEmpty
                                ? null
                                : levelController.text.trim(),
                            teacherId: teacherId,
                            teacherName:
                                (teacher != null && teacher.name.isNotEmpty) ? teacher.name : null,
                            studentIds: group?.studentIds ?? const [],
                            isActive: isActive,
                            createdAt: group?.createdAt,
                          );
                          if (isEdit) {
                            await FirebaseService.updateClass(updated);
                          } else {
                            await FirebaseService.addClass(updated);
                          }
                          if (!mounted) return;
                          Navigator.pop(dialogCtx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(isEdit ? '${T.v.group} updated' : '${T.v.group} added'),
                            ),
                          );
                          await _load();
                          widget.onDataChanged?.call();
                        } catch (e) {
                          setStateDialog(() => isSaving = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: $e')),
                          );
                        }
                      },
                child: Text(isSaving ? 'Saving…' : (isEdit ? 'Save' : 'Add')),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDelete(ClassGroup c) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Theme.of(dialogCtx).colorScheme.surface,
        title: Text('Delete ${c.name}?', style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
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
                await FirebaseService.deleteClass(c.id!);
                if (!mounted) return;
                Navigator.pop(dialogCtx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${T.v.group} deleted')),
                );
                await _load();
                widget.onDataChanged?.call();
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error: $e')),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
              foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
