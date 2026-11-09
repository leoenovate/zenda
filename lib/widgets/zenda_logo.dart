import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_colors.dart';

/// Which colour paints the logo.
enum ZendaLogoTone {
  /// Brand primary — burnt orange (or teal if the user picked it).
  brand,

  /// For logos sitting on primary-coloured surfaces (white on orange).
  onBrand,

  /// Default foreground on neutral surfaces (ink on cream, cream on ink).
  surface,

  /// Complementary hue — ink in light mode, cream in dark mode.
  accent,

  /// Always ink (#111111) — e.g. on a cream card regardless of theme.
  ink,

  /// Always cream (#F3EEE3) — for the ink sidebar, app bar and hero panels.
  cream,
}

/// Theme-aware Zenda logo.
///
/// Renders the single-colour SVG mark (`assets/logos/logo.svg`) tinted with
/// the resolved tone, so it always matches the live palette (light/dark,
/// orange/teal). The fixed-colour exports (`logo_orange`, `logo_black`,
/// `logo_white`) are the same artwork; tinting the master keeps one source.
class ZendaLogo extends StatelessWidget {
  const ZendaLogo({
    super.key,
    this.size = 32,
    this.color,
    this.tone = ZendaLogoTone.brand,
    this.semanticsLabel = 'Zenda',
  });

  final double size;
  final Color? color;
  final ZendaLogoTone tone;
  final String? semanticsLabel;

  static const _assetPath = 'assets/logos/logo.svg';

  Color _resolveColor(BuildContext context) {
    if (color != null) return color!;
    final scheme = Theme.of(context).colorScheme;
    return switch (tone) {
      ZendaLogoTone.brand => scheme.primary,
      ZendaLogoTone.onBrand => scheme.onPrimary,
      ZendaLogoTone.surface => scheme.onSurface,
      ZendaLogoTone.accent => scheme.secondary,
      ZendaLogoTone.ink => AppColors.ink,
      ZendaLogoTone.cream => AppColors.cream,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tint = _resolveColor(context);

    return Semantics(
      label: semanticsLabel,
      child: SvgPicture.asset(
        _assetPath,
        height: size,
        fit: BoxFit.contain,
        colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
        errorBuilder: (_, __, ___) => Icon(
          Icons.hub_outlined,
          size: size,
          color: tint,
        ),
      ),
    );
  }
}

/// Logo mark + lowercase "zenda" wordmark, Mesa style.
///
/// The mark is burnt orange by default; the word uses [textColor] (defaults
/// to `onSurface`, so ink on cream and cream on ink).
class ZendaWordmark extends StatelessWidget {
  const ZendaWordmark({
    super.key,
    this.size = 26,
    this.markTone = ZendaLogoTone.brand,
    this.textColor,
    this.label = 'zenda',
  });

  final double size;
  final ZendaLogoTone markTone;
  final Color? textColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    final fg = textColor ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ZendaLogo(size: size, tone: markTone, semanticsLabel: null),
        SizedBox(width: size * 0.36),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: size * 0.8,
              fontWeight: FontWeight.w700,
              letterSpacing: -size * 0.035,
              height: 1,
            ),
          ),
        ),
      ],
    );
  }
}
