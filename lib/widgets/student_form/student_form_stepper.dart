import 'package:flutter/material.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import 'steps/basic_info_step.dart';
import 'steps/parents_info_step.dart';
import 'steps/address_info_step.dart';
import 'steps/fingerprint_step.dart';

class StudentFormStepper extends StatefulWidget {
  final Function(Map<String, dynamic>) onSubmit;
  final Map<String, dynamic>? initialData;

  const StudentFormStepper({
    super.key,
    required this.onSubmit,
    this.initialData,
  });

  @override
  State<StudentFormStepper> createState() => _StudentFormStepperState();
}

class _StudentFormStepperState extends State<StudentFormStepper> {
  int _currentStep = 0;
  late final Map<String, dynamic> _formData;

  @override
  void initState() {
    super.initState();
    _formData = {
      'name': '',
      'registrationNumber': '',
      'gender': 'M',
      'birthdate': '',
      'sessionIds': <String>[],
      'fatherName': '',
      'fatherPhone': '',
      'motherName': '',
      'motherPhone': '',
      'country': '',
      'province': '',
      'district': '',
      'sector': '',
      'cell': '',
      'fingerprintData': null,
    };

    // If initial data is provided, update the form data
    if (widget.initialData != null) {
      _formData.addAll(widget.initialData!);
    }
  }

  void _updateFormData(String key, dynamic value) {
    setState(() {
      _formData[key] = value;
    });
  }

  bool get _fingerprintCaptured => _formData['fingerprintData'] != null;

  List<_FormStep> _buildSteps() {
    return [
      _FormStep(
        label: 'Basic info',
        title: 'Basic',
        accent: 'details',
        content: BasicInfoStep(
          formData: _formData,
          onChanged: _updateFormData,
        ),
        complete: _currentStep > 0,
      ),
      _FormStep(
        label: T.v.contacts,
        title: 'Their',
        accent: T.v.l(T.v.contacts),
        content: ParentsInfoStep(
          formData: _formData,
          onChanged: _updateFormData,
        ),
        complete: _currentStep > 1,
      ),
      _FormStep(
        label: 'Address',
        title: 'Home',
        accent: 'address',
        content: AddressInfoStep(
          formData: _formData,
          onChanged: _updateFormData,
        ),
        complete: _currentStep > 2,
      ),
      _FormStep(
        label: 'Fingerprint',
        title: 'Fingerprint',
        accent: 'scan',
        content: FingerprintStep(
          formData: _formData,
          onChanged: _updateFormData,
        ),
        complete: _fingerprintCaptured,
      ),
    ];
  }

  void _onContinue(int stepCount) {
    if (_currentStep < stepCount - 1) {
      setState(() {
        _currentStep++;
      });
    } else {
      widget.onSubmit(_formData);
    }
  }

  void _onCancel() {
    if (_currentStep > 0) {
      setState(() {
        _currentStep--;
      });
    }
  }

  /// Step pills are tappable: jump straight to any step (Back/Next stay).
  void _goTo(int index) {
    if (index == _currentStep) return;
    setState(() => _currentStep = index);
  }

  /// Editing an existing record can be saved from any step.
  bool get _isEditing => widget.initialData != null;

  @override
  Widget build(BuildContext context) {
    final steps = _buildSteps();
    final step = steps[_currentStep];
    final s = Theme.of(context).colorScheme;

    final compact = zIsCompact(context);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepPills(steps: steps, current: _currentStep, onTap: _goTo),
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            // Plain sentence-case title (no italic accent word).
            Text(
              '${step.title} ${step.accent}',
              style: TextStyle(
                fontSize: compact ? 18 : 20,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                color: s.onSurface,
              ),
            ),
            if (_currentStep == steps.length - 1)
              _fingerprintCaptured
                  ? const ZTag('Captured', tone: ZTone.good)
                  : const ZTag('Not captured'),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );

    // Keep every step mounted (like the Material Stepper did) so field and
    // scan state survive Back/Next; only the current one is visible.
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          Visibility(
            visible: i == _currentStep,
            maintainState: true,
            child: steps[i].content,
          ),
      ],
    );

    final isLast = _currentStep == steps.length - 1;
    // Edit mode: a Save button on every step (1 tap after changing a field)
    // instead of Next → Next → Next → Submit.
    final showSave = _isEditing && !isLast;
    final controls = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          if (_currentStep > 0) ...[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _onCancel,
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Back'),
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (showSave) ...[
            Expanded(
              child: FilledButton(
                onPressed: () => widget.onSubmit(_formData),
                child: const Text('Save'),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: ElevatedButton.icon(
              onPressed: () => _onContinue(steps.length),
              icon: Icon(
                isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
                size: 18,
              ),
              label: Text(isLast ? (_isEditing ? 'Save' : 'Submit') : 'Next'),
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [header, body, controls],
          );
        }
        // A fixed-height parent keeps the controls pinned to the bottom; a
        // height ceiling (Add dialog) lets short steps shrink the dialog.
        final fixedHeight = constraints.minHeight >= constraints.maxHeight;
        return Column(
          mainAxisSize: fixedHeight ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Flexible(
              fit: fixedHeight ? FlexFit.tight : FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: body,
              ),
            ),
            Divider(height: 1, color: s.outlineVariant),
            controls,
          ],
        );
      },
    );
  }
}

class _FormStep {
  final String label;
  final String title;
  final String accent;
  final Widget content;
  final bool complete;

  const _FormStep({
    required this.label,
    required this.title,
    required this.accent,
    required this.content,
    required this.complete,
  });
}

/// Pill step indicator: active = orange, complete = ink with a check,
/// upcoming = paper with hairline. On phones only the active pill shows its
/// label so the row never wraps or squashes.
class _StepPills extends StatelessWidget {
  final List<_FormStep> steps;
  final int current;
  final ValueChanged<int> onTap;

  const _StepPills({
    required this.steps,
    required this.current,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final compact = zIsCompact(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0)
              Container(
                width: compact ? 14 : 20,
                height: 1.5,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: i <= current ? s.secondary : s.outlineVariant,
              ),
            _pill(context, s, i, compact),
          ],
        ],
      ),
    );
  }

  Widget _pill(BuildContext context, ColorScheme s, int i, bool compact) {
    final active = i == current;
    final done = !active && steps[i].complete;
    final Color bg = active ? s.primary : (done ? s.secondary : s.surface);
    final Color fg = active ? s.onPrimary : (done ? s.onSecondary : s.onSurfaceVariant);
    final showLabel = active || !compact;

    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: 34,
      padding: EdgeInsets.only(left: 4, right: showLabel ? 12 : 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: active ? s.primary : (done ? s.secondary : s.outlineVariant)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active || done ? fg.withValues(alpha: 0.18) : s.surfaceContainer,
            ),
            child: done
                ? Icon(Icons.check_rounded, size: 15, color: fg)
                : Text(
                    '${i + 1}',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg),
                  ),
          ),
          if (showLabel) ...[
            const SizedBox(width: 8),
            Text(
              steps[i].label,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg),
            ),
          ],
        ],
      ),
    );

    return Tooltip(
      message: steps[i].label,
      child: InkWell(
        onTap: active ? null : () => onTap(i),
        customBorder: const StadiumBorder(),
        child: pill,
      ),
    );
  }
}
