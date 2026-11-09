import 'package:flutter/material.dart';

import '../../models/device.dart';
import '../../models/device_enrollment.dart';
import '../../services/device_heartbeat_service.dart';
import '../../services/firebase_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import 'enrollment_participant.dart';

/// Person-first enrollment in two taps: the person is pre-selected (row
/// "Enroll" = tap 1) and tapping a device starts the scan (tap 2). When the
/// organisation has exactly one active device the scan starts straight away.
Future<DeviceEnrollment?> showPersonDeviceEnrollDialog({
  required BuildContext context,
  required EnrollmentParticipant participant,
  required List<Device> devices,
  required String schoolId,
  required Map<String, Set<int>> usedSlotsByDevice,
}) {
  return showDialog<DeviceEnrollment>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _PersonDeviceEnrollDialog(
      participant: participant,
      devices: devices,
      schoolId: schoolId,
      usedSlotsByDevice: usedSlotsByDevice,
    ),
  );
}

/// Loads the devices and their used slots, then opens
/// [showPersonDeviceEnrollDialog]. For screens that don't already hold the
/// device list (Supervisors, Workers, Managers…).
Future<DeviceEnrollment?> enrollPersonOnDevice(
  BuildContext context, {
  required EnrollmentParticipant participant,
  required String schoolId,
}) async {
  var devices = const <Device>[];
  final used = <String, Set<int>>{};
  try {
    final results = await Future.wait([
      FirebaseService.getDevices(),
      // Exact list from the server: it decides which slot is free.
      FirebaseService.getDeviceEnrollments(fresh: true),
    ]);
    devices = results[0] as List<Device>;
    for (final e in results[1] as List<DeviceEnrollment>) {
      used.putIfAbsent(e.deviceId, () => {}).add(e.slotId);
    }
  } catch (_) {
    // Open the dialog anyway; it explains that no device is available.
  }
  if (!context.mounted) return null;
  return showPersonDeviceEnrollDialog(
    context: context,
    participant: participant,
    devices: devices,
    schoolId: schoolId,
    usedSlotsByDevice: used,
  );
}

class _PersonDeviceEnrollDialog extends StatefulWidget {
  final EnrollmentParticipant participant;
  final List<Device> devices;
  final String schoolId;
  final Map<String, Set<int>> usedSlotsByDevice;

  const _PersonDeviceEnrollDialog({
    required this.participant,
    required this.devices,
    required this.schoolId,
    required this.usedSlotsByDevice,
  });

  @override
  State<_PersonDeviceEnrollDialog> createState() =>
      _PersonDeviceEnrollDialogState();
}

class _PersonDeviceEnrollDialogState extends State<_PersonDeviceEnrollDialog> {
  Device? _activeDevice;
  bool _isSubmitting = false;
  String? _statusMessage;
  bool _statusIsError = false;

  /// Heartbeats for the device rows (the one scanner-status rule). Null
  /// until loaded; rows show no status meanwhile.
  Map<String, DeviceHeartbeat>? _heartbeats;

  /// Active devices of the person's organisation (devices not yet linked to
  /// one are kept so they still show up).
  List<Device> get _devices => widget.devices
      .where(
        (d) =>
            d.isActive &&
            (widget.schoolId.isEmpty ||
                (d.schoolId ?? '').isEmpty ||
                d.schoolId == widget.schoolId),
      )
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    final devices = _devices;
    if (devices.isNotEmpty) {
      DeviceHeartbeatService.fetchHeartbeatsSafe(devices).then((hb) {
        if (mounted) setState(() => _heartbeats = hb);
      });
    }
    if (devices.length == 1) {
      // Only one device: skip the pick and start right away (1 tap total).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(devices.first);
      });
    }
  }

  String _deviceLabel(Device device) {
    final name = device.deviceName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return device.deviceId;
  }

  Set<int> _usedSlotsFor(Device device) =>
      widget.usedSlotsByDevice[device.deviceId] ?? const {};

  int? _firstFreeSlot(Device device) =>
      DeviceEnrollmentFlow.firstFreeSlot(_usedSlotsFor(device));

  void _fail(String message) {
    setState(() {
      _isSubmitting = false;
      _statusIsError = true;
      _statusMessage = message;
    });
  }

  Future<void> _start(Device device) async {
    if (_isSubmitting) return;
    setState(() => _activeDevice = device);
    final slot = _firstFreeSlot(device);
    if (slot == null) {
      _fail('No free slots.');
      return;
    }
    if (widget.participant.cardId.isEmpty) {
      _fail('${widget.participant.name} has no ID.');
      return;
    }
    final schoolId =
        widget.schoolId.isNotEmpty ? widget.schoolId : (device.schoolId ?? '');
    if (schoolId.isEmpty) {
      _fail('Device has no ${T.v.l(T.v.org)}.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusIsError = false;
      _statusMessage =
          'Starting on ${_deviceLabel(device)} · slot #$slot…';
    });

    try {
      final enrollment = await DeviceEnrollmentFlow.submitEnrollment(
        deviceId: device.deviceId,
        schoolId: schoolId,
        slot: slot,
        participant: widget.participant,
        onStatus: (msg) {
          if (mounted) setState(() => _statusMessage = msg);
        },
        isMounted: () => mounted,
      );
      if (!mounted) return;
      if (enrollment == null) {
        _fail('Not confirmed. Finish the scan, then refresh.');
        return;
      }
      Navigator.pop(context, enrollment);
    } catch (e) {
      if (!mounted) return;
      _fail('Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final devices = _devices;
    final single = devices.length == 1;

    return AlertDialog(
      actionsAlignment: MainAxisAlignment.end,
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      title: Row(
        children: [
          const ZIconBox(Icons.fingerprint, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Enroll fingerprint',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: colorScheme.onSurface,
                  ),
                ),
                if (single)
                  Text(
                    _deviceLabel(devices.first),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPerson(context),
                const SizedBox(height: 12),
                if (devices.isEmpty)
                  _note(
                    context,
                    ZTone.bad,
                    Icons.error_outline_rounded,
                    'No active devices.',
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < devices.length; i++) ...[
                          if (i > 0)
                            Divider(height: 1, color: colorScheme.outlineVariant),
                          _buildDeviceRow(context, devices[i]),
                        ],
                      ],
                    ),
                  ),
                if (_statusMessage != null) ...[
                  const SizedBox(height: 10),
                  _note(
                    context,
                    _statusIsError ? ZTone.bad : ZTone.neutral,
                    _statusIsError
                        ? Icons.error_outline_rounded
                        : Icons.info_outline_rounded,
                    _statusMessage!,
                    busy: _isSubmitting,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        // Always enabled: closing stops polling (isMounted → false).
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: Text(_isSubmitting ? 'Stop' : 'Cancel'),
        ),
      ],
    );
  }

  Widget _buildPerson(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final p = widget.participant;
    // EnrollmentParticipant.subtitle starts with a fixed kind word
    // ("Teacher", "Worker"…); show the organisation's vocabulary instead.
    final detail = [
      p.kindLabel,
      ...p.subtitle.split(' · ').skip(1),
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          ZAvatar(p.name, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                    fontSize: 14.5,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(p.icon, size: 18, color: zMeta(context)),
        ],
      ),
    );
  }

  Widget _buildDeviceRow(BuildContext context, Device device) {
    final colorScheme = Theme.of(context).colorScheme;
    final isActive = identical(_activeDevice, device);
    final full = _firstFreeSlot(device) == null;
    final used = _usedSlotsFor(device).length;
    final free = (DeviceEnrollmentFlow.defaultMaxSlot - used).clamp(
      0,
      DeviceEnrollmentFlow.defaultMaxSlot,
    );
    final place = (device.location ?? '').trim();
    final hb = _heartbeats;
    // Status from the heartbeat only (never `device.status` alone).
    final status =
        hb == null ? null : DeviceHeartbeatService.effectiveStatus(device, hb);
    final seen = hb == null ? null : DeviceHeartbeatService.lastSeen(device, hb);
    final offline = status != null && status != 'active';
    final meta = zMeta(context);

    final Widget trailing;
    if (isActive && _isSubmitting) {
      trailing = SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: colorScheme.primary,
        ),
      );
    } else if (full) {
      trailing = const ZTag('Full', tone: ZTone.warn);
    } else if (offline) {
      trailing = status == 'maintenance'
          ? const ZTag('Maintenance', tone: ZTone.warn)
          : const ZTag('Offline', tone: ZTone.bad);
    } else {
      trailing = Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: meta,
      );
    }

    final metaSpans = <InlineSpan>[
      if (place.isNotEmpty) TextSpan(text: '$place · '),
      TextSpan(text: '$free', style: AppTheme.mono(fontSize: 12, color: meta)),
      const TextSpan(text: ' free'),
      if (offline && seen != null) ...[
        const TextSpan(text: ' · seen '),
        TextSpan(
          text: _seenLabel(seen),
          style: AppTheme.mono(fontSize: 12, color: meta),
        ),
      ],
    ];

    return Material(
      color: isActive ? colorScheme.surfaceContainer : Colors.transparent,
      child: InkWell(
        onTap: _isSubmitting ? null : () => _start(device),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              ZIconBox(
                Icons.router_outlined,
                tone: isActive ? ZTone.ink : ZTone.neutral,
                size: 32,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _deviceLabel(device),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text.rich(
                      TextSpan(children: metaSpans),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  /// "21:14" today, "9 Nov" earlier.
  static String _seenLabel(DateTime seen) {
    final now = DateTime.now();
    final sameDay =
        seen.year == now.year && seen.month == now.month && seen.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    if (sameDay) return '${two(seen.hour)}:${two(seen.minute)}';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${seen.day} ${months[seen.month - 1]}';
  }

  Widget _note(
    BuildContext context,
    ZTone tone,
    IconData icon,
    String text, {
    bool busy = false,
  }) {
    final t = ZToneColors.of(context, tone);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          if (busy)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: t.fg),
            )
          else
            Icon(icon, size: 18, color: t.fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: t.fg, fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
