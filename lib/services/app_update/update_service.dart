import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'app_version.dart';
import 'update_platform_stub.dart'
    if (dart.library.js_interop) 'update_platform_web.dart'
    as platform;

/// A release published in `zenda-version.json` (written by
/// `scripts/release.ps1` next to index.html on Cloudflare).
class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.build,
    this.builtAt,
    this.notes,
    this.url,
  });

  final String version;
  final int build;
  final DateTime? builtAt;
  final String? notes;

  /// Native only: where the new installer is downloaded from.
  final String? url;

  static ReleaseInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final build = json['build'];
    final version = json['version'];
    if (build is! num || build <= 0 || version is! String) return null;
    final builtAt = json['builtAt'];
    return ReleaseInfo(
      version: version,
      build: build.toInt(),
      builtAt: builtAt is String ? DateTime.tryParse(builtAt)?.toLocal() : null,
      notes: json['notes'] is String ? json['notes'] as String : null,
      url: json['url'] is String ? json['url'] as String : null,
    );
  }
}

/// Over-the-air updates.
///
/// Web (the main channel, served from Cloudflare): every release has its own
/// build number. The app reads `zenda-version.json` (never cached) and, as
/// soon as a different build is live, downloads it in the background and
/// switches to it at the next safe moment:
///   * at start-up / when the app is reopened — immediately;
///   * when the user comes back to the tab or app — immediately;
///   * when the user navigates (sidebar, bottom bar, a page opens or closes,
///     a dialog closes) — the reload lands on the section they picked;
///   * after a short idle period while nothing is being typed.
/// It never switches while a dialog or bottom sheet is open, so half-filled
/// forms are not lost. A reload that does not take (stale proxy, odd cache)
/// is retried with a cache-bypassing URL, then left to a manual "Reload"
/// button instead of looping.
///
/// Native (Android): a native app cannot replace its own code, so when a newer
/// build is published it shows "Update available" with a one-tap download.
class UpdateService extends ChangeNotifier with WidgetsBindingObserver {
  UpdateService._();

  static final UpdateService instance = UpdateService._();

  static const Duration _checkEvery = Duration(seconds: 60);
  static const Duration _minGap = Duration(seconds: 4);
  static const Duration _navCheckGap = Duration(seconds: 5);
  static const Duration _idleBeforeSwitch = Duration(seconds: 45);
  static const int _maxAttempts = 3;
  static const String _attemptKey = 'zenda.update.attempt';
  static const String _resumeKey = 'zenda.update.resume';

  /// Register with `MaterialApp.navigatorObservers`.
  final NavigatorObserver navigatorObserver = _UpdateNavigatorObserver();

  bool _started = false;
  bool _checking = false;
  bool _applying = false;
  bool _foreground = true;
  bool _dismissed = false;
  DateTime? _lastCheck;
  DateTime _lastActivity = DateTime.now();
  int _popups = 0;
  int? _warmed;
  int? _blockedBuild;
  Timer? _timer;
  ReleaseInfo? _available;
  String? _shell;
  String? _section;

  /// Updates only run for builds made by the release script.
  bool get enabled => AppVersion.isStamped;

  /// Web reloads in place; native opens the installer.
  bool get canSwitchInPlace => platform.kUpdateCanReload;

  /// A different build is live and not yet running.
  ReleaseInfo? get available => _available;

  /// The switch is in progress (the "Updating…" veil is up).
  bool get applying => _applying;

  /// Automatic switching gave up for this build (shows a manual button).
  bool get stuck => _available != null && _available!.build == _blockedBuild;

  /// Whether the "update ready" pill should show.
  bool get showPrompt => _available != null && !_applying && !_dismissed;

  /// Starts checking. Safe to call more than once.
  void start() {
    if (_started || !enabled) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    _settleLastAttempt();
    unawaited(_checkAndMaybeApply(immediate: true));
    _timer = Timer.periodic(_checkEvery, (_) => _tick());
  }

  // ---------------------------------------------------------------- checks

  /// Fetches the manifest. Returns the release that differs from the running
  /// build (web) or is newer than it (native), or null when up to date.
  Future<ReleaseInfo?> check({bool force = false}) async {
    if (!enabled) return null;
    final last = _lastCheck;
    if (_checking ||
        (!force && last != null && DateTime.now().difference(last) < _minGap)) {
      return _available;
    }
    _checking = true;
    _lastCheck = DateTime.now();
    try {
      final base = platform.manifestUri(AppVersion.updateUrl);
      final uri = base.replace(
        queryParameters: {
          ...base.queryParameters,
          't': DateTime.now().millisecondsSinceEpoch.toString(),
        },
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return _available;
      final Object? json;
      try {
        json = jsonDecode(res.body);
      } on FormatException {
        // A host without a manifest answers with index.html.
        return _available;
      }
      if (json is! Map) return _available;
      final release = ReleaseInfo.fromJson(
        canSwitchInPlace ? (json['web'] ?? json) : json['android'],
      );
      final differs =
          release != null &&
          (canSwitchInPlace
              ? release.build != AppVersion.build
              : release.build > AppVersion.build);
      final next = differs ? release : null;
      if (next?.build != _available?.build) {
        _available = next;
        _dismissed = false;
        notifyListeners();
      }
      if (next != null && canSwitchInPlace && _warmed != next.build) {
        _warmed = next.build;
        unawaited(platform.warmUpdate());
      }
      return next;
    } catch (e) {
      debugPrint('Update check failed: $e');
      return _available;
    } finally {
      _checking = false;
    }
  }

  Future<void> _checkAndMaybeApply({bool immediate = false}) async {
    final release = await check(force: immediate);
    if (release == null || !canSwitchInPlace) return;
    if (immediate) {
      _applyWhenSafe();
    } else if (_isIdle) {
      _applyWhenSafe(requireNoTyping: true);
    }
  }

  void _tick() {
    if (!_foreground || _applying) return;
    unawaited(_checkAndMaybeApply());
  }

  /// "Check for updates" from the version tag. Returns true if an update was
  /// found (and is being applied / offered).
  Future<bool> checkNow() async {
    final release = await check(force: true);
    if (release == null) return false;
    _dismissed = false;
    await apply();
    return true;
  }

  // ------------------------------------------------------------- switching

  bool get _isIdle =>
      DateTime.now().difference(_lastActivity) >= _idleBeforeSwitch;

  bool _isTyping() {
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    return focused is EditableText;
  }

  void _applyWhenSafe({bool requireNoTyping = false}) {
    if (_available == null || _applying || stuck) return;
    if (_popups > 0) return;
    if (requireNoTyping && _isTyping()) return;
    unawaited(apply());
  }

  /// Switches to the available build now (web) or opens the installer
  /// (native). Called automatically at safe moments, or from the UI.
  Future<void> apply({bool manual = false}) async {
    final release = _available;
    if (release == null || _applying) return;

    if (!canSwitchInPlace) {
      final url = release.url;
      if (url != null) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
      return;
    }

    final attempts = _attemptsFor(release.build);
    if (attempts >= _maxAttempts && !manual) {
      _blockedBuild = release.build;
      notifyListeners();
      return;
    }
    platform.sessionSet(_attemptKey, '${release.build}:${attempts + 1}');
    if (_shell != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      platform.sessionSet(_resumeKey, '$_shell|${_section ?? ''}|$now');
    }

    _applying = true;
    notifyListeners();
    // Let the "Updating…" veil paint before the page goes away.
    await Future<void>.delayed(const Duration(milliseconds: 220));
    await platform.reloadInto(release.build, bypass: attempts >= 1 || manual);

    // Still here a few seconds later? The reload was blocked; allow a retry.
    Timer(const Duration(seconds: 8), () {
      if (!_applying) return;
      _applying = false;
      notifyListeners();
    });
  }

  /// Hides the pill until the next new build (it still switches on the next
  /// navigation).
  void dismiss() {
    _dismissed = true;
    notifyListeners();
  }

  int _attemptsFor(int build) {
    final raw = platform.sessionGet(_attemptKey);
    if (raw == null) return 0;
    final parts = raw.split(':');
    if (parts.length != 2 || int.tryParse(parts[0]) != build) return 0;
    return int.tryParse(parts[1]) ?? 0;
  }

  /// After a reload: forget the attempt counter once the target is running,
  /// or remember that the switch did not take.
  void _settleLastAttempt() {
    final raw = platform.sessionGet(_attemptKey);
    if (raw == null) return;
    final target = int.tryParse(raw.split(':').first);
    if (target == AppVersion.build) {
      platform.sessionRemove(_attemptKey);
    } else if (target != null && _attemptsFor(target) >= _maxAttempts) {
      _blockedBuild = target;
    }
  }

  // ------------------------------------------------------------- navigation

  /// Called by the dashboard shells when a section is opened. If a new build
  /// is waiting, the app switches now and reopens [section] on the new build.
  void navigated(String shell, String section) {
    _shell = shell;
    _section = section;
    _navigationHappened();
  }

  /// Navigation is a safe moment: switch if a build is waiting, otherwise
  /// look for one (at most every [_navCheckGap]) and switch when it arrives.
  void _navigationHappened() {
    _activity();
    if (!enabled) return;
    if (_available != null) {
      _applyWhenSafe();
      return;
    }
    final last = _lastCheck;
    if (last == null || DateTime.now().difference(last) >= _navCheckGap) {
      unawaited(
        check().then((release) {
          if (release != null && canSwitchInPlace) _applyWhenSafe();
        }),
      );
    }
  }

  /// The section a shell should open after an update reload (consumed once).
  String? takeResumeSection(String shell) {
    final raw = platform.sessionGet(_resumeKey);
    if (raw == null) return null;
    final parts = raw.split('|');
    if (parts.length != 3 || parts[0] != shell) return null;
    platform.sessionRemove(_resumeKey);
    // Only honour a resume written by a reload that just happened.
    final at = int.tryParse(parts[2]) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - at;
    if (age < 0 || age > const Duration(minutes: 2).inMilliseconds) return null;
    _shell = shell;
    _section = parts[1].isEmpty ? null : parts[1];
    return _section;
  }

  void _onRoutesChanged() {
    _activity();
    // Wait for the route animation to settle the stack first.
    WidgetsBinding.instance.addPostFrameCallback((_) => _navigationHappened());
  }

  // ------------------------------------------------------------- lifecycle

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && !wasForeground) {
      _activity();
      // Coming back to the app counts as reopening it: switch right away.
      unawaited(_checkAndMaybeApply(immediate: true));
    }
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerScrollEvent) _activity();
  }

  bool _onKey(KeyEvent event) {
    _activity();
    return false;
  }

  void _activity() => _lastActivity = DateTime.now();

  @override
  void dispose() {
    _timer?.cancel();
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
    super.dispose();
  }
}

/// Counts open dialogs/sheets (never switch under them) and reports page
/// changes as navigation.
class _UpdateNavigatorObserver extends NavigatorObserver {
  UpdateService get _s => UpdateService.instance;

  void _added(Route<dynamic>? route) {
    if (route is PopupRoute) _s._popups++;
  }

  void _removed(Route<dynamic>? route) {
    if (route is PopupRoute && _s._popups > 0) _s._popups--;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _added(route);
    _s._onRoutesChanged();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _removed(route);
    _s._onRoutesChanged();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _removed(route);
    _s._onRoutesChanged();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _removed(oldRoute);
    _added(newRoute);
    _s._onRoutesChanged();
  }
}
