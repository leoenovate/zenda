/// The version of the build that is running, stamped in at build time by
/// `scripts/release.ps1` through `--dart-define`s:
///
///   ZENDA_VERSION    1.2.0                 (human version, from pubspec)
///   ZENDA_BUILD      1520443               (monotonic build number)
///   ZENDA_BUILT_AT   2026-11-08T16:43:00Z  (UTC build time)
///   ZENDA_UPDATE_URL https://app.shaka.rw/zenda-version.json (native only)
///
/// A plain `flutter run` has no stamp: the build is `dev` and the update
/// service stays off, so development is never interrupted by reloads.
class AppVersion {
  AppVersion._();

  static const String version = String.fromEnvironment(
    'ZENDA_VERSION',
    defaultValue: '1.0.0',
  );

  static const int build = int.fromEnvironment('ZENDA_BUILD');

  static const String _builtAt = String.fromEnvironment('ZENDA_BUILT_AT');

  /// Where native apps read the release manifest. The web app reads the
  /// manifest next to its own `index.html` instead, so every host
  /// (production, staging, local) checks against itself.
  static const String updateUrl = String.fromEnvironment(
    'ZENDA_UPDATE_URL',
    defaultValue: 'https://app.shaka.rw/zenda-version.json',
  );

  /// True for release builds produced by the release script.
  static bool get isStamped => build > 0;

  static DateTime? get builtAt =>
      _builtAt.isEmpty ? null : DateTime.tryParse(_builtAt)?.toLocal();

  /// `v1.2.0` — short label for chips and footers.
  static String get short => 'v$version';

  /// `v1.2.0 · build 1520443` (or `· dev` for unstamped builds).
  static String get label =>
      isStamped ? 'v$version · build $build' : 'v$version · dev';

  /// `8 Nov 2026, 18:43` (local time) or null for unstamped builds.
  static String? get builtAtLabel {
    final at = builtAt;
    if (at == null) return null;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.day} ${months[at.month - 1]} ${at.year}, '
        '${two(at.hour)}:${two(at.minute)}';
  }
}
