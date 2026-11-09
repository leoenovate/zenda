import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// A destination shown in the mobile bottom [NavigationBar].
class MobileNavDestination {
  final IconData icon;
  final IconData? selectedIcon;
  final String label;

  const MobileNavDestination({
    required this.icon,
    required this.label,
    this.selectedIcon,
  });
}

/// Scaffold wrapper for mobile dashboards with the basalt bottom bar of the
/// Shift board direction: muted labels, and the selected item sits in a
/// slightly lighter basalt pill with a hi-vis orange icon.
///
/// The bar is hand-built (not [NavigationBar]) so long vocabulary labels
/// such as "Organisations" stay on one line (scaled down slightly when
/// needed) instead of wrapping, and the bar stays compact (64 px).
class MobileBottomNavShell extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget body;
  final List<MobileNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const MobileBottomNavShell({
    super.key,
    this.appBar,
    required this.body,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Basalt shell, same as the app bar.
    final chrome = theme.appBarTheme.backgroundColor ?? AppColors.ink;

    return Scaffold(
      appBar: appBar,
      body: SafeArea(top: false, child: body),
      bottomNavigationBar: Material(
        color: chrome,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Row(
              children: [
                for (var i = 0; i < destinations.length; i++)
                  Expanded(
                    child: _BottomNavItem(
                      destination: destinations[i],
                      selected: i == selectedIndex,
                      onTap: () => onDestinationSelected(i),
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

/// One bottom-bar destination: icon in a basalt pill when selected (hi-vis
/// icon), and a single-line label that scales down instead of wrapping.
class _BottomNavItem extends StatelessWidget {
  final MobileNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _BottomNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const onChrome = AppColors.cream;
    const muted = AppColors.onShellMuted;
    final icon =
        selected ? (destination.selectedIcon ?? destination.icon) : destination.icon;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashColor: onChrome.withValues(alpha: 0.08),
        highlightColor: Colors.transparent,
        hoverColor: onChrome.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: 48,
                height: 28,
                decoration: BoxDecoration(
                  color: selected ? AppColors.shell2 : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  size: 21,
                  color: selected ? AppColors.hivis : muted,
                ),
              ),
              const SizedBox(height: 4),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? onChrome : muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
