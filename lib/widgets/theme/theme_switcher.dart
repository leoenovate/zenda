import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../theme/app_colors.dart';
import '../../theme/theme_controller.dart';

/// A compact theme switcher, styled as a hairline pill that sits on the ink
/// app bar / sidebar (cream controls) or on a cream page (ink controls):
/// * the sun/moon button flips light <-> dark
/// * the swatch button opens a menu to choose the accent hue (orange or teal)
class ThemeSwitcher extends StatelessWidget {
  /// When true, controls are drawn in the app bar's foreground colour (cream on
  /// ink). When false, they adopt the ambient `onSurface` colour (useful on
  /// cream scaffolds without a coloured app bar).
  final bool onAppBar;
  final bool compact;

  const ThemeSwitcher({super.key, this.onAppBar = true, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg =
        onAppBar
            ? theme.appBarTheme.foregroundColor ?? AppColors.cream
            : scheme.onSurface;
    final border = onAppBar ? fg.withValues(alpha: 0.22) : scheme.outlineVariant;
    final fill = onAppBar ? fg.withValues(alpha: 0.06) : scheme.surface;
    final isDark = controller.isDarkResolved;
    // Tap targets stay >= 34px; `compact` only trims the icons and the pill.
    const btn = 34.0;
    final swatch = controller.primary == AppPrimary.teal ? AppColors.tealDark : AppColors.burntOrange;

    return Container(
      height: btn + (compact ? 2 : 6),
      padding: EdgeInsets.symmetric(horizontal: compact ? 1 : 3),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: btn,
            height: btn,
            child: IconButton(
              tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
              padding: EdgeInsets.zero,
              iconSize: compact ? 16 : 18,
              style: IconButton.styleFrom(
                foregroundColor: fg,
                shape: const CircleBorder(),
                hoverColor: fg.withValues(alpha: 0.08),
              ),
              icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              onPressed: () => controller.toggleMode(),
            ),
          ),
          Container(width: 1, height: btn * 0.5, color: border),
          PopupMenuButton<AppPrimary>(
            tooltip: 'Accent colour',
            position: PopupMenuPosition.under,
            onSelected: (p) => controller.setPrimary(p),
            itemBuilder:
                (context) => [
                  _paletteItem(
                    context,
                    value: AppPrimary.orange,
                    label: 'Orange',
                    swatch: AppColors.burntOrange,
                    selected: controller.primary == AppPrimary.orange,
                  ),
                  _paletteItem(
                    context,
                    value: AppPrimary.teal,
                    label: 'Teal',
                    swatch: AppColors.tealDark,
                    selected: controller.primary == AppPrimary.teal,
                  ),
                ],
            child: SizedBox(
              width: btn,
              height: btn,
              child: Center(
                child: Container(
                  width: compact ? 14 : 16,
                  height: compact ? 14 : 16,
                  decoration: BoxDecoration(
                    color: swatch,
                    shape: BoxShape.circle,
                    border: Border.all(color: fg.withValues(alpha: 0.85), width: 1.5),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<AppPrimary> _paletteItem(
    BuildContext context, {
    required AppPrimary value,
    required String label,
    required Color swatch,
    required bool selected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuItem<AppPrimary>(
      value: value,
      child: Row(
        children: [
          _Swatch(primary: swatch),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
          if (selected) Icon(Icons.check_rounded, size: 18, color: scheme.onSurface),
        ],
      ),
    );
  }
}

/// Two-tone swatch: the accent next to ink, as it will look in the app.
class _Swatch extends StatelessWidget {
  final Color primary;
  const _Swatch({required this.primary});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        width: 30,
        height: 18,
        child: Row(
          children: [
            Expanded(child: ColoredBox(color: primary)),
            const Expanded(child: ColoredBox(color: AppColors.ink)),
          ],
        ),
      ),
    );
  }
}
