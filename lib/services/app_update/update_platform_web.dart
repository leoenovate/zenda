import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web side of the update service. The heavy lifting (service-worker and
/// Cache Storage cleanup, cache-bypassing prefetch, reload) lives in the small
/// `window.zendaUpdate` helper in `web/index.html`, so it also works when the
/// Dart side is mid-teardown. Every call is guarded: a missing helper (an old
/// cached index.html) falls back to a plain `location.reload()`.
const bool kUpdateCanReload = true;

JSObject? get _helper {
  try {
    final h = globalContext['zendaUpdate'];
    return h.isA<JSObject>() ? h as JSObject : null;
  } catch (_) {
    return null;
  }
}

/// The manifest sits next to index.html, so each host checks against itself.
Uri manifestUri(String nativeUrl) => Uri.base.resolve('zenda-version.json');

/// Downloads the new bundle into the HTTP cache so the switch is instant.
Future<void> warmUpdate() async {
  final h = _helper;
  if (h == null) return;
  try {
    final p = h.callMethod<JSAny?>('warm'.toJS);
    if (p != null && p.isA<JSPromise>()) await (p as JSPromise).toDart;
  } catch (_) {}
}

/// Drops every cache that could pin the old build and loads the new one.
/// [bypass] adds a one-off `?zv=<build>` so even a stale index.html in an
/// intermediate cache cannot win (used on the second attempt).
Future<void> reloadInto(int build, {required bool bypass}) async {
  final h = _helper;
  if (h != null) {
    try {
      final p = h.callMethod<JSAny?>(
        'reload'.toJS,
        build.toString().toJS,
        bypass.toJS,
      );
      if (p != null && p.isA<JSPromise>()) await (p as JSPromise).toDart;
      return;
    } catch (_) {}
  }
  try {
    (globalContext['location'] as JSObject).callMethod<JSAny?>('reload'.toJS);
  } catch (_) {}
}

String? sessionGet(String key) {
  try {
    final v = _helper?.callMethod<JSAny?>('get'.toJS, key.toJS);
    return v != null && v.isA<JSString>() ? (v as JSString).toDart : null;
  } catch (_) {
    return null;
  }
}

void sessionSet(String key, String value) {
  try {
    _helper?.callMethod<JSAny?>('set'.toJS, key.toJS, value.toJS);
  } catch (_) {}
}

void sessionRemove(String key) {
  try {
    _helper?.callMethod<JSAny?>('del'.toJS, key.toJS);
  } catch (_) {}
}
