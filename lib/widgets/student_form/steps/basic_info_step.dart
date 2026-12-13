import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/terms.dart';
import '../../../theme/zenda_ui.dart';
import '../../../models/session.dart';
import '../../../services/firebase_service.dart';

class BasicInfoStep extends StatefulWidget {
  final Map<String, dynamic> formData;
  final Function(String, dynamic) onChanged;

  const BasicInfoStep({
    super.key,
    required this.formData,
    required this.onChanged,
  });

  @override
  State<BasicInfoStep> createState() => _BasicInfoStepState();
}

class _BasicInfoStepState extends State<BasicInfoStep> {
  late TextEditingController _nameController;
  late TextEditingController _registrationController;
  late TextEditingController _birthdateController;

  List<Session> _sessions = [];
  bool _loadingSessions = true;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.formData['name']);
    _registrationController = TextEditingController(text: widget.formData['registrationNumber']);
    _birthdateController = TextEditingController(text: widget.formData['birthdate']);
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    try {
      final schoolId = widget.formData['schoolId'] as String?;
      final sessions = await FirebaseService.getSessions(
        schoolId: (schoolId != null && schoolId.isNotEmpty) ? schoolId : null,
      );
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _loadingSessions = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSessions = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _registrationController.dispose();
    _birthdateController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(BasicInfoStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.formData['name'] != _nameController.text) {
      _nameController.text = widget.formData['name'] ?? '';
    }
    if (widget.formData['registrationNumber'] != _registrationController.text) {
      _registrationController.text = widget.formData['registrationNumber'] ?? '';
    }
    if (widget.formData['birthdate'] != _birthdateController.text) {
      _birthdateController.text = widget.formData['birthdate'] ?? '';
    }
  }

  List<String> get _selectedSessionIds {
    final raw = widget.formData['sessionIds'];
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return <String>[];
  }

  void _toggleSession(String id, bool? selected) {
    final current = List<String>.from(_selectedSessionIds);
    if (selected == true) {
      if (!current.contains(id)) current.add(id);
    } else {
      current.remove(id);
    }
    widget.onChanged('sessionIds', current);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: 'Name *',
            prefixIcon: Icon(Icons.person_outline_rounded),
          ),
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          onChanged: (value) => widget.onChanged('name', value),
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            labelText: 'ID number *',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
          controller: _registrationController,
          onChanged: (value) => widget.onChanged('registrationNumber', value),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final gender = DropdownButtonFormField<String>(
              value: widget.formData['gender'],
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Gender *',
                prefixIcon: Icon(Icons.wc_rounded),
              ),
              items: ['M', 'F'].map((String value) {
                return DropdownMenuItem<String>(
                  value: value,
                  child: Text(
                    value == 'M' ? 'Male' : 'Female',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) widget.onChanged('gender', value);
              },
            );
            final birthdate = TextField(
              decoration: const InputDecoration(
                labelText: 'Birthdate',
                hintText: 'YYYY-MM-DD',
                prefixIcon: Icon(Icons.cake_outlined),
              ),
              controller: _birthdateController,
              keyboardType: TextInputType.datetime,
              onChanged: (value) => widget.onChanged('birthdate', value),
            );
            // Two short fields share a line down to small phones.
            if (c.maxWidth < 300) {
              return Column(
                children: [gender, const SizedBox(height: 12), birthdate],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: gender),
                const SizedBox(width: 10),
                Expanded(child: birthdate),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        _buildSessionsPicker(),
      ],
    );
  }

  Widget _buildSessionsPicker() {
    final s = Theme.of(context).colorScheme;
    final selectedCount = _selectedSessionIds.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              T.v.shifts,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: s.onSurface,
              ),
            ),
            if (selectedCount > 0) ...[
              const SizedBox(width: 8),
              ZTag('$selectedCount selected'),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (_loadingSessions)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: LinearProgressIndicator(minHeight: 4, borderRadius: BorderRadius.all(Radius.circular(99))),
          )
        else if (_sessions.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: s.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              'No ${T.v.l(T.v.shifts)} yet',
              style: TextStyle(fontSize: 13, color: zMeta(context)),
            ),
          )
        else
          // One tap per shift; chips wrap so many shifts still fit a phone
          // screen (the old checkbox list grew one 56px row per shift).
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final session in _sessions) _buildSessionChip(session),
            ],
          ),
      ],
    );
  }

  Widget _buildSessionChip(Session session) {
    final selected = _selectedSessionIds.contains(session.id);
    final hasTimes = session.startTime != null && session.endTime != null;
    final s = Theme.of(context).colorScheme;
    return FilterChip(
      key: ValueKey(session.id),
      selected: selected,
      showCheckmark: true,
      label: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: _sessionLabel(session),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (hasTimes)
              TextSpan(
                text: '  ${session.startTime}–${session.endTime}',
                style: AppTheme.mono(
                  fontSize: 12,
                  color: selected
                      ? s.onSecondary.withValues(alpha: 0.75)
                      : zMeta(context),
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onSelected:
          session.id == null ? null : (v) => _toggleSession(session.id!, v),
    );
  }

  String _sessionLabel(Session s) {
    if (s.className != null && s.className!.isNotEmpty) return s.className!;
    if (s.teacherName != null && s.teacherName!.isNotEmpty) return s.teacherName!;
    return '${T.v.shift} ${s.id ?? ''}';
  }
}
