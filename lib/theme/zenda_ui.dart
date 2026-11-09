import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_theme.dart';

/// Zenda UI kit — shared building blocks for the Cream · Ink · Burnt Orange
/// redesign. Every screen should compose these instead of hand-rolling
/// headers, stat cards, badges and list rows, so pages stay consistent.
///
/// All colours come from `Theme.of(context).colorScheme` (plus [ZTone] for
/// status colours), so light/dark and the teal/orange switch keep working.

// ---------------------------------------------------------------------------
// Tones
// ---------------------------------------------------------------------------

enum ZTone { neutral, accent, ink, good, warn, bad, info }

class ZToneColors {
  final Color fg;
  final Color bg;
  const ZToneColors(this.fg, this.bg);

  static ZToneColors of(BuildContext context, ZTone tone) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    switch (tone) {
      case ZTone.neutral:
        return ZToneColors(s.onSurfaceVariant, s.surfaceContainer);
      case ZTone.accent:
        return ZToneColors(s.onPrimaryContainer, s.primaryContainer);
      case ZTone.ink:
        return ZToneColors(s.onSecondary, s.secondary);
      // Shift board status is single-hue (no green/amber/red):
      //   good = basalt on grey (on site / ok)
      //   warn = orange text on orange tint (late)
      //   bad  = white on solid orange (not in / offline)
      case ZTone.good:
        return ZToneColors(s.onSurface, s.surfaceContainer);
      case ZTone.warn:
        return dark
            ? const ZToneColors(Color(0xFFF6B48F), Color(0xFF3A2116))
            : const ZToneColors(AppColors.orangeDeep, AppColors.orangeSoft);
      case ZTone.bad:
        return const ZToneColors(Colors.white, AppColors.orangeAction);
      case ZTone.info:
        return ZToneColors(s.onSurfaceVariant, s.surfaceContainer);
    }
  }
}

/// Tertiary/meta text colour (dates, captions).
Color zMeta(BuildContext context) =>
    Theme.of(context).colorScheme.brightness == Brightness.dark
        ? AppColors.neutralDarkTextTertiary
        : AppColors.neutralLightTextTertiary;

/// Is the layout phone-width?
bool zIsCompact(BuildContext context) => MediaQuery.sizeOf(context).width < 640;

// ---------------------------------------------------------------------------
// Page header:  EYEBROW / Big title with an *italic serif* word / subtitle
// ---------------------------------------------------------------------------

/// Editorial page header.
///
/// `title` is plain text; `accent` is rendered in italic Instrument Serif and
/// appended after it (or placed first if [accentFirst]). Example:
/// `ZPageHeader(eyebrow: 'Attendance', title: 'Daily', accent: 'sessions')`.
/// `actions` wrap below the title on phones — they never squeeze it.
class ZPageHeader extends StatelessWidget {
  final String? eyebrow;
  final String title;
  final String? accent;
  final bool accentFirst;
  final String? subtitle;
  final List<Widget> actions;

  const ZPageHeader({
    super.key,
    this.eyebrow,
    required this.title,
    this.accent,
    this.accentFirst = false,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final compact = zIsCompact(context);
    // Shift board: plain sentence-case title, one family, no accent word.
    final size = compact ? 22.0 : 26.0;
    final titleStyle = TextStyle(
      fontSize: size,
      height: 1.15,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
      color: s.onSurface,
    );
    final words = accent == null
        ? title
        : (accentFirst ? '$accent ${title.toLowerCase()}' : '$title $accent');
    final spans = <InlineSpan>[TextSpan(text: words, style: titleStyle)];

    final block = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Eyebrow + subtitle are intentionally not shown: fewer words per page.
        Text.rich(TextSpan(children: spans)),

      ],
    );

    if (actions.isEmpty) return block;
    final actionWrap = Wrap(spacing: 10, runSpacing: 10, children: actions);
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [block, const SizedBox(height: 12), actionWrap],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: block),
        const SizedBox(width: 20),
        actionWrap,
      ],
    );
  }
}

/// Small uppercase label with a leading rule, in accent colour.
class ZEyebrow extends StatelessWidget {
  final String text;
  const ZEyebrow(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final c = s.brightness == Brightness.dark ? s.onPrimaryContainer : AppColors.orangeDeep;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 18, height: 1.5, color: c),
        const SizedBox(width: 8),
        Text(
          text.toUpperCase(),
          style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.6),
        ),
      ],
    );
  }
}

/// Section title row: "Recent activity  (12)" + optional trailing widget.
class ZSectionTitle extends StatelessWidget {
  final String title;
  final int? count;
  final Widget? trailing;
  const ZSectionTitle(this.title, {super.key, this.count, this.trailing});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          // Title takes all the room the trailing widget leaves (no 50/50
          // split with a Spacer, which truncated "November 2026").
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: s.onSurface),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 8),
                  ZCount(count!),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

class ZCount extends StatelessWidget {
  final int value;
  const ZCount(this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: s.surfaceContainer, borderRadius: BorderRadius.circular(99)),
      child: Text('$value', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: zMeta(context))),
    );
  }
}

// ---------------------------------------------------------------------------
// Surfaces
// ---------------------------------------------------------------------------

/// Paper card with hairline border and soft shadow.
class ZCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;
  const ZCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final br = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(color: s.shadow.withValues(alpha: s.brightness == Brightness.dark ? 0.5 : 0.10), blurRadius: 24, offset: const Offset(0, 10), spreadRadius: -12),
        ],
      ),
      child: Material(
        color: color ?? s.surface,
        shape: RoundedRectangleBorder(borderRadius: br, side: BorderSide(color: s.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      ),
    );
  }
}

/// Ink hero panel with a burnt-orange circle in the corner — the "dark CTA"
/// block from the design concept. Text inside should use cream ([AppColors.cream]).
class ZInkHero extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const ZInkHero({super.key, required this.child, this.padding = const EdgeInsets.all(18)});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        // Basalt panel, no decorative shapes (Shift board: no ornament on
        // working screens).
        color: s.brightness == Brightness.dark ? AppColors.neutralDarkSurfaceAlt : AppColors.ink,
        child: Stack(
          children: [
            Padding(
              padding: padding,
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: AppColors.cream),
                child: IconTheme.merge(data: const IconThemeData(color: AppColors.cream), child: child),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A floating "checklist" card row (Mesa style): ✓ text ··· time.
class ZCheckRow extends StatelessWidget {
  final String text;
  final String? time;
  final bool done;
  final bool onDark;
  const ZCheckRow({super.key, required this.text, this.time, this.done = true, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final fg = onDark ? AppColors.cream : s.onSurface;
    final meta = onDark ? const Color(0x99F3EEE3) : zMeta(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? (onDark ? AppColors.cream : s.secondary) : Colors.transparent,
              border: done ? null : Border.all(color: s.primary, width: 1.5),
            ),
            child: done ? Icon(Icons.check_rounded, size: 13, color: onDark ? AppColors.ink : s.onSecondary) : null,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w500))),
          if (time != null) ...[
            const SizedBox(width: 8),
            Text(time!, style: TextStyle(color: meta, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stats
// ---------------------------------------------------------------------------

/// Big-number stat tile. Number is always high-contrast ink.
class ZStatTile extends StatelessWidget {
  /// Captions under stat numbers are hidden app-wide (less text).
  static const bool showCaptions = false;

  final String label;
  final String value;
  final IconData icon;
  final ZTone tone;
  final String? caption;
  final VoidCallback? onTap;
  const ZStatTile({super.key, required this.label, required this.value, required this.icon, this.tone = ZTone.neutral, this.caption, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ZCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: s.onSurfaceVariant)),
              ),
              const SizedBox(width: 8),
              ZIconBox(icon, tone: tone, size: 30),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTheme.mono(fontSize: 26, color: s.onSurface).copyWith(height: 1, fontWeight: FontWeight.w600),
            ),
          ),
          if (caption != null && showCaptions) ...[
            const SizedBox(height: 5),
            Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: zMeta(context))),
          ],
        ],
      ),
    );
  }
}

/// Responsive grid for stat tiles: 2 columns on phones, up to [maxColumns].
class ZStatGrid extends StatelessWidget {
  final List<Widget> children;
  final int maxColumns;
  const ZStatGrid({super.key, required this.children, this.maxColumns = 4});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final cols = w < 600 ? 2 : maxColumns.clamp(2, 6);
      const gap = 10.0;
      final tileW = (w - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final ch in children) SizedBox(width: tileW, child: ch)],
      );
    });
  }
}

// ---------------------------------------------------------------------------
// Small atoms
// ---------------------------------------------------------------------------

class ZIconBox extends StatelessWidget {
  final IconData icon;
  final ZTone tone;
  final double size;
  const ZIconBox(this.icon, {super.key, this.tone = ZTone.neutral, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final t = ZToneColors.of(context, tone);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(size * 0.32)),
      child: Icon(icon, size: size * 0.5, color: t.fg),
    );
  }
}

/// Pill status badge with a dot: ACTIVE / OFFLINE / CLOSED…
/// Status colours for dot + text labels (no filled box, so a status never
/// looks like a button). Single hue: basalt = ok, orange = attention.
class _StatusInk {
  final Color dot;
  final Color text;
  const _StatusInk(this.dot, this.text);

  static _StatusInk of(BuildContext context, ZTone tone) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    final orangeText = dark ? const Color(0xFFF6B48F) : AppColors.orangeDeep;
    switch (tone) {
      case ZTone.good:
        return _StatusInk(s.onSurface, s.onSurfaceVariant);
      case ZTone.warn:
        return _StatusInk(AppColors.orangeMid, orangeText);
      case ZTone.bad:
        return _StatusInk(AppColors.orangeAction, orangeText);
      case ZTone.accent:
        return _StatusInk(s.primary, orangeText);
      case ZTone.ink:
        return _StatusInk(s.onSurface, s.onSurface);
      case ZTone.neutral:
      case ZTone.info:
        return _StatusInk(s.outline, s.onSurfaceVariant);
    }
  }
}

class _StatusLabel extends StatelessWidget {
  final String label;
  final ZTone tone;
  final IconData? icon;
  const _StatusLabel(this.label, this.tone, {this.icon});

  @override
  Widget build(BuildContext context) {
    final ink = _StatusInk.of(context, tone);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          Icon(icon, size: 14, color: ink.dot)
        else
          Container(width: 7, height: 7, decoration: BoxDecoration(color: ink.dot, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink.text, fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

/// Status label: a coloured dot + text, no box (Active / Offline / Late…).
class ZBadge extends StatelessWidget {
  final String label;
  final ZTone tone;
  final bool dot;
  const ZBadge(this.label, {super.key, this.tone = ZTone.neutral, this.dot = true});

  @override
  Widget build(BuildContext context) => _StatusLabel(label, tone);
}

/// Small label. Status tones (good / warn / bad / info) render as dot + text
/// with no box; neutral categorical tags (role, "Weekly", counts) keep a very
/// light box so they still read as tags, never as buttons.
class ZTag extends StatelessWidget {
  final String label;
  final IconData? icon;
  final ZTone tone;
  const ZTag(this.label, {super.key, this.icon, this.tone = ZTone.neutral});

  @override
  Widget build(BuildContext context) {
    if (tone == ZTone.good || tone == ZTone.warn || tone == ZTone.bad || tone == ZTone.info) {
      return _StatusLabel(label, tone, icon: icon);
    }
    final s = Theme.of(context).colorScheme;
    final fg = tone == ZTone.accent
        ? (s.brightness == Brightness.dark ? const Color(0xFFF6B48F) : AppColors.orangeDeep)
        : s.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: s.surfaceContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
        Text(label, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w500)),
      ]),
    );
  }
}
/// Initials avatar. Colour variant is picked deterministically from the name.
class ZAvatar extends StatelessWidget {
  final String name;
  final double size;
  const ZAvatar(this.name, {super.key, this.size = 36});

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    // Calm, uniform avatars (no rainbow of tints).
    final t = ZToneColors.of(context, ZTone.neutral);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.bg, shape: BoxShape.circle),
      child: Text(initials(name), style: TextStyle(color: t.fg, fontWeight: FontWeight.w600, fontSize: size * 0.34, letterSpacing: 0)),
    );
  }
}

/// Square date block: "APR / 21".
class ZDateBox extends StatelessWidget {
  final DateTime date;
  const ZDateBox(this.date, {super.key});
  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Container(
      width: 46,
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(color: s.surfaceContainer, borderRadius: BorderRadius.circular(14)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_m[date.month - 1], style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: s.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text('${date.day}', style: TextStyle(fontSize: 19, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: s.onSurface)),
      ]),
    );
  }
}

/// Compact row action button (edit / delete / more). `danger` turns red on hover.
class ZRowAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool danger;
  const ZRowAction({super.key, required this.icon, required this.tooltip, this.onPressed, this.danger = false});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 19),
      // Visual 34px, but the tap area follows the theme's adaptive density
      // (48dp on phones, compact on desktop).
      style: IconButton.styleFrom(
        foregroundColor: danger ? s.error : s.onSurfaceVariant,
        hoverColor: danger ? s.errorContainer : s.surfaceContainer,
        fixedSize: const Size(34, 34),
        minimumSize: const Size(34, 34),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// A list row: leading · title/subtitle (ellipsised, never squashed) · trailing.
class ZListRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? trailing;
  final List<Widget> below;
  final VoidCallback? onTap;
  const ZListRow({super.key, this.leading, required this.title, this.subtitle, this.subtitleWidget, this.trailing, this.below = const [], this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, letterSpacing: 0, color: s.onSurface)),
                  if (subtitleWidget != null) ...[const SizedBox(height: 3), subtitleWidget!]
                  else if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: s.onSurfaceVariant, height: 1.3)),
                  ],
                  if (below.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Wrap(spacing: 6, runSpacing: 6, children: below),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    );
  }
}

/// Card that stacks [ZListRow]s with hairline dividers.
class ZListCard extends StatelessWidget {
  final List<Widget> children;
  const ZListCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ZCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: s.outlineVariant),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Selectable filter pills with optional counts. Selected = ink.
class ZFilterChips extends StatelessWidget {
  final List<String> labels;
  final List<int?>? counts;
  final int selected;
  final ValueChanged<int> onSelected;
  const ZFilterChips({super.key, required this.labels, this.counts, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Semantics(
            button: true,
            selected: i == selected,
            child: Material(
            color: i == selected ? s.secondary : s.surface,
            shape: StadiumBorder(side: BorderSide(color: i == selected ? s.secondary : s.outlineVariant)),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => onSelected(i),
              child: ConstrainedBox(
                // >= 40px tall on touch screens, 34px with a mouse.
                constraints: BoxConstraints(minHeight: zIsCompact(context) ? 40 : 34),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      counts != null && counts![i] != null ? '${labels[i]}  ${counts![i]}' : labels[i],
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: i == selected ? s.onSecondary : s.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ),
        ],
      ]),
    );
  }
}

/// Thin progress bar (accent by default).
class ZProgress extends StatelessWidget {
  final double value;
  final bool ink;
  const ZProgress(this.value, {super.key, this.ink = false});
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: LinearProgressIndicator(
        value: value.clamp(0, 1).toDouble(),
        minHeight: 7,
        backgroundColor: s.surfaceContainer,
        color: ink ? s.secondary : s.primary,
      ),
    );
  }
}

/// Empty state with icon box.
class ZEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  const ZEmpty({super.key, required this.icon, required this.title, this.message, this.action});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ZCard(
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ZIconBox(icon, size: 44),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: s.onSurface)),
          // `message` is intentionally not shown (title only = fewer words).
          if (action != null) ...[const SizedBox(height: 14), action!],
        ]),
      ),
    );
  }
}
