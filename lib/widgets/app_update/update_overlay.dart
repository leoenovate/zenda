import 'package:flutter/material.dart';

import '../../services/app_update/app_version.dart';
import '../../services/app_update/update_service.dart';
import '../../theme/app_colors.dart';

/// Wraps the whole app (from `MaterialApp.builder`): shows the "Updating…"
/// veil while switching builds and a small pill when a new build is ready.
class UpdateOverlay extends StatelessWidget {
  const UpdateOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final service = UpdateService.instance;
    return ListenableBuilder(
      listenable: service,
      child: child,
      builder: (context, child) {
        final release = service.available;
        return Stack(
          children: [
            child!,
            if (release != null && service.showPrompt)
              _UpdatePill(service: service, release: release),
            if (service.applying) _UpdatingVeil(release: release),
          ],
        );
      },
    );
  }
}

class _UpdatePill extends StatelessWidget {
  const _UpdatePill({required this.service, required this.release});

  final UpdateService service;
  final ReleaseInfo release;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 600;
    final native = !service.canSwitchInPlace;
    final title =
        native
            ? 'Zenda v${release.version} is available'
            : service.stuck
            ? 'Zenda v${release.version} is ready'
            : 'New version v${release.version} ready';
    final action = native ? 'Install' : (service.stuck ? 'Reload' : 'Update');

    return Positioned(
      left: 12,
      right: 12,
      // Above the phone bottom bar; bottom-right on wide screens.
      bottom: narrow ? 84 + MediaQuery.paddingOf(context).bottom : 16,
      child: Align(
        alignment: narrow ? Alignment.bottomCenter : Alignment.bottomRight,
        child: Material(
          color: AppColors.ink,
          elevation: 6,
          shape: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.system_update_alt_rounded,
                  size: 18,
                  color: AppColors.orangeMid,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.cream,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => service.apply(manual: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.burntOrange,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(action),
                ),
                IconButton(
                  onPressed: service.dismiss,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  color: AppColors.neutralDarkTextTertiary,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UpdatingVeil extends StatelessWidget {
  const _UpdatingVeil({required this.release});

  final ReleaseInfo? release;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? AppColors.cream : AppColors.ink;
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 180),
        builder:
            (context, t, child) => Opacity(opacity: t, child: child),
        child: ColoredBox(
          color: (isDark ? AppColors.ink : AppColors.cream).withValues(
            alpha: 0.94,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.6,
                    color: AppColors.burntOrange,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Updating Zenda…',
                  style: TextStyle(
                    color: fg,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  release == null
                      ? AppVersion.short
                      : '${AppVersion.short}  →  v${release!.version}',
                  style: TextStyle(
                    color: fg.withValues(alpha: 0.6),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    decoration: TextDecoration.none,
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

/// The installed version, e.g. `Zenda v1.2.0 · build 1520443`. Tap to check
/// for updates (switches immediately if one is live).
class AppVersionTag extends StatefulWidget {
  const AppVersionTag({super.key, this.color, this.compact = false});

  final Color? color;

  /// Only `v1.2.0` (collapsed sidebars).
  final bool compact;

  @override
  State<AppVersionTag> createState() => _AppVersionTagState();
}

class _AppVersionTagState extends State<AppVersionTag> {
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    final service = UpdateService.instance;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!service.enabled) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Development build — updates are off')),
      );
      return;
    }
    setState(() => _checking = true);
    final found = await service.checkNow();
    if (!mounted) return;
    setState(() => _checking = false);
    if (!found) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Zenda ${AppVersion.short} is up to date')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ??
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
    final built = AppVersion.builtAtLabel;
    final text =
        widget.compact ? AppVersion.short : 'Zenda ${AppVersion.label}';
    return ListenableBuilder(
      listenable: UpdateService.instance,
      builder: (context, _) {
        final pending = UpdateService.instance.available != null;
        return Semantics(
          button: true,
          label:
              'Installed version ${AppVersion.label}'
              '${built == null ? '' : ', built $built'}. Check for updates',
          child: InkWell(
            onTap: _check,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_checking)
                    SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: color,
                      ),
                    )
                  else
                    Icon(
                      pending
                          ? Icons.arrow_circle_up_rounded
                          : Icons.verified_outlined,
                      size: 12,
                      color: pending ? AppColors.burntOrange : color,
                    ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
