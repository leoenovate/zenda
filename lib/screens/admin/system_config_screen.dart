import 'package:flutter/material.dart';
import '../../widgets/z_loading.dart';
import '../../models/school.dart';
import '../../models/system_config.dart';
import '../../services/firebase_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../utils/responsive_builder.dart';

class SystemConfigScreen extends StatefulWidget {
  const SystemConfigScreen({super.key});

  @override
  State<SystemConfigScreen> createState() => _SystemConfigScreenState();
}

class _SystemConfigScreenState extends State<SystemConfigScreen> {
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isBackfilling = false;
  SystemConfig _config = const SystemConfig();
  List<School> _schools = const [];
  String? _backfillSchoolId;

  /// Vocabulary preset being edited (an `OrgType.name`); saved into
  /// `settings.organizationType` with the rest of the config.
  String _orgType = OrgType.general.name;

  final _versionController = TextEditingController();
  final _defaultCountryController = TextEditingController();
  final _supportEmailController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _versionController.dispose();
    _defaultCountryController.dispose();
    _supportEmailController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        FirebaseService.getSystemConfig(),
        FirebaseService.getSchools(),
      ]);
      final config = results[0] as SystemConfig;
      final schools = results[1] as List<School>;
      if (!mounted) return;
      setState(() {
        _config = config;
        _schools = schools;
        _backfillSchoolId =
            schools.isNotEmpty ? schools.first.id : null;
        _versionController.text = config.version;
        _defaultCountryController.text = config.defaultCountry ?? '';
        _supportEmailController.text = config.supportEmail ?? '';
        _orgType = T.parse(config.organizationType).name;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading config: $e')),
      );
    }
  }

  Future<void> _runBackfill() async {
    final schoolId = _backfillSchoolId;
    if (schoolId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Select ${T.v.l(T.v.org)}')),
      );
      return;
    }
    setState(() => _isBackfilling = true);
    try {
      final updated =
          await FirebaseService.backfillStudentSchoolIds(schoolId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '$updated ${T.v.l(updated == 1 ? T.v.member : T.v.members)} assigned'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _isBackfilling = false);
    }
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    try {
      final updated = _config.copyWith(
        version: _versionController.text.trim().isEmpty
            ? _config.version
            : _versionController.text.trim(),
        defaultCountry: _defaultCountryController.text.trim().isEmpty
            ? null
            : _defaultCountryController.text.trim(),
        supportEmail: _supportEmailController.text.trim().isEmpty
            ? null
            : _supportEmailController.text.trim(),
        organizationType: _orgType,
      );
      await FirebaseService.setSystemConfig(updated);
      if (!mounted) return;
      // Switch the whole app's vocabulary right away.
      T.instance.set(T.parse(updated.organizationType));
      setState(() {
        _config = updated;
        _isSaving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  int get _featuresOn => [
        _config.fingerprintEnabled,
        _config.messagingEnabled,
        _config.multiSchoolEnabled,
      ].where((v) => v).length;

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const ZLoading();
    }

    final s = Theme.of(context).colorScheme;
    final padding = context.isMobile
        ? const EdgeInsets.all(14)
        : const EdgeInsets.all(20);
    final orgLower = T.v.l(T.v.org);

    return SingleChildScrollView(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ZPageHeader(
            title: 'System settings',
            actions: [_saveButton()],
          ),
          const SizedBox(height: 6),
          _buildSavedLine(context),
          const SizedBox(height: 14),
          _buildSection(
            title: 'Maintenance',
            children: [
              _settingRow(
                icon: Icons.build_outlined,
                tone: ZTone.neutral,
                title: 'Maintenance mode',
                value: _config.maintenanceMode,
                onChanged: (v) => setState(() {
                  _config = _config.copyWith(maintenanceMode: v);
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSection(
            title: 'Features',
            trailing: Text(
              '$_featuresOn/3',
              style: AppTheme.mono(fontSize: 13, color: zMeta(context)),
            ),
            children: [
              _settingRow(
                icon: Icons.fingerprint,
                tone: ZTone.neutral,
                title: 'Fingerprint scanning',
                value: _config.fingerprintEnabled,
                onChanged: (v) => setState(() {
                  _config = _config.copyWith(fingerprintEnabled: v);
                }),
              ),
              Divider(height: 1, color: s.outlineVariant),
              _settingRow(
                icon: Icons.chat_bubble_outline,
                tone: ZTone.neutral,
                title: '${T.v.contact} messaging',
                value: _config.messagingEnabled,
                onChanged: (v) => setState(() {
                  _config = _config.copyWith(messagingEnabled: v);
                }),
              ),
              Divider(height: 1, color: s.outlineVariant),
              _settingRow(
                icon: Icons.layers_outlined,
                tone: ZTone.neutral,
                title: 'Multi-$orgLower mode',
                value: _config.multiSchoolEnabled,
                onChanged: (v) => setState(() {
                  _config = _config.copyWith(multiSchoolEnabled: v);
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSection(
            title: 'Settings',
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: LayoutBuilder(builder: (context, c) {
                  final twoCol = c.maxWidth >= 560;
                  final fieldW =
                      twoCol ? (c.maxWidth - 14) / 2 : c.maxWidth;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      SizedBox(
                        width: c.maxWidth,
                        child: _buildOrgTypeField(context),
                      ),
                      SizedBox(
                        width: fieldW,
                        child: _buildTextField('Version', _versionController,
                            mono: true),
                      ),
                      SizedBox(
                        width: fieldW,
                        child: _buildTextField(
                            'Default country', _defaultCountryController),
                      ),
                      SizedBox(
                        width: fieldW,
                        child: _buildTextField(
                            'Support email', _supportEmailController,
                            keyboardType: TextInputType.emailAddress),
                      ),
                    ],
                  );
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSection(
            title: 'Unlinked ${T.v.l(T.v.members)}',
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(builder: (context, c) {
                      final dropdown = DropdownButtonFormField<String?>(
                        initialValue: _backfillSchoolId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assign to',
                        ),
                        dropdownColor: s.surface,
                        style: TextStyle(color: s.onSurface, fontSize: 14.5),
                        items: _schools
                            .map((sc) => DropdownMenuItem<String?>(
                                  value: sc.id,
                                  child: Text(sc.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _backfillSchoolId = v),
                      );
                      final button = FilledButton.icon(
                        onPressed: _isBackfilling ? null : _runBackfill,
                        icon: _isBackfilling
                            ? SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: s.onSecondary,
                                ),
                              )
                            : const Icon(Icons.upgrade, size: 18),
                        label: Text(_isBackfilling ? 'Assigning…' : 'Assign'),
                      );
                      if (c.maxWidth < 480) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            dropdown,
                            const SizedBox(height: 14),
                            button,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: dropdown),
                          const SizedBox(width: 14),
                          button,
                        ],
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: _saveButton()),
        ],
      ),
    );
  }

  Widget _saveButton() {
    final s = Theme.of(context).colorScheme;
    return ElevatedButton.icon(
      onPressed: _isSaving ? null : _save,
      icon: _isSaving
          ? SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: s.onPrimary,
              ),
            )
          : const Icon(Icons.check_rounded, size: 18),
      label: Text(_isSaving ? 'Saving…' : 'Save'),
    );
  }

  /// "Saved 9 Nov · 14:02" — when the config was last written.
  Widget _buildSavedLine(BuildContext context) {
    final updated = _config.updatedAt;
    String two(int v) => v.toString().padLeft(2, '0');
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final label = updated == null
        ? 'Never saved'
        : 'Saved ${updated.day} ${months[updated.month - 1]} · ${two(updated.hour)}:${two(updated.minute)}';
    return Text(label, style: AppTheme.mono(fontSize: 12, color: zMeta(context)));
  }

  Widget _settingRow({
    required IconData icon,
    required ZTone tone,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final s = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            ZIconBox(icon, tone: tone, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: s.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }

  /// "Organisation type" picker: one dropdown over every vocabulary preset,
  /// with a one-line preview of the words it uses. Saved with "Save changes".
  Widget _buildOrgTypeField(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final preview = Vocab.forType(T.parse(_orgType));
    final words = [
      preview.orgs,
      preview.members,
      preview.groups,
      preview.shifts,
    ].join(' · ');
    return DropdownButtonFormField<String>(
      initialValue: _orgType,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Organisation type',
        prefixIcon: const Icon(Icons.badge_outlined, size: 18),
        helperText: words,
        helperMaxLines: 1,
      ),
      dropdownColor: s.surface,
      style: TextStyle(color: s.onSurface, fontSize: 14.5),
      items: Vocab.all
          .map((v) => DropdownMenuItem<String>(
                value: v.type.name,
                child: Text(v.typeLabel,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: (v) {
        if (v == null) return;
        setState(() => _orgType = v);
      },
    );
  }

  Widget _buildTextField(
    String label,
    TextEditingController controller, {
    TextInputType? keyboardType,
    bool mono = false,
  }) {
    final s = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: mono
          ? AppTheme.mono(fontSize: 14.5, color: s.onSurface)
          : TextStyle(color: s.onSurface, fontSize: 14.5),
      decoration: InputDecoration(labelText: label),
    );
  }

  Widget _buildSection({
    required String title,
    Widget? trailing,
    required List<Widget> children,
  }) {
    final s = Theme.of(context).colorScheme;
    return ZCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: s.onSurface,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  trailing,
                ],
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
