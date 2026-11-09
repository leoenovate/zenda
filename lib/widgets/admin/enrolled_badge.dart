import 'package:flutter/material.dart';

import '../../services/device_enrollment_lookup_service.dart';

/// "✓ Enrolled" in muted text (no colour): the row's trailing mark when a
/// person's fingerprint is on at least one device. Hover / long-press lists
/// every device + slot.
///
/// The data is supplied by [DeviceEnrollmentLookup]; if [enrollments] is
/// empty (and [onFile] is false) the widget renders nothing so callers can
/// pass it unconditionally.
class EnrolledBadge extends StatelessWidget {
  final List<DeviceEnrollmentInfo> enrollments;

  /// Show the mark even without device hits (fingerprint kept on the record).
  final bool onFile;

  const EnrolledBadge({super.key, required this.enrollments, this.onFile = false});

  @override
  Widget build(BuildContext context) {
    if (enrollments.isEmpty && !onFile) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final tooltip =
        enrollments.isEmpty
            ? 'Fingerprint on file'
            : enrollments
                .map((e) => '${e.deviceLabel} · slot ${e.slotId}')
                .join('\n');

    return Tooltip(
      message: tooltip,
      child: Semantics(
        label: 'Enrolled',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_rounded, size: 16, color: color),
              const SizedBox(width: 4),
              Text(
                'Enrolled',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row's one enrollment element: [EnrolledBadge] when enrolled, otherwise
/// an outlined "Enroll" button (tap 1 of the 2-tap enroll flow: Enroll →
/// tap a device). Renders nothing when not enrolled and [onEnroll] is null.
class EnrollTrailing extends StatelessWidget {
  final bool enrolled;
  final List<DeviceEnrollmentInfo> enrollments;
  final VoidCallback? onEnroll;

  const EnrollTrailing({
    super.key,
    required this.enrolled,
    this.enrollments = const [],
    this.onEnroll,
  });

  @override
  Widget build(BuildContext context) {
    if (enrolled) return EnrolledBadge(enrollments: enrollments, onFile: true);
    if (onEnroll == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onEnroll,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: theme.colorScheme.outline),
        textStyle: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
      ),
      child: const Text('Enroll'),
    );
  }
}
