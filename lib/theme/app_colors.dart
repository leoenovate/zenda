import 'package:flutter/material.dart';

/// Which hue the user has chosen as the dominant brand color.
///
/// `orange` is the house look (Shift board: concrete · basalt · hi-vis
/// orange). `teal` is kept as an alternate accent for users who picked it.
enum AppPrimary { teal, orange }

/// Raw palette constants — "Shift board" direction.
///
/// World: a site's shift board / time clock. Concrete ground, a basalt
/// shell (app bar, nav), one hi-vis orange used only for actions,
/// attention and the "now" marker. Status is single-hue: basalt = on site,
/// orange tint = late, solid orange = not in. No green/amber/red mix.
class AppColors {
  AppColors._();

  // Shell (app bar, navigation, dark panels)
  static const Color ink = Color(0xFF16191C); // basalt
  static const Color shell2 = Color(0xFF22272B);

  /// Light text on the basalt shell. (Name kept from the earlier palette.)
  static const Color cream = Color(0xFFE8EBE6);
  static const Color onShellMuted = Color(0xFF9AA19A);

  /// Content surface (cards). (Name kept from the earlier palette.)
  static const Color paper = Color(0xFFFFFFFF);

  // Orange family
  /// Filled buttons / FAB / solid "not in": white text passes AA (5.2:1).
  static const Color orangeAction = Color(0xFFC2410C);

  /// Kept for older call sites; now the same accessible action orange.
  static const Color burntOrange = orangeAction;

  /// Hi-vis orange: non-text marks only (the "now" line, alert dot).
  static const Color hivis = Color(0xFFFF7A1A);
  static const Color orangeDark = orangeAction;
  static const Color orangeDeep = Color(0xFFA3360A); // orange text on ground / orangeSoft
  static const Color orangeMid = Color(0xFFF0A57E); // late segment in bars
  static const Color orangeSoft = Color(0xFFFCE3D4); // late tint

  // Teal family (alternate accent)
  static const Color tealDark = Color(0xFF1F5E5B);
  static const Color tealDeep = Color(0xFF0F3D3D);
  static const Color tealMid = Color(0xFF2E8A84);
  static const Color tealSoft = Color(0xFFCFE3DF);

  // Light neutrals (concrete)
  static const Color neutralLightBg = Color(0xFFECEEE9);
  static const Color neutralLightSurface = paper;
  static const Color neutralLightSurfaceAlt = Color(0xFFE2E5DF);
  static const Color neutralLightSurfaceHigh = Color(0xFFD9DDD5);
  static const Color neutralLightOutline = Color(0xFFD2D6CE);
  static const Color neutralLightOutlineStrong = Color(0xFFB9BFB5);
  static const Color neutralLightTextPrimary = Color(0xFF14171A);
  static const Color neutralLightTextSecondary = Color(0xFF454C46);
  static const Color neutralLightTextTertiary = Color(0xFF59615A); // >= 4.6:1 on ground and surfaceAlt

  // Dark neutrals (basalt night)
  static const Color neutralDarkBg = Color(0xFF0F1113);
  static const Color neutralDarkSurface = Color(0xFF1A1D20);
  static const Color neutralDarkSurfaceAlt = Color(0xFF23272B);
  static const Color neutralDarkSurfaceHigh = Color(0xFF2C3136);
  static const Color neutralDarkOutline = Color(0xFF2E3338);
  static const Color neutralDarkOutlineStrong = Color(0xFF3D434A);
  static const Color neutralDarkTextPrimary = Color(0xFFE8EBE6);
  static const Color neutralDarkTextSecondary = Color(0xFFB7BDB6);
  static const Color neutralDarkTextTertiary = Color(0xFF959C95);

  // Status — single hue. "success" = basalt (on site / ok), "warning" =
  // orange tint (late), "danger" = solid orange (not in / offline).
  static const Color success = neutralLightTextPrimary;
  static const Color successSoft = neutralLightSurfaceAlt;
  static const Color warning = orangeDeep;
  static const Color warningSoft = orangeSoft;
  static const Color danger = orangeAction;
  static const Color dangerSoft = orangeSoft;
  static const Color info = neutralLightTextSecondary;
  static const Color infoSoft = neutralLightSurfaceAlt;

  /// Destructive actions and form validation only (Material error role).
  static const Color destructive = Color(0xFFB3261E);
}

/// A resolved pair of brand hues for a given [AppPrimary] selection.
class BrandHues {
  final Color primary;
  final Color primaryContainer;
  final Color secondary;
  final Color secondaryContainer;

  const BrandHues({
    required this.primary,
    required this.primaryContainer,
    required this.secondary,
    required this.secondaryContainer,
  });

  static BrandHues forPrimary(AppPrimary primary) {
    switch (primary) {
      case AppPrimary.teal:
        return const BrandHues(
          primary: AppColors.tealDark,
          primaryContainer: AppColors.tealSoft,
          secondary: AppColors.ink,
          secondaryContainer: AppColors.neutralLightSurfaceAlt,
        );
      case AppPrimary.orange:
        return const BrandHues(
          primary: AppColors.orangeAction,
          primaryContainer: AppColors.orangeSoft,
          secondary: AppColors.ink,
          secondaryContainer: AppColors.neutralLightSurfaceAlt,
        );
    }
  }
}
