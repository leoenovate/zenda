import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Builds the light + dark [ThemeData] for the app.
///
/// Look: cream paper, ink type and chrome, one burnt-orange accent.
/// Type: Inter (tight, heavy headings) with Instrument Serif italic accents
/// available through [AppTheme.serif].
class AppTheme {
  AppTheme._();

  /// Italic serif accent used for one emphasised word in page titles,
  /// e.g. "Daily *sessions*".
  static TextStyle serif({double fontSize = 32, Color? color}) =>
      // Shift board: no italic serif accents. Legacy callers get plain Plex.
      GoogleFonts.ibmPlexSans(
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        height: 1.1,
        color: color,
      );

  /// Monospace for device ids, phone numbers, slot numbers.
  static TextStyle mono({double fontSize = 13, Color? color}) =>
      GoogleFonts.ibmPlexMono(
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        color: color,
      );

  static TextTheme _textTheme() {
    const tight = -0.6;
    final base = const TextTheme(
      displayLarge: TextStyle(fontSize: 34, fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.1),
      displayMedium: TextStyle(fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: -0.5, height: 1.12),
      displaySmall: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.4, height: 1.15),
      headlineLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.3),
      headlineMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: tight),
      headlineSmall: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.4),
      titleLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.15),
      titleSmall: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45),
      bodySmall: TextStyle(fontSize: 12.5, height: 1.4),
      labelLarge: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      labelMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2),
    );
    return GoogleFonts.ibmPlexSansTextTheme(base);
  }

  static ThemeData light({required AppPrimary primary}) {
    final brand = BrandHues.forPrimary(primary);
    final onContainer =
        primary == AppPrimary.orange ? AppColors.orangeDeep : AppColors.tealDeep;
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: brand.primary,
      onPrimary: Colors.white,
      primaryContainer: brand.primaryContainer,
      onPrimaryContainer: onContainer,
      secondary: AppColors.ink,
      onSecondary: AppColors.cream,
      secondaryContainer: AppColors.neutralLightSurfaceAlt,
      onSecondaryContainer: AppColors.ink,
      tertiary: AppColors.success,
      onTertiary: Colors.white,
      tertiaryContainer: AppColors.successSoft,
      onTertiaryContainer: AppColors.success,
      // Material error = destructive actions / validation only.
      error: AppColors.destructive,
      onError: Colors.white,
      errorContainer: const Color(0xFFF9DEDC),
      onErrorContainer: AppColors.destructive,
      surface: AppColors.neutralLightSurface,
      onSurface: AppColors.neutralLightTextPrimary,
      surfaceDim: AppColors.neutralLightSurfaceAlt,
      surfaceBright: AppColors.neutralLightSurface,
      surfaceContainerLowest: AppColors.neutralLightSurface,
      surfaceContainerLow: AppColors.neutralLightBg,
      surfaceContainer: AppColors.neutralLightSurfaceAlt,
      surfaceContainerHigh: AppColors.neutralLightSurfaceAlt,
      surfaceContainerHighest: AppColors.neutralLightSurfaceHigh,
      onSurfaceVariant: AppColors.neutralLightTextSecondary,
      outline: AppColors.neutralLightOutlineStrong,
      outlineVariant: AppColors.neutralLightOutline,
      shadow: const Color(0x2E111111),
      scrim: const Color(0x73111111),
      inverseSurface: AppColors.ink,
      onInverseSurface: AppColors.cream,
      inversePrimary: AppColors.orangeMid,
    );
    return _build(scheme, brightness: Brightness.light);
  }

  static ThemeData dark({required AppPrimary primary}) {
    final brand = BrandHues.forPrimary(primary);
    final accent = primary == AppPrimary.orange ? AppColors.orangeAction : AppColors.tealMid;
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: primary == AppPrimary.orange ? const Color(0xFF3A2016) : const Color(0xFF15302E),
      onPrimaryContainer: primary == AppPrimary.orange ? const Color(0xFFF0875A) : AppColors.tealSoft,
      secondary: AppColors.cream,
      onSecondary: AppColors.ink,
      secondaryContainer: AppColors.neutralDarkSurfaceAlt,
      onSecondaryContainer: AppColors.cream,
      tertiary: AppColors.neutralDarkTextPrimary,
      onTertiary: AppColors.ink,
      tertiaryContainer: AppColors.neutralDarkSurfaceAlt,
      onTertiaryContainer: AppColors.neutralDarkTextPrimary,
      error: const Color(0xFFF2867B),
      onError: AppColors.ink,
      errorContainer: const Color(0xFF3A1E1B),
      onErrorContainer: const Color(0xFFF2867B),
      surface: AppColors.neutralDarkSurface,
      onSurface: AppColors.neutralDarkTextPrimary,
      surfaceDim: AppColors.neutralDarkBg,
      surfaceBright: AppColors.neutralDarkSurfaceAlt,
      surfaceContainerLowest: AppColors.neutralDarkBg,
      surfaceContainerLow: AppColors.neutralDarkBg,
      surfaceContainer: AppColors.neutralDarkSurfaceAlt,
      surfaceContainerHigh: AppColors.neutralDarkSurfaceAlt,
      surfaceContainerHighest: AppColors.neutralDarkSurfaceHigh,
      onSurfaceVariant: AppColors.neutralDarkTextSecondary,
      outline: AppColors.neutralDarkOutlineStrong,
      outlineVariant: AppColors.neutralDarkOutline,
      shadow: Colors.black,
      scrim: Colors.black87,
      inverseSurface: AppColors.cream,
      onInverseSurface: AppColors.ink,
      inversePrimary: brand.primary,
    );
    return _build(scheme, brightness: Brightness.dark);
  }

  static ThemeData _build(ColorScheme scheme, {required Brightness brightness}) {
    final isDark = brightness == Brightness.dark;
    final scaffoldBg = isDark ? AppColors.neutralDarkBg : AppColors.neutralLightBg;
    final cardBg = scheme.surface;
    final textTheme = _textTheme().apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    // Shift board: tool-like 10px corners, not marketing pills.
    final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final r16 = BorderRadius.circular(16);
    final r14 = BorderRadius.circular(14);
    // Chrome (app bar / nav rail) is always ink, like the reference's dark panels.
    const chrome = AppColors.ink;
    const onChrome = AppColors.cream;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      canvasColor: scaffoldBg,
      splashFactory: InkSparkle.splashFactory,
      // Compact on desktop (precise pointer), standard on phones so touch
      // targets reach 48dp (UI/UX Pro Max: Touch Target Size, High).
      visualDensity: VisualDensity.adaptivePlatformDensity,
      // Visible keyboard focus.
      focusColor: scheme.primary.withValues(alpha: 0.22),
      textTheme: textTheme,
      primaryTextTheme: _textTheme().apply(bodyColor: onChrome, displayColor: onChrome),
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? const Color(0xFF0A0A0A) : chrome,
        foregroundColor: onChrome,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: onChrome),
        actionsIconTheme: const IconThemeData(color: onChrome),
        titleTextStyle: GoogleFonts.ibmPlexSans(
          color: onChrome,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: isDark ? const Color(0xFF0A0A0A) : chrome,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: chrome,
        indicatorColor: AppColors.cream,
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: const IconThemeData(color: Color(0xB3F3EEE3)),
        selectedLabelTextStyle: GoogleFonts.ibmPlexSans(color: onChrome, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: GoogleFonts.ibmPlexSans(color: const Color(0xB3F3EEE3)),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: GoogleFonts.ibmPlexSans(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        contentTextStyle: GoogleFonts.ibmPlexSans(color: scheme.onSurface, fontSize: 14),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.surfaceContainerHighest,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: pill,
          textStyle: GoogleFonts.ibmPlexSans(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.secondary,
          foregroundColor: scheme.onSecondary,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: pill,
          textStyle: GoogleFonts.ibmPlexSans(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline, width: 1.5),
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: pill,
          textStyle: GoogleFonts.ibmPlexSans(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isDark ? scheme.onPrimaryContainer : AppColors.orangeDeep,
          shape: pill,
          textStyle: GoogleFonts.ibmPlexSans(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 4,
        highlightElevation: 6,
        shape: pill,
        extendedTextStyle: GoogleFonts.ibmPlexSans(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        hintStyle: TextStyle(color: isDark ? AppColors.neutralDarkTextTertiary : AppColors.neutralLightTextTertiary),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        floatingLabelStyle: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600),
        prefixIconColor: scheme.onSurfaceVariant,
        suffixIconColor: scheme.onSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.outlineVariant)),
        enabledBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.outlineVariant)),
        focusedBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.onSurface, width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.error)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.error, width: 1.5)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(cardBg),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: r16)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: r16, side: BorderSide(color: scheme.outlineVariant)),
        textStyle: GoogleFonts.ibmPlexSans(color: scheme.onSurface, fontSize: 14),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surface,
        selectedColor: scheme.secondary,
        secondarySelectedColor: scheme.secondary,
        checkmarkColor: scheme.onSecondary,
        side: BorderSide(color: scheme.outlineVariant),
        labelStyle: GoogleFonts.ibmPlexSans(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600, fontSize: 13.5),
        secondaryLabelStyle: GoogleFonts.ibmPlexSans(color: scheme.onSecondary, fontWeight: FontWeight.w600, fontSize: 13.5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shape: pill,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: GoogleFonts.ibmPlexSans(color: scheme.onInverseSurface, fontWeight: FontWeight.w500),
        actionTextColor: AppColors.orangeMid,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: r14),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: scheme.surface,
        selectedItemColor: scheme.primary,
        unselectedItemColor: scheme.onSurfaceVariant,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => GoogleFonts.ibmPlexSans(
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant,
            )),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return isDark ? AppColors.neutralDarkTextSecondary : Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.primary;
          return scheme.outline;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.primary;
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(scheme.onPrimary),
        side: BorderSide(color: scheme.outline, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.primary;
          return scheme.outline;
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(pill),
          side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? scheme.secondary : scheme.surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? scheme.onSecondary : scheme.onSurfaceVariant,
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: scheme.outlineVariant,
        labelStyle: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700, fontSize: 14),
        unselectedLabelStyle: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w500, fontSize: 14),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        shape: RoundedRectangleBorder(borderRadius: r14),
      ),
      iconTheme: IconThemeData(color: scheme.onSurface),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHigh,
        circularTrackColor: scheme.surfaceContainerHigh,
        linearMinHeight: 6,
        borderRadius: BorderRadius.circular(99),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(8)),
        textStyle: GoogleFonts.ibmPlexSans(color: scheme.onInverseSurface, fontSize: 12, fontWeight: FontWeight.w500),
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: GoogleFonts.ibmPlexSans(
          color: scheme.onSurfaceVariant,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
        dataTextStyle: GoogleFonts.ibmPlexSans(color: scheme.onSurface, fontSize: 14),
        dividerThickness: 1,
      ),
    );
  }
}
