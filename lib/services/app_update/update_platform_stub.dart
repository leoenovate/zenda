/// Native (Android / iOS / desktop) side of the update service. A native app
/// cannot swap its own code, so it never reloads: it shows "Update available"
/// and opens the download link from the release manifest instead.
const bool kUpdateCanReload = false;

final Map<String, String> _session = {};

Uri manifestUri(String nativeUrl) => Uri.parse(nativeUrl);

Future<void> warmUpdate() async {}

Future<void> reloadInto(int build, {required bool bypass}) async {}

String? sessionGet(String key) => _session[key];

void sessionSet(String key, String value) => _session[key] = value;

void sessionRemove(String key) => _session.remove(key);
