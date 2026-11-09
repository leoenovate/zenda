import 'package:flutter/material.dart';
import '../../widgets/z_loading.dart';

import '../../models/device.dart';
import '../../models/device_enrollment.dart';
import '../../models/school.dart';
import '../../models/teacher.dart';
import '../../models/user.dart' as app_user;
import '../../models/worker.dart';
import '../../services/firebase_service.dart';
import '../../services/zenda_device_api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/admin/enrollment_participant.dart';

/// Screen for managing fingerprint slots on a single device.
///
/// Reads the canonical enrolled-users list from the
/// `device_enrollments` Firestore collection (school-scoped via
/// `FirebaseService._scopedSchool`) and uses the api-v2 server only
/// as a MQTT relay for enroll / delete / clear commands. Persistence
/// is done in Firestore as soon as the device confirms an enroll, so
/// the list survives api-v2 server restarts and never collapses around
/// whatever the device firmware happens to have most-recently echoed
/// back via `/status`.
class DeviceEnrollmentsScreen extends StatefulWidget {
  final Device device;
  final School? school;
  final List<Teacher> teachers;
  final List<Worker> workers;

  /// Admin / staff accounts (users collection). Merged with teachers and
  /// workers into one enrollable people list.
  final List<app_user.AppUser> users;
  final bool embedded;

  const DeviceEnrollmentsScreen({
    super.key,
    required this.device,
    required this.school,
    this.teachers = const [],
    this.workers = const [],
    this.users = const [],
    this.embedded = false,
  });

  /// Opens the enroll dialog for [device] directly (no enrollments screen in
  /// between). Used by the Enroll button on device cards: 2 taps total.
  /// Returns the new enrollment, or null if cancelled.
  static Future<DeviceEnrollment?> showEnrollDialog(
    BuildContext context, {
    required Device device,
    School? school,
    List<Teacher> teachers = const [],
    List<Worker> workers = const [],
    List<app_user.AppUser> users = const [],
  }) async {
    List<DeviceEnrollment> existing = const [];
    try {
      // Exact list from the server: it decides which slot is free.
      existing = await FirebaseService.getDeviceEnrollments(
        deviceId: device.deviceId,
        fresh: true,
      );
    } catch (_) {}
    if (!context.mounted) return null;
    final name = (device.deviceName ?? '').trim();
    return showDialog<DeviceEnrollment>(
      context: context,
      barrierDismissible: false,
      builder:
          (_) => _EnrollDialog(
            deviceId: device.deviceId,
            deviceLabel: name.isEmpty ? device.deviceId : name,
            schoolId: device.schoolId ?? school?.id ?? '',
            usedSlots: existing.map((e) => e.slotId).toSet(),
            maxSlot: _DeviceEnrollmentsScreenState._maxSlot,
            people: EnrollmentParticipant.everyone(
              teachers: teachers,
              workers: workers,
              users: users,
            ),
            enrolledCardIds: existing.map((e) => e.cardId).whereType<String>().toSet(),
          ),
    );
  }

  @override
  State<DeviceEnrollmentsScreen> createState() =>
      _DeviceEnrollmentsScreenState();
}

class _DeviceEnrollmentsScreenState extends State<DeviceEnrollmentsScreen> {
  static const int _maxSlot = 200;

  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isEnrolling = false;
  String? _error;
  List<DeviceEnrollment> _enrollments = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _schoolId =>
      widget.device.schoolId ?? widget.school?.id ?? '';

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final enrollments = await FirebaseService.getDeviceEnrollments(
        deviceId: widget.device.deviceId,
      );
      if (!mounted) return;
      setState(() {
        _enrollments = enrollments;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  /// Re-reads enrollments from Firestore. Synchronous and fast — no
  /// device round-trip is needed because Firestore is the system of
  /// record (we wrote there as soon as the device confirmed each enroll).
  Future<void> _refresh() async {
    if (_isRefreshing || _isEnrolling) return;
    setState(() => _isRefreshing = true);
    try {
      await _load();
      if (!mounted) return;
      _showSnackBar('Updated');
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Refresh failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  Future<void> _confirmAndDelete(DeviceEnrollment enrollment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => _ConfirmDangerDialog(
            icon: Icons.delete_outline,
            title: 'Remove ${enrollment.name}?',
            message: 'Frees slot #${enrollment.slotId}.',
            confirmLabel: 'Remove',
          ),
    );
    if (confirmed != true || !mounted) return;

    try {
      // Best-effort MQTT delete. We always remove the Firestore record
      // even if the device is offline — the local DB is the source of
      // truth, and the device will pick up the change on the next
      // clear / re-enroll cycle.
      try {
        await ZendaDeviceApiService.postDelete(
          deviceId: widget.device.deviceId,
          id: enrollment.slotId,
        );
      } catch (_) {}
      await FirebaseService.deleteDeviceEnrollment(
        deviceId: widget.device.deviceId,
        slotId: enrollment.slotId,
      );
      if (!mounted) return;
      _showSnackBar('${enrollment.name} removed');
      await _load();
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Failed to delete: $e', isError: true);
    }
  }

  Future<void> _confirmAndClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => _ConfirmDangerDialog(
            icon: Icons.delete_sweep_outlined,
            title: 'Clear $_deviceLabel?',
            message: "This can't be undone.",
            confirmLabel: 'Clear all',
          ),
    );
    if (confirmed != true || !mounted) return;

    try {
      try {
        await ZendaDeviceApiService.postClear(
          deviceId: widget.device.deviceId,
        );
      } catch (_) {}
      await FirebaseService.clearDeviceEnrollments(widget.device.deviceId);
      if (!mounted) return;
      _showSnackBar('All cleared');
      await _load();
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Failed to clear: $e', isError: true);
    }
  }

  Future<void> _openEnrollDialog() async {
    final schoolId = _schoolId;
    setState(() => _isEnrolling = true);
    // The list on screen may come from the cache; pick the slot from the
    // server's exact list so nobody else's fingerprint is overwritten.
    var current = _enrollments;
    try {
      current = await FirebaseService.getDeviceEnrollments(
        deviceId: widget.device.deviceId,
        fresh: true,
      );
    } catch (_) {}
    if (!mounted) return;
    final usedSlots = current.map((e) => e.slotId).toSet();
    final result = await showDialog<DeviceEnrollment>(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => _EnrollDialog(
            deviceId: widget.device.deviceId,
            deviceLabel: _deviceLabel,
            schoolId: schoolId,
            usedSlots: usedSlots,
            maxSlot: _maxSlot,
            people: EnrollmentParticipant.everyone(
              teachers: widget.teachers,
              workers: widget.workers,
              users: widget.users,
            ),
            enrolledCardIds: _enrollments.map((e) => e.cardId).whereType<String>().toSet(),
          ),
    );
    if (!mounted) return;
    setState(() => _isEnrolling = false);
    if (result != null) {
      // The dialog already wrote the record to Firestore as soon as
      // the device confirmed enrollment, so the next list refresh is
      // just a re-read.
      await _load();
    }
  }

  String get _deviceLabel {
    final name = (widget.device.deviceName ?? '').trim();
    return name.isEmpty ? widget.device.deviceId : name;
  }

  void _showSnackBar(String message, {bool isError = false}) {
    // Failure = solid orange (red is for destructive actions only).
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.orangeAction : null,
      ),
    );
  }

  Widget _buildContent(ColorScheme colorScheme) {
    final compact = zIsCompact(context);
    return RefreshIndicator(
      onRefresh: _isEnrolling ? () async {} : _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          compact ? 14 : 20,
          compact ? 14 : 20,
          compact ? 14 : 20,
          88,
        ),
        children: [
          ZPageHeader(
            title: 'Fingerprints',
            actions: _buildHeaderActions(colorScheme),
          ),
          const SizedBox(height: 12),
          _buildHeaderCard(colorScheme),
          const SizedBox(height: 12),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: ZLoading(),
            )
          else if (_error != null)
            _buildErrorCard(colorScheme)
          else if (_enrollments.isEmpty)
            _buildEmptyState(colorScheme)
          else
            _buildUsersList(colorScheme),
        ],
      ),
    );
  }

  Widget _buildEnrollFab() {
    return FloatingActionButton.extended(
      onPressed: _isLoading || _isEnrolling ? null : _openEnrollDialog,
      icon: const Icon(Icons.person_add_alt_1),
      label: const Text('Enroll'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (widget.embedded) {
      return Stack(
        fit: StackFit.expand,
        children: [
          _buildContent(colorScheme),
          Positioned(right: 16, bottom: 16, child: _buildEnrollFab()),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _deviceLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More actions',
            onSelected: (value) {
              if (value == 'clear') _confirmAndClear();
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'clear',
                    child: ListTile(
                      leading: Icon(Icons.delete_sweep_outlined),
                      title: Text('Clear all'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                ],
          ),
        ],
      ),
      floatingActionButton: _buildEnrollFab(),
      body: _buildContent(colorScheme),
    );
  }

  List<Widget> _buildHeaderActions(ColorScheme colorScheme) {
    return [
      OutlinedButton.icon(
        onPressed: _isRefreshing || _isEnrolling ? null : _refresh,
        icon:
            _isRefreshing
                ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : const Icon(Icons.sync, size: 18),
        label: const Text('Refresh'),
      ),
      if (widget.embedded)
        OutlinedButton.icon(
          onPressed: _isEnrolling ? null : _confirmAndClear,
          style: OutlinedButton.styleFrom(
            foregroundColor: colorScheme.error,
            side: BorderSide(color: colorScheme.error, width: 1.2),
          ),
          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
          label: const Text('Clear all'),
        ),
    ];
  }

  Widget _buildHeaderCard(ColorScheme colorScheme) {
    final school = widget.school?.name ?? 'your ${T.v.l(T.v.org)}';
    final used = _enrollments.length;
    final free = (_maxSlot - used).clamp(0, _maxSlot);
    final next = DeviceEnrollmentFlow.firstFreeSlot(
      _enrollments.map((e) => e.slotId).toSet(),
      maxSlot: _maxSlot,
    );
    final ratio = _maxSlot == 0 ? 0.0 : used / _maxSlot;
    final full = free == 0;

    return ZCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const ZIconBox(Icons.fingerprint, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _deviceLabel,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: widget.device.deviceId,
                            style: AppTheme.mono(
                              fontSize: 12.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          TextSpan(
                            text: ' · $school',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ZTag(
                full ? 'Full' : 'Ready',
                tone: full ? ZTone.bad : ZTone.good,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$used',
                  style: AppTheme.mono(
                    fontSize: 22,
                    color: colorScheme.onSurface,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                TextSpan(
                  text: ' / $_maxSlot used',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: zMeta(context),
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 10),
          ZProgress(ratio, ink: true),
          const SizedBox(height: 8),
          Text(
            next == null
                ? 'No free slots'
                : '$free free · next #$next',
            style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(ColorScheme colorScheme) {
    final t = ZToneColors.of(context, ZTone.bad);
    return ZCard(
      color: t.bg,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: t.fg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _error ?? 'Unknown error',
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.fg, fontSize: 13.5),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _load,
            style: TextButton.styleFrom(foregroundColor: t.fg),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme) {
    return ZEmpty(
      icon: Icons.fingerprint_outlined,
      title: 'No fingerprints yet',
      action: ElevatedButton.icon(
        onPressed: _isEnrolling ? null : _openEnrollDialog,
        icon: const Icon(Icons.person_add_alt_1, size: 18),
        label: const Text('Enroll'),
      ),
    );
  }

  Widget _buildUsersList(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ZSectionTitle(
          'Enrolled ${T.v.l(T.v.people)}',
          count: _enrollments.length,
        ),
        ZListCard(
          children: [
            for (final e in _enrollments) _buildUserRow(e, colorScheme),
          ],
        ),
      ],
    );
  }

  Widget _buildUserRow(DeviceEnrollment enrollment, ColorScheme colorScheme) {
    final name = enrollment.name.isEmpty ? 'Unknown' : enrollment.name;
    final phone = (enrollment.phone ?? '').trim();
    final meta = [
      if (enrollment.cardId.isNotEmpty) enrollment.cardId,
      if (phone.isNotEmpty) phone,
    ].join(' · ');

    return Padding(
      key: ValueKey('enrolled-${enrollment.slotId}'),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '#${enrollment.slotId.toString().padLeft(3, '0')}',
              style: AppTheme.mono(fontSize: 13, color: colorScheme.onSurface)
                  .copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  SelectableText(
                    meta,
                    maxLines: 1,
                    style: AppTheme.mono(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          ZRowAction(
            icon: Icons.delete_outline,
            tooltip: 'Delete enrollment',
            danger: true,
            onPressed: () => _confirmAndDelete(enrollment),
          ),
        ],
      ),
    );
  }
}

/// Confirmation dialog for destructive slot actions. Pops `true` on
/// confirm and `false` on Cancel.
class _ConfirmDangerDialog extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String confirmLabel;

  const _ConfirmDangerDialog({
    required this.icon,
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: ZIconBox(icon, size: 48),
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: colorScheme.onSurface,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}

/// Device-first enroll dialog.
///
/// One searchable list of everyone in the organisation (no Teachers /
/// Workers tabs). Tapping a person starts the enrollment immediately, so
/// enrolling from the Devices page is two taps: "Enroll" → person.
/// Cancel stays available during the scan (it just closes the dialog and
/// stops polling).
class _EnrollDialog extends StatefulWidget {
  final String deviceId;
  final String deviceLabel;
  final String schoolId;
  final Set<int> usedSlots;
  final int maxSlot;
  final List<EnrollmentParticipant> people;
  final Set<String> enrolledCardIds;

  const _EnrollDialog({
    required this.deviceId,
    required this.deviceLabel,
    required this.schoolId,
    required this.usedSlots,
    required this.maxSlot,
    required this.people,
    required this.enrolledCardIds,
  });

  @override
  State<_EnrollDialog> createState() => _EnrollDialogState();
}

class _EnrollDialogState extends State<_EnrollDialog> {
  final _searchController = TextEditingController();

  EnrollmentParticipant? _active;
  String _search = '';
  bool _isSubmitting = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int? _firstFreeSlot() => DeviceEnrollmentFlow.firstFreeSlot(
    widget.usedSlots,
    maxSlot: widget.maxSlot,
  );

  bool _isEnrolled(EnrollmentParticipant p) =>
      p.cardId.isNotEmpty && widget.enrolledCardIds.contains(p.cardId);

  /// Not-yet-enrolled people first, then already enrolled; search filters
  /// by name, kind, id or phone.
  List<EnrollmentParticipant> get _visiblePeople {
    final q = _search.trim().toLowerCase();
    final list = widget.people.where((p) {
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.kindLabel.toLowerCase().contains(q) ||
          p.cardId.toLowerCase().contains(q) ||
          p.phone.toLowerCase().contains(q) ||
          p.subtitle.toLowerCase().contains(q);
    }).toList();
    list.sort((a, b) {
      final ea = _isEnrolled(a) ? 1 : 0;
      final eb = _isEnrolled(b) ? 1 : 0;
      if (ea != eb) return ea - eb;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  void _fail(String message) {
    setState(() {
      _isSubmitting = false;
      _statusIsError = true;
      _statusMessage = message;
    });
  }

  Future<void> _start(EnrollmentParticipant participant) async {
    if (_isSubmitting) return;
    final slot = _firstFreeSlot();
    setState(() => _active = participant);
    if (slot == null) {
      _fail('No free slots.');
      return;
    }
    if (participant.cardId.isEmpty) {
      _fail('${participant.name} has no ID.');
      return;
    }
    if (widget.schoolId.isEmpty) {
      _fail('Device has no ${T.v.l(T.v.org)}.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusIsError = false;
      _statusMessage = 'Enrolling ${participant.name} · slot #$slot…';
    });

    try {
      final enrollment = await DeviceEnrollmentFlow.submitEnrollment(
        deviceId: widget.deviceId,
        schoolId: widget.schoolId,
        slot: slot,
        participant: participant,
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
    final slot = _firstFreeSlot();
    final people = _visiblePeople;
    final notEnrolled = widget.people.where((p) => !_isEnrolled(p)).length;

    return AlertDialog(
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
                  'Enroll',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  widget.deviceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (slot != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Slot #$slot',
                style: AppTheme.mono(fontSize: 11.5, color: colorScheme.onSurface)
                    .copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _searchController,
                enabled: !_isSubmitting,
                autofocus: !zIsCompact(context),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '$notEnrolled not enrolled · ${widget.people.length - notEnrolled} enrolled',
                    style: AppTheme.mono(fontSize: 12, color: zMeta(context)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                height: 300,
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child:
                    people.isEmpty
                        ? Center(
                          child: Text(
                            widget.people.isEmpty
                                ? 'No ${T.v.l(T.v.people)} yet'
                                : 'No matches',
                            style: TextStyle(color: colorScheme.onSurfaceVariant),
                          ),
                        )
                        : ListView.separated(
                          padding: EdgeInsets.zero,
                          itemCount: people.length,
                          separatorBuilder:
                              (_, __) => Divider(height: 1, color: colorScheme.outlineVariant),
                          itemBuilder: (_, i) => _buildPersonRow(people[i], colorScheme),
                        ),
              ),
              if (slot == null) ...[
                const SizedBox(height: 10),
                _buildNote(
                  'No free slots.',
                  ZTone.bad,
                  Icons.error_outline,
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                _buildNote(
                  _statusMessage!,
                  _statusIsError ? ZTone.bad : ZTone.info,
                  _statusIsError ? Icons.error_outline : Icons.info_outline,
                  busy: _isSubmitting,
                ),
              ],
            ],
          ),
        ),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      actions: [
        TextButton(
          // Always available: closing stops polling (isMounted → false).
          onPressed: () => Navigator.pop(context, null),
          child: Text(_isSubmitting ? 'Cancel scan' : 'Close'),
        ),
      ],
    );
  }

  Widget _buildPersonRow(EnrollmentParticipant p, ColorScheme colorScheme) {
    final enrolled = _isEnrolled(p);
    final active = _active?.key == p.key;
    final busyHere = active && _isSubmitting;
    return Material(
      key: ValueKey('participant-${p.key}'),
      color: active ? colorScheme.primaryContainer.withValues(alpha: 0.5) : Colors.transparent,
      child: InkWell(
        onTap: _isSubmitting ? null : () => _start(p),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          child: Row(
            children: [
              ZAvatar(p.name, size: 34),
              const SizedBox(width: 12),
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
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    // One meta line: role · CODE (mono).
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: p.roleOrKind),
                          if (p.cardId.isNotEmpty) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: p.cardId,
                              style: AppTheme.mono(fontSize: 11.5, color: zMeta(context)),
                            ),
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: zMeta(context)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (busyHere)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colorScheme.primary),
                )
              else if (enrolled)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_rounded, size: 16, color: colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                      'Enrolled',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                )
              else
                OutlinedButton(
                  onPressed: _isSubmitting ? null : () => _start(p),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    side: BorderSide(color: colorScheme.outlineVariant),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  child: const Text('Enroll'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNote(String text, ZTone tone, IconData icon, {bool busy = false}) {
    final t = ZToneColors.of(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(12)),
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
              style: TextStyle(
                // Readable on every tone (white on solid orange for errors).
                color: tone == ZTone.bad ? t.fg : Theme.of(context).colorScheme.onSurface,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
