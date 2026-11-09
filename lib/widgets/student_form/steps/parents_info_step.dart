import 'package:flutter/material.dart';

import '../../../theme/terms.dart';

class ParentsInfoStep extends StatefulWidget {
  final Map<String, dynamic> formData;
  final Function(String, dynamic) onChanged;

  const ParentsInfoStep({
    super.key,
    required this.formData,
    required this.onChanged,
  });

  @override
  State<ParentsInfoStep> createState() => _ParentsInfoStepState();
}

class _ParentsInfoStepState extends State<ParentsInfoStep> {
  late TextEditingController _fatherNameController;
  late TextEditingController _fatherPhoneController;
  late TextEditingController _motherNameController;
  late TextEditingController _motherPhoneController;

  @override
  void initState() {
    super.initState();
    _fatherNameController = TextEditingController(text: widget.formData['fatherName']);
    _fatherPhoneController = TextEditingController(text: widget.formData['fatherPhone']);
    _motherNameController = TextEditingController(text: widget.formData['motherName']);
    _motherPhoneController = TextEditingController(text: widget.formData['motherPhone']);
  }

  @override
  void dispose() {
    _fatherNameController.dispose();
    _fatherPhoneController.dispose();
    _motherNameController.dispose();
    _motherPhoneController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ParentsInfoStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.formData['fatherName'] != _fatherNameController.text) {
      _fatherNameController.text = widget.formData['fatherName'] ?? '';
    }
    if (widget.formData['fatherPhone'] != _fatherPhoneController.text) {
      _fatherPhoneController.text = widget.formData['fatherPhone'] ?? '';
    }
    if (widget.formData['motherName'] != _motherNameController.text) {
      _motherNameController.text = widget.formData['motherName'] ?? '';
    }
    if (widget.formData['motherPhone'] != _motherPhoneController.text) {
      _motherPhoneController.text = widget.formData['motherPhone'] ?? '';
    }
  }

  @override
  Widget build(BuildContext context) {
    // Stored as fatherName/fatherPhone and motherName/motherPhone (data keys
    // unchanged); shown as two neutral emergency contacts.
    TextField nameField(TextEditingController controller, String key) =>
        TextField(
          decoration: const InputDecoration(
            labelText: 'Name',
            prefixIcon: Icon(Icons.person_outline_rounded),
          ),
          controller: controller,
          textCapitalization: TextCapitalization.words,
          onChanged: (value) => widget.onChanged(key, value),
        );
    TextField phoneField(TextEditingController controller, String key) =>
        TextField(
          decoration: const InputDecoration(
            labelText: 'Phone',
            prefixIcon: Icon(Icons.phone_outlined),
          ),
          controller: controller,
          keyboardType: TextInputType.phone,
          onChanged: (value) => widget.onChanged(key, value),
        );

    final contact1 = nameField(_fatherNameController, 'fatherName');
    final contact1Phone = phoneField(_fatherPhoneController, 'fatherPhone');
    final contact2 = nameField(_motherNameController, 'motherName');
    final contact2Phone = phoneField(_motherPhoneController, 'motherPhone');

    return LayoutBuilder(
      builder: (context, c) {
        Widget pair(Widget a, Widget b) {
          if (c.maxWidth < 520) {
            return Column(children: [a, const SizedBox(height: 10), b]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ContactHeading(title: '${T.v.contact} 1'),
            pair(contact1, contact1Phone),
            const SizedBox(height: 16),
            _ContactHeading(title: '${T.v.contact} 2'),
            pair(contact2, contact2Phone),
          ],
        );
      },
    );
  }
}

/// "Emergency contact 1"
class _ContactHeading extends StatelessWidget {
  final String title;

  const _ContactHeading({required this.title});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: s.onSurface,
        ),
      ),
    );
  }
}
