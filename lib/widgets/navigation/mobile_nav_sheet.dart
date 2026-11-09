import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../app_update/update_overlay.dart';

/// A single row in a mobile overflow navigation sheet.
class MobileNavSheetItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int? badge;
  final bool selected;

  /// Optional group label. A small sentence-case header is drawn above the
  /// first item of each new section (consecutive items share one header).
  final String? section;

  const MobileNavSheetItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge,
    this.selected = false,
    this.section,
  });
}

/// Shows a modal bottom sheet with navigation overflow items.
///
/// Paper sheet; the selected row is a basalt bar with light text and a
/// hi-vis orange icon (the same mark as the bottom bar).
Future<void> showMobileNavSheet(
  BuildContext context, {
  required String title,
  required List<MobileNavSheetItem> items,
  List<Widget>? footerWidgets,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final scheme = Theme.of(sheetContext).colorScheme;
      final rows = <Widget>[];
      String? lastSection;
      for (final item in items) {
        final section = item.section;
        if (section != null && section != lastSection) {
          rows.add(_SheetSection(section, first: rows.isEmpty));
        }
        lastSection = section;
        rows.add(
          _SheetRow(
            item: item,
            onTap: () {
              Navigator.pop(sheetContext);
              item.onTap();
            },
          ),
        );
      }
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Plain title (no label above it).
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (items.isNotEmpty || footerWidgets != null)
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  children: [
                    ...rows,
                    if (footerWidgets != null) ...footerWidgets,
                  ],
                ),
              ),
            // Installed version (tap to check for updates).
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AppVersionTag(),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Small sentence-case group label between sheet rows.
class _SheetSection extends StatelessWidget {
  final String label;
  final bool first;
  const _SheetSection(this.label, {this.first = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, first ? 2 : 10, 14, 4),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final MobileNavSheetItem item;
  final VoidCallback onTap;
  const _SheetRow({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = item.selected;
    final fg = selected ? AppColors.cream : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? AppColors.ink : Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 21,
                  color: selected ? AppColors.hivis : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
                if (item.badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: selected ? AppColors.orangeAction : scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '${item.badge}',
                      style: AppTheme.mono(
                        fontSize: 12,
                        color: selected ? Colors.white : scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
