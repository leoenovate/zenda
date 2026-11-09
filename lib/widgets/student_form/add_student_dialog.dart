import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../models/student.dart';
import '../../theme/app_colors.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import 'student_form_stepper.dart';
import '../../services/firebase_service.dart';

class AddStudentDialog extends StatelessWidget {
  final Function(Student) onStudentAdded;

  const AddStudentDialog({
    super.key,
    required this.onStudentAdded,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final compact = zIsCompact(context);
    final pad = compact ? 16.0 : 24.0;
    return AlertDialog(
      // Phones: near full-width so each step fits without sideways squeeze.
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 40,
        vertical: compact ? 16 : 24,
      ),
      titlePadding: EdgeInsets.fromLTRB(pad, compact ? 12 : 18, 8, 0),
      title: Row(
        children: [
          Expanded(
            child: Text(
              'Add ${T.v.l(T.v.member)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      contentPadding: EdgeInsets.fromLTRB(pad, 10, pad, compact ? 14 : 18),
      // Tight width (no intrinsic pass into the stepper); the height only has
      // a ceiling, so short steps keep the dialog short.
      content: SizedBox(
        width: math.min(compact ? size.width - 24 : size.width * 0.8, 720),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.82),
          child: StudentFormStepper(
            onSubmit: (studentData) => _submitForm(context, studentData),
          ),
        ),
      ),
    );
  }

  Future<void> _submitForm(BuildContext context, Map<String, dynamic> studentData) async {
    // Capture before the await so we never touch a deactivated dialog context.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final String studentId = await FirebaseService.addStudent(studentData);

      final student = Student(
        id: studentId,
        name: studentData['name'],
        sessionIds: List<String>.from(
          (studentData['sessionIds'] as List?) ?? const <String>[],
        ),
        registrationNumber: studentData['registrationNumber'],
        gender: studentData['gender'],
        birthdate: studentData['birthdate'],
        fatherName: studentData['fatherName'],
        fatherPhone: studentData['fatherPhone'],
        motherName: studentData['motherName'],
        motherPhone: studentData['motherPhone'],
        country: studentData['country'],
        province: studentData['province'],
        district: studentData['district'],
        sector: studentData['sector'],
        cell: studentData['cell'],
        attendanceHistory: [],
      );

      onStudentAdded(student);
      navigator.pop();

      // Default basalt snackbar for success; solid orange (= failed) for errors.
      messenger.showSnackBar(
        SnackBar(content: Text('${T.v.member} added')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Save failed: $e'),
          backgroundColor: AppColors.orangeAction,
        ),
      );
    }
  }
}
