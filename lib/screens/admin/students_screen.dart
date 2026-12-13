import 'package:flutter/material.dart';

import '../../models/school.dart';
import '../../models/student.dart';
import '../../services/firebase_service.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/admin_list_scaffold.dart';
import '../../widgets/admin/enrolled_badge.dart';
import '../../widgets/admin/pin_dialog.dart';
import '../../widgets/admin/student_attendance_dialog.dart';
import '../../widgets/admin/student_fingerprint_dialog.dart';
import '../../widgets/student_form/add_student_dialog.dart';
import '../../widgets/student_form/student_form_stepper.dart';

/// Admin-list style screen for managing `students/` records (shown to users
/// as [Vocab.members]). Reuses the existing `AddStudentDialog` and
/// `StudentFormStepper` for create/edit, plus an inline attendance viewer.
class StudentsScreen extends StatefulWidget {
  final List<School> schools;
  final VoidCallback? onDataChanged;
  final bool showSchoolFilter;

  const StudentsScreen({
    super.key,
    required this.schools,
    this.onDataChanged,
    this.showSchoolFilter = true,
  });

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  bool _isLoading = true;
  List<Student> _students = [];
  String _searchQuery = '';
  String _schoolFilter = 'all';
  String _genderFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final students = await FirebaseService.getStudents();
      if (!mounted) return;
      setState(() {
        _students = students;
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

  List<Student> get _filtered {
    return _students.where((s) {
      if (_genderFilter != 'all' && (s.gender ?? '') != _genderFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = s.name.toLowerCase().contains(q) ||
            (s.registrationNumber ?? '').toLowerCase().contains(q) ||
            (s.fatherPhone ?? '').toLowerCase().contains(q) ||
            (s.motherPhone ?? '').toLowerCase().contains(q);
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
    final enrolled = filtered.where((s) => s.fingerprintData != null).length;
    final v = T.v;
    const genders = ['all', 'F', 'M'];
    return AdminListScaffold(
      title: adminCountTitle(_students.length, v.member, v.members),
      searchHint: 'Search name, ID or phone',
      searchQuery: _searchQuery,
      onSearchChanged: (v) => setState(() => _searchQuery = v),
      schools: widget.schools,
      schoolFilter: _schoolFilter,
      onSchoolFilterChanged: (v) => setState(() => _schoolFilter = v),
      showSchoolFilter: widget.showSchoolFilter && widget.schools.length > 1,
      chips: _students.isEmpty
          ? null
          : ZFilterChips(
              labels: const ['Everyone', 'Female', 'Male'],
              selected: genders.indexOf(_genderFilter).clamp(0, 2),
              onSelected: (i) => setState(() => _genderFilter = genders[i]),
            ),
      countLine: filtered.isEmpty
          ? null
          : AdminCountLine([
              (enrolled, 'enrolled'),
              (enrolled == filtered.length
                  ? null
                  : filtered.length - enrolled, 'to enroll'),
            ]),
      onAddPressed: _addStudent,
      listContent: filtered.isEmpty
          ? (_students.isEmpty
              ? ZEmpty(
                  icon: Icons.groups_outlined,
                  title: 'No ${v.l(v.members)} yet',
                  action: OutlinedButton.icon(
                    onPressed: _addStudent,
                    icon: const Icon(Icons.add, size: 18),
                    label: Text('Add ${v.l(v.member)}'),
                  ),
                )
              : ZEmpty(
                  icon: Icons.search_off_rounded,
                  title: 'No matches',
                  action: OutlinedButton(
                    onPressed: () => setState(() {
                      _searchQuery = '';
                      _genderFilter = 'all';
                    }),
                    child: const Text('Clear filters'),
                  ),
                ))
          : ZListCard(
              children: [
                for (final s in filtered)
                  KeyedSubtree(
                    key: ValueKey(s.id ?? s.name),
                    child: _buildRow(s),
                  ),
              ],
            ),
    );
  }

  /// avatar · name / `N shifts · REG-NO` · Enrolled or Enroll · ⋮
  Widget _buildRow(Student student) {
    final v = T.v;
    final sessions = student.sessionIds.length;
    final enrolled = student.fingerprintData != null;
    final hasId = (student.registrationNumber ?? '').trim().isNotEmpty;

    return AdminPersonRow(
      onTap: () => _editStudent(student),
      name: student.name,
      meta: [
        if (sessions > 0) '$sessions ${v.l(sessions == 1 ? v.shift : v.shifts)}',
        if (student.hasPin) 'PIN',
      ],
      code: student.registrationNumber,
      trailing: EnrollTrailing(
        enrolled: enrolled,
        onEnroll: () => _enroll(student),
      ),
      menu: [
        AdminRowMenuItem(
          label: 'Attendance',
          icon: Icons.event_note_outlined,
          onSelected: () => _viewAttendance(student),
        ),
        if (enrolled)
          AdminRowMenuItem(
            label: 'Enroll again',
            icon: Icons.fingerprint_rounded,
            onSelected: () => _enroll(student),
          ),
        AdminRowMenuItem(
          label: 'Sign-in PIN',
          icon: Icons.pin_outlined,
          enabled: student.id != null && hasId,
          tooltip: hasId ? null : 'Add an ID first',
          onSelected: () async {
            final changed = await showSetPinDialog(
              context,
              kind: 'student',
              personId: student.id!,
              name: student.name,
              hasPin: student.hasPin,
            );
            if (changed != null && mounted) _load();
          },
        ),
        AdminRowMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onSelected: () => _confirmDelete(student),
        ),
      ],
    );
  }

  Future<void> _addStudent() async {
    final added = await showAddStudentDialog(context);
    if (!added || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  Future<void> _editStudent(Student student) async {
    final saved = await showEditStudentDialog(context, student);
    if (!saved || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  Future<void> _confirmDelete(Student student) async {
    final deleted = await confirmDeleteStudent(context, student);
    if (!deleted || !mounted) return;
    await _load();
    widget.onDataChanged?.call();
  }

  /// Fingerprint capture on the connected sensor: Enroll → Scan (2 taps,
  /// saved automatically once captured).
  Future<void> _enroll(Student student) async {
    final saved = await showStudentFingerprintDialog(
      context: context,
      student: student,
    );
    if (!saved || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Fingerprint saved')),
    );
    await _load();
    widget.onDataChanged?.call();
  }

  void _viewAttendance(Student student) {
    showStudentAttendanceDialog(context, student);
  }
}

/// Opens the existing add-[Vocab.member] stepper. Resolves to true when a
/// record was created.
Future<bool> showAddStudentDialog(BuildContext context) async {
  var added = false;
  await showDialog<void>(
    context: context,
    builder: (_) => AddStudentDialog(onStudentAdded: (_) => added = true),
  );
  return added;
}

/// Edit form for a `students/` record (shown as [Vocab.member]). Shared by
/// the members screen and the People page. Resolves to true once saved.
Future<bool> showEditStudentDialog(
  BuildContext context,
  Student student,
) async {
    final v = T.v;
    final formData = <String, dynamic>{
      'name': student.name,
      'registrationNumber': student.registrationNumber ?? '',
      'gender': student.gender ?? 'M',
      'birthdate': student.birthdate ?? '',
      'sessionIds': student.sessionIds,
      'fatherName': student.fatherName ?? '',
      'fatherPhone': student.fatherPhone ?? '',
      'motherName': student.motherName ?? '',
      'motherPhone': student.motherPhone ?? '',
      'country': student.country ?? '',
      'province': student.province ?? '',
      'district': student.district ?? '',
      'sector': student.sector ?? '',
      'cell': student.cell ?? '',
      'fingerprintData': student.fingerprintData,
      'fingerprintTimestamp': student.fingerprintTimestamp,
    };

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(
                'Edit ${v.l(v.member)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Close',
              onPressed: () => Navigator.pop(dialogCtx),
            ),
          ],
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.8,
          height: MediaQuery.of(context).size.height * 0.8,
          child: StudentFormStepper(
            initialData: formData,
            onSubmit: (studentData) async {
              try {
                await FirebaseService.updateStudent(student.id!, {
                  'name': studentData['name'],
                  'sessionIds': List<String>.from(
                    (studentData['sessionIds'] as List?) ?? const <String>[],
                  ),
                  'registrationNumber': studentData['registrationNumber'],
                  'gender': studentData['gender'],
                  'birthdate': studentData['birthdate'],
                  'fatherName': studentData['fatherName'],
                  'fatherPhone': studentData['fatherPhone'],
                  'motherName': studentData['motherName'],
                  'motherPhone': studentData['motherPhone'],
                  'country': studentData['country'],
                  'province': studentData['province'],
                  'district': studentData['district'],
                  'sector': studentData['sector'],
                  'cell': studentData['cell'],
                  'fingerprintData': studentData['fingerprintData'],
                  'fingerprintTimestamp':
                      studentData['fingerprintTimestamp'],
                });
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx, true);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${v.member} updated')),
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error: $e')),
                );
              }
            },
          ),
        ),
      ),
    );
    return saved == true;
}

/// Confirm + delete a `students/` record. Resolves to true once deleted.
Future<bool> confirmDeleteStudent(BuildContext context, Student student) async {
    final v = T.v;
    final deleted = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Delete ${student.name}?'),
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
              try {
                if (student.id == null) {
                  throw Exception('${v.member} ID not found');
                }
                await FirebaseService.deleteStudent(student.id!);
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx, true);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${v.member} deleted')),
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
