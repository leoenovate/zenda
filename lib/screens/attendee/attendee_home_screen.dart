import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/device.dart';
import '../../models/session.dart';
import '../../services/auth_service.dart';
import '../../services/eta_service.dart';
import '../../services/firebase_service.dart';
import '../../services/live_location_service.dart';
import '../../services/location_service.dart';
import '../../services/my_shift_service.dart';
import '../../services/shift_board_service.dart';
import '../../theme/terms.dart';
import '../../widgets/map/zenda_map.dart';
import 'attendee_parts.dart';

enum _Load { loading, ready, failed }

/// "My shift" for anyone linked to a shift (an attendee is any person on a
/// shift, not a kind of account): today's shift and my status, the map to the
/// nearest check-in point with travel time, and the opt-in "On my way" switch
/// that shares my position until I check in.
///
/// [standalone]: the home of people who sign in with ID + PIN (with sign-out).
/// Otherwise it is a page opened from a dashboard (email sign-ins).
///
/// Privacy: the position is shared only while the switch is on and the app is
/// in the foreground; sharing stops (and the shared doc is deleted) when the
/// switch goes off, when the clock-in appears, on sign-out and on dispose.
class AttendeeHomeScreen extends StatefulWidget {
  final bool standalone;
  const AttendeeHomeScreen({super.key, this.standalone = true});

  @override
  State<AttendeeHomeScreen> createState() => _AttendeeHomeScreenState();
}

class _AttendeeHomeScreenState extends State<AttendeeHomeScreen> with WidgetsBindingObserver {
  static const String _demoUid = 'demo-attendee';
  static const Duration _etaEvery = Duration(seconds: 30);
  static const Duration _publishEvery = Duration(seconds: 15);
  static const Duration _boardEvery = Duration(seconds: 60);
  static const Duration _keepFresh = Duration(minutes: 4);

  // Who is signed in (captured once so dispose / sign-out still know).
  late final String _sessionUid;
  late final String _name;
  late final String _schoolId;
  MyShiftIdentity? _identity;

  // My roster record (id + kind) — where "On my way" is shared. Taken from
  // my entry on today's shift; never changed while sharing.
  String _uid = '';
  String _kind = 'person';
  bool get _isDemo => _sessionUid == _demoUid;
  bool get _canPublish => !_isDemo && _uid.isNotEmpty && _schoolId.isNotEmpty;

  // Data.
  _Load _shiftLoad = _Load.loading;
  _Load _pointsLoad = _Load.loading;
  AttendeeShift? _shift;
  AttendeeShift? _demoShift;
  List<CheckInPoint> _points = const [];
  bool _demoPoint = false;
  bool _demoFromMe = false;
  int _loadSeq = 0;

  // Position + travel time.
  LatLng? _me;
  double? _accuracy;
  LocationProblem? _problem;
  bool _locating = true; // the first fix starts in initState
  bool _refreshing = false;
  CheckInPoint? _target;
  EtaResult? _eta;
  DateTime? _etaNetAt;
  int _etaSeq = 0;
  int _mapEpoch = 0;

  // "On my way".
  bool _sharing = false;
  bool _switchBusy = false;
  bool _restoreChecked = false;
  bool _ticking = false;
  StreamSubscription<LocationReading>? _sub;
  Timer? _boardTimer;
  DateTime? _lastPublishAt;
  LatLng? _lastPublishedPoint;

  @override
  void initState() {
    super.initState();
    final session = AuthService.currentSession;
    _sessionUid = session?.uid ?? '';
    _uid = _sessionUid;
    _kind = session?.personKind ?? 'person';
    _name = (session?.name ?? '').trim();
    _schoolId = session?.schoolId ?? '';
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _sub = null;
    _boardTimer?.cancel();
    _boardTimer = null;
    if (_sharing && _canPublish) {
      _sharing = false;
      LiveLocationService.stop(kind: _kind, personId: _uid);
    }
    _sharing = false;
    super.dispose();
  }

  /// Foreground only: pause the position stream in the background and pick
  /// it up again (with a clock-in check) when the app comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _sub?.cancel();
      _sub = null;
      _boardTimer?.cancel();
      _boardTimer = null;
    } else if (state == AppLifecycleState.resumed) {
      if (_sharing) {
        if (_sub == null) _startWatch();
        _tick();
      } else if (_me == null && _problem != null) {
        _refreshPosition();
      }
    }
  }

  // -------------------------------------------------------------------------
  // Loading
  // -------------------------------------------------------------------------

  Future<void> _load() async {
    final seq = ++_loadSeq;
    final shiftDone = _loadShift(seq);
    await Future.wait([_loadPoints(seq), _locate()]);
    if (!mounted || seq != _loadSeq) return;
    setState(_ensureDemoPoint);
    await _updateEta(force: true);
    await shiftDone;
    if (!mounted || seq != _loadSeq) return;
    await _restoreSharing();
  }

  Future<void> _loadShift(int seq) async {
    try {
      final identity = _identity ??= await MyShiftService.identity();
      final match = await MyShiftService.findToday(identity);
      AttendeeShift? found;
      if (match != null) found = AttendeeShift.fromBoard(match.board, match.entry);
      if (found == null && _isDemo) found = _demoShift ??= _buildDemoShift();
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _shift = found;
        _shiftLoad = _Load.ready;
        if (match != null && !_sharing) {
          _uid = match.entry.id;
          _kind = match.entry.kind;
        }
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        if (_isDemo) {
          _shift = _demoShift ??= _buildDemoShift();
          _shiftLoad = _Load.ready;
        } else if (_shiftLoad != _Load.ready) {
          // Keep what we had on a failed refresh; fail only the first load.
          _shiftLoad = _Load.failed;
        }
      });
    }
    if (_sharing && !_canShare) await _stopSharing();
  }

  static Future<ShiftBoard?> _safeBoard(Session session) async {
    try {
      return await ShiftBoardService.load(session);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadPoints(int seq) async {
    try {
      final devices = await FirebaseService.getDevices();
      final pts = <CheckInPoint>[
        for (final d in devices)
          if (d.hasPin && d.isActive)
            CheckInPoint(
              id: d.deviceId.isNotEmpty ? d.deviceId : (d.id ?? ''),
              name: _deviceName(d),
              point: LatLng(d.latitude!, d.longitude!),
            ),
      ];
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        // Demo: keep the synthetic point across refreshes.
        if (pts.isEmpty && _isDemo && _demoPoint) return;
        _points = pts;
        _demoPoint = false;
        _pointsLoad = _Load.ready;
        _ensureDemoPoint();
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        if (_isDemo) {
          _pointsLoad = _Load.ready;
          _ensureDemoPoint();
        } else if (_pointsLoad != _Load.ready) {
          _pointsLoad = _Load.failed;
        }
      });
    }
  }

  static String _deviceName(Device d) {
    final name = (d.deviceName ?? '').trim();
    if (name.isNotEmpty) return name;
    final place = (d.location ?? '').trim();
    return place.isNotEmpty ? place : d.deviceId;
  }

  // ------------------------------------------------------------- demo data

  /// Demo shift: starts in ~30 min, so "On my way" is worth trying.
  AttendeeShift _buildDemoShift() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, now.hour, (now.minute ~/ 5) * 5)
        .add(const Duration(minutes: 30));
    return AttendeeShift(
      name: 'Demo ${T.v.l(T.v.shift)}',
      startsAt: start,
      endsAt: start.add(const Duration(hours: 8)),
      lateAt: start.add(const Duration(minutes: 10)),
      state: CheckState.notIn,
    );
  }

  /// Demo: a check-in point ~800 m from me (or from Kigali centre until my
  /// position is known). Call inside setState.
  void _ensureDemoPoint() {
    if (!_isDemo || _pointsLoad == _Load.loading) return;
    if (_points.isNotEmpty && !_demoPoint) return; // real pins exist
    if (_demoPoint && (_demoFromMe || _me == null)) return;
    final origin = _me ?? ZendaMap.kigali;
    _points = [
      CheckInPoint(
        id: 'demo-gate',
        name: 'Main gate',
        point: const Distance().offset(origin, 800, 40),
      ),
    ];
    _demoPoint = true;
    _demoFromMe = _me != null;
  }

  // -------------------------------------------------------------------------
  // Position + travel time
  // -------------------------------------------------------------------------

  Future<void> _locate() async {
    if (mounted && !_locating) setState(() => _locating = true);
    // Draw the map at once from the last known position; the fresh fix
    // below refines it.
    if (_me == null) {
      final quick = await LocationService.lastKnown();
      if (mounted && quick != null && _me == null) {
        setState(() {
          _me = quick.point;
          _accuracy = quick.accuracy;
          _ensureDemoPoint();
        });
        if (_pointsLoad == _Load.ready) _updateEta();
      }
    }
    final r = await LocationService.current();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (r.ok) {
        _me = r.point;
        _accuracy = r.accuracy;
        _problem = null;
        _ensureDemoPoint();
      } else {
        _problem = r.problem ?? LocationProblem.error;
      }
    });
  }

  CheckInPoint? _nearestTo(LatLng me) {
    CheckInPoint? best;
    var bestMeters = double.infinity;
    for (final p in _points) {
      final m = EtaService.metersBetween(me, p.point);
      if (m < bestMeters) {
        bestMeters = m;
        best = p;
      }
    }
    return best;
  }

  /// Instant walking estimate, then (at most every 30 s, or when the target
  /// changes / [force]) the network estimate with driving.
  Future<void> _updateEta({bool force = false}) async {
    if (!mounted) return;
    final me = _me;
    final target = me == null ? null : _nearestTo(me);
    if (me == null || target == null) {
      setState(() {
        _target = null;
        _eta = null;
      });
      return;
    }
    final sameTarget = _target?.id == target.id;
    final prev = sameTarget ? _eta : null;
    final meters = EtaService.metersBetween(me, target.point);
    setState(() {
      _target = target;
      // Instant walking estimate for a new target; otherwise keep the last
      // routed estimate (and its route) until the next network update.
      if (prev == null) {
        _eta = EtaResult(meters: meters, walkSeconds: EtaService.walkingSeconds(meters));
      }
    });
    final now = DateTime.now();
    final due = force || !sameTarget || _etaNetAt == null || now.difference(_etaNetAt!) >= _etaEvery;
    if (!due) return;
    _etaNetAt = now;
    final seq = ++_etaSeq;
    final result = await EtaService.estimate(me, target.point);
    if (!mounted || seq != _etaSeq || _target?.id != target.id) return;
    setState(() => _eta = result);
  }

  /// Refresh button / settings round-trip: new fix, new estimate, refit.
  Future<void> _refreshPosition() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    await _locate();
    await _updateEta(force: true);
    await _publish(force: true);
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _mapEpoch++;
    });
  }

  Future<void> _fixLocation() async {
    final p = _problem;
    if (p == LocationProblem.serviceOff || p == LocationProblem.deniedForever) {
      await LocationService.openSettings(p!);
      // The retry happens when the app resumes.
      return;
    }
    await _refreshPosition();
  }

  // -------------------------------------------------------------------------
  // "On my way"
  // -------------------------------------------------------------------------

  /// Sharing makes sense only before check-in, on a shift that has not ended.
  bool get _canShare {
    final sh = _shift;
    return sh != null && !sh.checkedIn && !sh.ended;
  }

  Future<void> _restoreSharing() async {
    if (_restoreChecked || _shiftLoad != _Load.ready) return;
    _restoreChecked = true;
    if (!_canPublish) return;
    final on = await LiveLocationService.isSharing(kind: _kind, personId: _uid);
    if (!mounted || !on || _sharing) return;
    if (!_canShare) {
      await LiveLocationService.stop(kind: _kind, personId: _uid);
      return;
    }
    await _startSharing();
  }

  Future<void> _startSharing() async {
    if (_sharing || _switchBusy) return;
    setState(() => _switchBusy = true);
    final r = await LocationService.current();
    if (!mounted) return;
    if (!r.ok) {
      final problem = r.problem ?? LocationProblem.error;
      setState(() {
        _switchBusy = false;
        _problem = problem;
      });
      _snack(LocationService.message(problem));
      if (_canPublish) await LiveLocationService.stop(kind: _kind, personId: _uid);
      return;
    }
    setState(() {
      _switchBusy = false;
      _sharing = true;
      _me = r.point;
      _accuracy = r.accuracy;
      _problem = null;
      _ensureDemoPoint();
    });
    _startWatch();
    await _updateEta();
    await _publish(force: true);
  }

  Future<void> _stopSharing() async {
    _sub?.cancel();
    _sub = null;
    _boardTimer?.cancel();
    _boardTimer = null;
    _lastPublishAt = null;
    _lastPublishedPoint = null;
    if (mounted) {
      setState(() => _sharing = false);
    } else {
      _sharing = false;
    }
    if (_canPublish) await LiveLocationService.stop(kind: _kind, personId: _uid);
  }

  void _startWatch() {
    _sub?.cancel();
    _sub = LocationService.watch().listen(
      _onPosition,
      onError: (Object _) {
        if (!mounted || !_sharing) return;
        _stopSharing();
        _snack(LocationService.message(LocationProblem.error));
      },
    );
    _boardTimer?.cancel();
    _boardTimer = Timer.periodic(_boardEvery, (_) => _tick());
  }

  void _onPosition(LocationReading r) {
    if (!mounted || !_sharing || !r.ok) return;
    setState(() {
      _me = r.point;
      _accuracy = r.accuracy;
      _problem = null;
    });
    _afterMove();
  }

  Future<void> _afterMove() async {
    await _updateEta();
    await _publish();
  }

  /// Every 60 s while sharing: stop once the clock-in shows up (or the shift
  /// is over), and keep the shared position fresh when standing still.
  Future<void> _tick() async {
    if (!_sharing || _ticking) return;
    _ticking = true;
    try {
      final session = _shift?.session;
      if (!_isDemo && session != null) {
        final board = await _safeBoard(session);
        if (!mounted || !_sharing) return;
        final id = _identity;
        final me = board == null || id == null ? null : MyShiftService.match(board, id);
        if (me != null) setState(() => _shift = AttendeeShift.fromBoard(board!, me));
      }
      if (!_canShare) {
        await _stopSharing();
        return;
      }
      final stale = _lastPublishAt == null || DateTime.now().difference(_lastPublishAt!) >= _keepFresh;
      if (_me != null && (stale || _lastPublishedPoint != _me)) await _publish(force: true);
    } finally {
      _ticking = false;
    }
  }

  /// Writes my position + ETA (never for the demo user, never when off).
  Future<void> _publish({bool force = false}) async {
    if (!_canPublish || !_sharing || !mounted) return;
    final me = _me;
    if (me == null) return;
    final now = DateTime.now();
    if (!force && _lastPublishAt != null && now.difference(_lastPublishAt!) < _publishEvery) return;
    _lastPublishAt = now;
    _lastPublishedPoint = me;
    final eta = _eta;
    final meters = eta?.bestMeters;
    try {
      await LiveLocationService.publish(
        personId: _uid,
        kind: _kind,
        name: _name,
        schoolId: _schoolId,
        point: me,
        accuracy: _accuracy,
        deviceId: _target?.id,
        meters: meters,
        etaSeconds: eta?.bestSeconds,
      );
    } catch (_) {
      // Best effort; the next move or tick tries again.
    }
  }

  // -------------------------------------------------------------------------
  // Sign out
  // -------------------------------------------------------------------------

  Future<void> _signOut() async {
    _sub?.cancel();
    _sub = null;
    _boardTimer?.cancel();
    _boardTimer = null;
    _sharing = false;
    if (_canPublish) await LiveLocationService.stop(kind: _kind, personId: _uid);
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final myShift = 'My ${T.v.l(T.v.shift)}';
    final title = !widget.standalone || _name.isEmpty ? myShift : _name;
    // Refit when points / me appear, the route first arrives, or on Refresh.
    final mapKey = '$_mapEpoch|${_points.map((p) => p.id).join(',')}|${_me != null}|${_eta?.path != null}';
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.standalone) ...[
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout_rounded),
              onPressed: _signOut,
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: LayoutBuilder(
          builder: (context, c) {
            final hp = c.maxWidth > 600 ? (c.maxWidth - 560) / 2 : 12.0;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(hp, 12, hp, 24),
              children: [
                AttendeeTodayCard(
                  shift: _shift,
                  loading: _shiftLoad == _Load.loading,
                  failed: _shiftLoad == _Load.failed,
                  onRetry: _load,
                  showSwitch: _sharing || _canShare,
                  sharing: _sharing,
                  switchBusy: _switchBusy,
                  demo: _isDemo,
                  onSwitch: (on) => on ? _startSharing() : _stopSharing(),
                ),
                const SizedBox(height: 12),
                AttendeeMapCard(
                  loading: _pointsLoad == _Load.loading,
                  failed: _pointsLoad == _Load.failed,
                  onRetry: _load,
                  points: _points,
                  target: _target,
                  me: _me,
                  eta: _eta,
                  locating: _locating,
                  problem: _problem,
                  refreshing: _refreshing,
                  onRefresh: _refreshPosition,
                  onFixLocation: _fixLocation,
                  mapKey: mapKey,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
