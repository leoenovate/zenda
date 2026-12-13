import 'package:flutter/material.dart';
import '../../models/school.dart';
import '../../theme/app_theme.dart';
import '../../utils/responsive_builder.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';

/// Shared scaffolding for an admin list screen (Shift board "People" layout):
///
///     48 people                      [+ Add]
///     [ Search name or ID              ]
///     (Everyone) (Members) (Workers)…
///     30 enrolled · 18 to enroll
///     ┌ one list card ─────────────────┐
///
/// The title row keeps the actions on the same line when they fit and wraps
/// them below otherwise, so the title is never squeezed.
class AdminListScaffold extends StatelessWidget {
  final String title;

  /// Kept for older callers; not shown (fewer words per page).
  final String subtitle;
  final String searchHint;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;

  final List<School> schools;
  final String schoolFilter;
  final ValueChanged<String> onSchoolFilterChanged;
  final bool showSchoolFilter;

  final List<FilterOption> extraFilters;

  final String? addButtonLabel;
  final VoidCallback? onAddPressed;

  final Widget listContent;
  final Widget? headerExtras;

  /// Kept for older callers; not shown (no labels above titles).
  final String? eyebrow;

  /// Appended to [title] (e.g. title 'All', accent 'teams' → "All teams").
  final String? accent;

  /// Optional widget shown between the header and the search field.
  final Widget? summary;

  /// Filter chips shown under the search field (e.g. [ZFilterChips]).
  final Widget? chips;

  /// One short count line above the list (see [AdminCountLine]).
  final Widget? countLine;

  const AdminListScaffold({
    super.key,
    required this.title,
    this.subtitle = '',
    required this.searchHint,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.schools,
    required this.schoolFilter,
    required this.onSchoolFilterChanged,
    required this.listContent,
    this.showSchoolFilter = true,
    this.extraFilters = const [],
    this.addButtonLabel,
    this.onAddPressed,
    this.headerExtras,
    this.eyebrow,
    this.accent,
    this.summary,
    this.chips,
    this.countLine,
  });

  @override
  Widget build(BuildContext context) {
    final isMobile = context.isMobile;
    final padding =
        isMobile
            ? const EdgeInsets.fromLTRB(16, 16, 16, 24)
            : const EdgeInsets.all(24);
    final actionButtons = <Widget>[
      if (headerExtras != null) headerExtras!,
      if (onAddPressed != null)
        ElevatedButton.icon(
          onPressed: onAddPressed,
          icon: const Icon(Icons.add, size: 18),
          label: Text(addButtonLabel ?? 'Add'),
        ),
    ];
    final fullTitle =
        (accent == null || accent!.isEmpty) ? title : '$title $accent';

    return SingleChildScrollView(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AdminHeader(title: fullTitle, actions: actionButtons),
          const SizedBox(height: 14),
          if (summary != null) ...[summary!, const SizedBox(height: 14)],
          _buildFilters(context, isMobile),
          if (chips != null) ...[const SizedBox(height: 10), chips!],
          if (countLine != null) ...[const SizedBox(height: 10), countLine!],
          const SizedBox(height: 12),
          listContent,
        ],
      ),
    );
  }

  Widget _buildFilters(BuildContext context, bool isMobile) {
    final searchField = _AdminSearchField(
      hint: searchHint,
      query: searchQuery,
      onChanged: onSearchChanged,
    );
    final filters = <Widget>[
      if (showSchoolFilter)
        _buildDropdown(
          context: context,
          value: schoolFilter,
          isExpanded: true,
          items: [
            DropdownMenuItem(value: 'all', child: Text('All ${T.v.l(T.v.orgs)}')),
            ...schools.map(
              (s) => DropdownMenuItem(
                value: s.id ?? 'all',
                child: Text(s.name, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
          onChanged: (v) => onSchoolFilterChanged(v ?? 'all'),
        ),
      for (final f in extraFilters)
        _buildDropdown(
          context: context,
          value: f.value,
          isExpanded: true,
          items: f.items,
          onChanged: f.onChanged,
        ),
    ];

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          searchField,
          for (final filter in filters) ...[const SizedBox(height: 10), filter],
        ],
      );
    }

    // Up to two filters sit beside the search; more wrap onto their own line
    // so screens like Time off never overflow on mid widths.
    if (filters.length <= 2) {
      return Row(
        children: [
          Expanded(child: searchField),
          for (final filter in filters) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: filter,
            ),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        searchField,
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final filter in filters) SizedBox(width: 210, child: filter),
          ],
        ),
      ],
    );
  }

  static Widget _buildDropdown({
    required BuildContext context,
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
    bool isExpanded = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButton<String>(
        value: value,
        items: items,
        onChanged: onChanged,
        isExpanded: isExpanded,
        underline: const SizedBox.shrink(),
        icon: Icon(Icons.expand_more_rounded, color: colorScheme.onSurfaceVariant),
        borderRadius: BorderRadius.circular(16),
        dropdownColor: colorScheme.surface,
        style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
      ),
    );
  }
}

/// Plain sentence-case page title ("48 people") with the actions on the same
/// row when they fit, wrapped below when they don't.
class _AdminHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  const _AdminHeader({required this.title, required this.actions});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final text = Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          fontSize: zIsCompact(context) ? 22 : 26,
          height: 1.15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: s.onSurface,
        ),
      ),
    );
    if (actions.isEmpty) return text;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          text,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// Full-width search field. Follows [query] when the screen clears it (e.g.
/// from an empty state's "Clear search").
class _AdminSearchField extends StatefulWidget {
  final String hint;
  final String query;
  final ValueChanged<String> onChanged;
  const _AdminSearchField({
    required this.hint,
    required this.query,
    required this.onChanged,
  });

  @override
  State<_AdminSearchField> createState() => _AdminSearchFieldState();
}

class _AdminSearchFieldState extends State<_AdminSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query,
  );

  @override
  void didUpdateWidget(covariant _AdminSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() {});
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: TextField(
        controller: _controller,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: widget.hint,
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon:
              _controller.text.isEmpty
                  ? null
                  : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _controller.clear();
                      _changed('');
                    },
                  ),
        ),
        onChanged: _changed,
      ),
    );
  }
}

class FilterOption {
  final String value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;

  const FilterOption({
    required this.value,
    required this.items,
    required this.onChanged,
  });
}

/// Standard rounded card that wraps an admin list.
class AdminListCard extends StatelessWidget {
  final Widget child;
  const AdminListCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ZCard(padding: EdgeInsets.zero, child: child);
  }
}

class AdminEmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  const AdminEmptyState({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 60),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(icon, size: 48, color: colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

/// Page title that carries the count: "1 worker", "12 workers".
String adminCountTitle(int n, String one, String many) =>
    n == 1 ? '1 ${one.toLowerCase()}' : '$n ${many.toLowerCase()}';

/// Standard form-field decoration used across admin dialogs. Style comes
/// from `Theme.of(context).inputDecorationTheme`, so only labelText is set.
InputDecoration adminInputDecoration(String label, {bool required = false}) {
  return InputDecoration(labelText: required ? '$label *' : label);
}

// ---------------------------------------------------------------------------
// Shift board list rows
// ---------------------------------------------------------------------------

/// One entry of a row's overflow menu.
class AdminRowMenuItem {
  final String label;
  final IconData icon;
  final VoidCallback onSelected;

  /// Destructive (delete / deactivate): drawn in the error colour.
  final bool danger;

  /// Greyed out and not selectable when false; [tooltip] says why.
  final bool enabled;
  final String? tooltip;

  const AdminRowMenuItem({
    required this.label,
    required this.icon,
    required this.onSelected,
    this.danger = false,
    this.enabled = true,
    this.tooltip,
  });
}

/// The single overflow menu at the end of a row.
class AdminRowMenu extends StatelessWidget {
  final List<AdminRowMenuItem> items;
  const AdminRowMenu({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return PopupMenuButton<int>(
      tooltip: 'More',
      icon: Icon(Icons.more_vert_rounded, size: 20, color: s.onSurfaceVariant),
      onSelected: (i) => items[i].onSelected(),
      itemBuilder:
          (ctx) => [
            for (var i = 0; i < items.length; i++)
              PopupMenuItem<int>(
                value: i,
                enabled: items[i].enabled,
                child: _withTooltip(items[i], _itemRow(s, items[i])),
              ),
          ],
    );
  }

  static Widget _itemRow(ColorScheme s, AdminRowMenuItem item) {
    final off = s.onSurface.withValues(alpha: 0.38);
    return Row(
      children: [
        Icon(
          item.icon,
          size: 18,
          color:
              !item.enabled
                  ? off
                  : (item.danger ? s.error : s.onSurfaceVariant),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            item.label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color:
                  !item.enabled ? off : (item.danger ? s.error : s.onSurface),
            ),
          ),
        ),
      ],
    );
  }

  static Widget _withTooltip(AdminRowMenuItem item, Widget child) {
    final tip = item.tooltip;
    if (tip == null || tip.isEmpty) return child;
    return Tooltip(message: tip, child: child);
  }
}

/// Shift board people row: grey avatar · name over ONE meta line
/// (`role · team · CODE`, the code in mono) · ONE trailing element (Enrolled
/// / Enroll, or a status tag) · at most one overflow menu. Row tap = edit.
class AdminPersonRow extends StatelessWidget {
  final String name;

  /// Plain meta parts joined with " · " (empty / null parts are skipped).
  final List<String?> meta;

  /// ID / code shown last in the meta line, in Plex Mono.
  final String? code;

  /// Defaults to a grey [ZAvatar] of [name].
  final Widget? leading;
  final Widget? trailing;
  final List<AdminRowMenuItem> menu;
  final VoidCallback? onTap;

  const AdminPersonRow({
    super.key,
    required this.name,
    this.meta = const [],
    this.code,
    this.leading,
    this.trailing,
    this.menu = const [],
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final metaColor = zMeta(context);
    final parts = [
      for (final m in meta)
        if (m != null && m.trim().isNotEmpty) m.trim(),
    ];
    final id = (code ?? '').trim();
    final spans = <InlineSpan>[];
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) spans.add(const TextSpan(text: ' · '));
      spans.add(TextSpan(text: parts[i]));
    }
    if (id.isNotEmpty) {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: ' · '));
      spans.add(
        TextSpan(text: id, style: AppTheme.mono(fontSize: 12, color: metaColor)),
      );
    }

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            14,
            8,
            menu.isEmpty ? 14 : 2,
            8,
          ),
          child: Row(
            children: [
              leading ?? ZAvatar(name, size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: s.onSurface,
                      ),
                    ),
                    if (spans.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(children: spans),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          color: metaColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
              if (menu.isNotEmpty) AdminRowMenu(items: menu),
            ],
          ),
        ),
      ),
    );
  }
}

/// One short count line ("30 enrolled · 18 to enroll"), numbers in mono.
/// Parts with a null count are skipped.
class AdminCountLine extends StatelessWidget {
  final List<(int?, String)> parts;
  const AdminCountLine(this.parts, {super.key});

  @override
  Widget build(BuildContext context) {
    final meta = zMeta(context);
    final spans = <InlineSpan>[];
    for (final (n, label) in parts) {
      if (n == null) continue;
      if (spans.isNotEmpty) spans.add(const TextSpan(text: ' · '));
      spans.add(
        TextSpan(text: '$n', style: AppTheme.mono(fontSize: 12.5, color: meta)),
      );
      spans.add(TextSpan(text: ' $label'));
    }
    if (spans.isEmpty) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12.5, color: meta),
    );
  }
}

/// Quiet placeholder of the list page while it loads (no big spinner).
class AdminListSkeleton extends StatelessWidget {
  final int rows;
  const AdminListSkeleton({super.key, this.rows = 6});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final fill = s.surfaceContainer;
    Widget box(double w, double h, {double r = 6}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(r),
      ),
    );
    final pad = context.isMobile ? 16.0 : 24.0;

    return Semantics(
      label: 'Loading',
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.all(pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                box(130, 24),
                const Spacer(),
                box(84, 40, r: 99),
              ],
            ),
            const SizedBox(height: 14),
            box(double.infinity, 44, r: 14),
            const SizedBox(height: 10),
            Row(
              children: [
                box(86, 36, r: 99),
                const SizedBox(width: 8),
                box(72, 36, r: 99),
                const SizedBox(width: 8),
                box(80, 36, r: 99),
              ],
            ),
            const SizedBox(height: 12),
            ZListCard(
              children: [
                for (var i = 0; i < rows; i++)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: fill,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              box(110.0 + (i % 3) * 28, 12),
                              const SizedBox(height: 7),
                              box(80.0 + (i % 2) * 44, 10),
                            ],
                          ),
                        ),
                        box(60, 26, r: 99),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
