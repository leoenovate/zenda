import 'package:flutter/material.dart';

import '../../models/student.dart';
import '../../services/firebase_service.dart';
import '../../theme/zenda_ui.dart';
import '../student_form/steps/fingerprint_step.dart';

/// Opens fingerprint capture for a `students/` record (a "member" on
/// screen) and persists the result to Firestore. Saves automatically as soon
/// as a new fingerprint is captured: Enroll → Scan = 2 taps.
Future<bool> showStudentFingerprintDialog({
  required BuildContext context,
  required Student student,
}) async {
  final formData = <String, dynamic>{
    'fingerprintData': student.fingerprintData,
    'fingerprintTimestamp': student.fingerprintTimestamp,
  };

  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => _StudentFingerprintDialog(
      student: student,
      formData: formData,
    ),
  );
  return saved == true;
}

class _StudentFingerprintDialog extends StatefulWidget {
  final Student student;
  final Map<String, dynamic> formData;

  const _StudentFingerprintDialog({
    required this.student,
    required this.formData,
  });

  @override
  State<_StudentFingerprintDialog> createState() =>
      _StudentFingerprintDialogState();
}

class _StudentFingerprintDialogState extends State<_StudentFingerprintDialog> {
  bool _isSaving = false;

  void _onChanged(String key, dynamic value) {
    setState(() => widget.formData[key] = value);
    // FingerprintStep reports the sample, then its timestamp, then closes
    // its own scanner dialog — save on the next frame, once it has closed.
    if (key == 'fingerprintTimestamp' &&
        widget.formData['fingerprintData'] != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isSaving) _save();
      });
    }
  }

  Future<void> _save() async {
    if (widget.student.id == null) return;
    if (widget.formData['fingerprintData'] == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Capture a fingerprint first')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await FirebaseService.updateStudent(widget.student.id!, {
        'fingerprintData': widget.formData['fingerprintData'],
        'fingerprintTimestamp': widget.formData['fingerprintTimestamp'],
      });
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasFingerprint = widget.formData['fingerprintData'] != null;

    return AlertDialog(
      actionsAlignment: MainAxisAlignment.end,
      title: Row(
        children: [
          const ZIconBox(Icons.fingerprint, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Enroll ${widget.student.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FingerprintStep(
                formData: widget.formData,
                onChanged: _onChanged,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSaving || !hasFingerprint ? null : _save,
          child:
              _isSaving
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                  : const Text('Save'),
        ),
      ],
    );
  }
}
