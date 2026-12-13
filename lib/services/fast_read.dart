import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cache-first Firestore reads: show data instantly, refresh quietly.
///
/// Every read returns Firestore's local copy straight away (on-device cache,
/// persisted on Android and — with `enablePersistence()` — on the web) and
/// then asks the server in the background. Local writes land in that cache
/// immediately, so a screen re-reading after an edit already sees it. When
/// the server brings something the cache did not have (another user or a
/// scanner changed data), [changes] ticks and listening screens re-read —
/// again from the now-fresh cache, without a spinner.
///
/// The very first read of a query on a device has nothing cached yet, so it
/// waits for the server once; after that it is instant, also across restarts.
class FastRead {
  FastRead._();

  /// Ticks whenever a background refresh found newer server data.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static const String _prefsKey = 'fastread.counts.v1';
  static const Duration _refreshGap = Duration(seconds: 12);

  /// Query key → number of documents at its last server read. A key present
  /// here means the cache has been filled for that query at least once.
  static final Map<String, int> _counts = {};
  static final Map<String, DateTime> _lastRefresh = {};
  static final Map<String, int> _signatures = {};
  static final Set<String> _inFlight = {};
  static SharedPreferences? _prefs;
  static Timer? _saveTimer;
  static Timer? _notifyTimer;

  /// Turns on the on-device cache (web needs it explicitly) and loads which
  /// queries are already cached. Call once, right after Firebase starts and
  /// before any Firestore use.
  static Future<void> init() async {
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
    } catch (e) {
      debugPrint('FastRead: could not enable persistence: $e');
    }
    try {
      _prefs = await SharedPreferences.getInstance();
      for (final entry in _prefs!.getStringList(_prefsKey) ?? const []) {
        final i = entry.lastIndexOf('#');
        if (i <= 0) continue;
        final n = int.tryParse(entry.substring(i + 1));
        if (n != null) _counts[entry.substring(0, i)] = n;
      }
    } catch (_) {}
  }

  /// Cache-first replacement for `query.get()`. [label] names the collection
  /// (queries do not expose their path); filters are added automatically.
  static Future<QuerySnapshot<T>> query<T>(Query<T> query, String label) async {
    final key = '$label|${query.parameters}';
    final known = _counts[key];
    final sw = Stopwatch()..start();
    if (known != null) {
      try {
        final cached = await query.get(const GetOptions(source: Source.cache));
        // An empty cache for a query that had data means the cache was
        // cleared: fall through and wait for the server instead.
        if (cached.docs.isNotEmpty || known == 0) {
          _signatures.putIfAbsent(key, () => _signatureOf(cached));
          _refresh(query, key);
          _trace(label, 'cache', sw, cached.docs.length);
          return cached;
        }
        _trace(label, 'cache-miss', sw, cached.docs.length);
      } catch (e) {
        _trace(label, 'cache-error $e', sw, 0);
      }
    }
    final snap = await query.get();
    _remember(key, snap);
    _trace(label, 'server', sw, snap.docs.length);
    return snap;
  }

  /// Timing log, on with `?zperf=1` in the web address.
  static final bool _tracing = Uri.base.queryParameters.containsKey('zperf');

  static void _trace(String label, String source, Stopwatch sw, int docs) {
    if (!_tracing) return;
    debugPrint('[zperf] $label ← $source ${sw.elapsedMilliseconds} ms ($docs docs)');
  }

  /// Cache-first replacement for `doc.get()`.
  static Future<DocumentSnapshot<T>> doc<T>(DocumentReference<T> ref) async {
    final key = 'doc|${ref.path}';
    final sw = Stopwatch()..start();
    try {
      final cached = await ref.get(const GetOptions(source: Source.cache));
      if (cached.exists) {
        _signatures.putIfAbsent(key, () => _docSignature(cached));
        _refreshDoc(ref, key);
        _trace(ref.path, 'cache', sw, 1);
        return cached;
      }
    } catch (_) {
      // Not cached yet.
    }
    final snap = await ref.get();
    _signatures[key] = _docSignature(snap);
    _trace(ref.path, 'server', sw, snap.exists ? 1 : 0);
    return snap;
  }

  // ------------------------------------------------------------ internals

  static bool _shouldRefresh(String key) {
    if (_inFlight.contains(key)) return false;
    final last = _lastRefresh[key];
    if (last != null && DateTime.now().difference(last) < _refreshGap) {
      return false;
    }
    _inFlight.add(key);
    _lastRefresh[key] = DateTime.now();
    return true;
  }

  static void _refresh<T>(Query<T> query, String key) {
    if (!_shouldRefresh(key)) return;
    query
        .get(const GetOptions(source: Source.server))
        .then((snap) => _remember(key, snap))
        .catchError((Object e) {
          debugPrint('FastRead: background refresh failed for $key: $e');
        })
        .whenComplete(() => _inFlight.remove(key));
  }

  static void _refreshDoc<T>(DocumentReference<T> ref, String key) {
    if (!_shouldRefresh(key)) return;
    ref
        .get(const GetOptions(source: Source.server))
        .then((snap) {
          final sig = _docSignature(snap);
          if (_signatures[key] != sig) {
            _signatures[key] = sig;
            _notify();
          }
        })
        .catchError((Object e) {
          debugPrint('FastRead: background refresh failed for $key: $e');
        })
        .whenComplete(() => _inFlight.remove(key));
  }

  static void _remember<T>(String key, QuerySnapshot<T> snap) {
    if (snap.metadata.isFromCache) return; // offline: nothing new learned
    _lastRefresh[key] = DateTime.now();
    final sig = _signatureOf(snap);
    final previous = _signatures[key];
    _signatures[key] = sig;
    if (_counts[key] != snap.docs.length) {
      _counts[key] = snap.docs.length;
      _scheduleSave();
    }
    if (previous != null && previous != sig) _notify();
  }

  static int _signatureOf<T>(QuerySnapshot<T> snap) =>
      Object.hashAll(snap.docs.map((d) => '${d.id}:${d.data()}'));

  static int _docSignature<T>(DocumentSnapshot<T> snap) =>
      Object.hash(snap.exists, '${snap.data()}');

  /// Coalesce bursts (a dashboard refreshes ~10 queries at once).
  static void _notify() {
    _notifyTimer?.cancel();
    _notifyTimer = Timer(const Duration(milliseconds: 250), () {
      changes.value++;
    });
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), () {
      final list = _counts.entries.map((e) => '${e.key}#${e.value}').toList();
      _prefs?.setStringList(_prefsKey, list);
    });
  }
}
