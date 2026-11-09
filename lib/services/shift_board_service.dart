import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/session.dart';
import 'role_constants.dart';

/// Where a person stands for the current shift.
enum CheckState { onSite, late, notIn }

/// One expected person on a shift, with their clock-in (if any).
class RosterEntry {
  final String id;

  /// `student` | `teacher` | `worker` | `admin` | `staff`
  final String kind;
  final String name;

  /// Role / job label ("Driller", "Supervisor"), when known.
  final String? role;
  final String? phone;

  /// Employee / registration number shown in mono.
  final String? code;
  final DateTime? clockIn;
  final CheckState state;
  final String? deviceId;

  /// Minutes after the late cut-off (only for [CheckState.late]).
  final int? minutesLate;

  const RosterEntry({
    required this.id,
    required this.kind,
    required this.name,
    required this.state,
    this.role,
    this.phone,
    this.code,
    this.clockIn,
    this.deviceId,
    this.minutesLate,
  });
}

/// Today's view of one shift: window, cut-offs and everyone expected.
class ShiftBoard {
  final Session session;
  final DateTime day;
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// Clock-ins after this count as late (falls back to [startsAt]).
  final DateTime? lateAt;
  final List<RosterEntry> entries;

  const ShiftBoard({
    required this.session,
    required this.day,
    required this.entries,
    this.startsAt,
    this.endsAt,
    this.lateAt,
  });

  int get onSite => entries.where((e) => e.state == CheckState.onSite).length;
  int get late => entries.where((e) => e.state == CheckState.late).length;
  int get notIn => entries.where((e) => e.state == CheckState.notIn).length;
  int get total => entries.length;

  /// Clock-ins in time order (for the shift rail and "last check-ins").
  List<RosterEntry> get clockIns =>
      entries.where((e) => e.clockIn != null).toList()
        ..sort((a, b) => a.clockIn!.compareTo(b.clockIn!));

  List<RosterEntry> get missing =>
      entries.where((e) => e.state == CheckState.notIn).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  bool get isRunning {
    final now = DateTime.now();
    return (startsAt == null || !now.isBefore(startsAt!)) &&
        (endsAt == null || now.isBefore(endsAt!));
  }
}

/// Read-only service behind the "Now" and shift roster screens.
///
/// Mirrors the attendance server (zenda-api-v2 `session-attendance.js`):
/// the same "occurs today" rule, the same "who belongs to a shift" rule,
/// and the per-person `attendanceHistory` entries it writes
/// (`{date: 'YYYY-MM-DDT00:00:00.000', status, timestamp, sessionId, deviceId}`).
class ShiftBoardService {
  ShiftBoardService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static String dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Same rule as the server's `occursOn`.
  static bool occursOn(Session s, DateTime day) {
    final start = DateTime(s.date.year, s.date.month, s.date.day);
    final d = DateTime(day.year, day.month, day.day);
    if (d.isBefore(start)) return false;
    switch (s.recurrence.toLowerCase()) {
      case 'none':
      case '':
        final end = DateTime(s.endDate.year, s.endDate.month, s.endDate.day);
        return !d.isAfter(end);
      case 'daily':
        return true;
      case 'weekly':
        return d.weekday == start.weekday;
      case 'monthly':
        return d.day == start.day;
      case 'yearly':
        return d.month == start.month && d.day == start.day;
      default:
        return d == start;
    }
  }

  static DateTime? _at(DateTime day, String? hhmm) {
    if (hhmm == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hhmm.trim());
    if (m == null) return null;
    return DateTime(day.year, day.month, day.day, int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  /// Active shifts happening [now]'s day, best first: the one whose window
  /// contains now, then the nearest start (same scoring as the server).
  static List<Session> shiftsForToday(List<Session> sessions, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = sessions
        .where((s) => s.isActive && occursOn(s, n) && !s.isSkipped(n))
        .toList();
    int score(Session s) {
      final t = s.effectiveTimesFor(n);
      final start = _at(n, t.startTime);
      final end = _at(n, t.endTime);
      final inWindow = (start == null || !n.isBefore(start.subtract(const Duration(hours: 1)))) &&
          (end == null || !n.isAfter(end));
      final distance = start == null ? 0 : n.difference(start).inMinutes.abs();
      return (inWindow ? 0 : 100000) + distance;
    }

    today.sort((a, b) => score(a).compareTo(score(b)));
    return today;
  }

  /// Builds the board for [session] on [now]'s day.
  static Future<ShiftBoard> load(Session session, {DateTime? now}) async {
    final n = now ?? DateTime.now();
    final times = session.effectiveTimesFor(n);
    final startsAt = _at(n, times.startTime);
    var endsAt = _at(n, times.endTime);
    // Overnight shift (e.g. 22:00–06:00): the end is on the next day.
    if (startsAt != null && endsAt != null && !endsAt.isAfter(startsAt)) {
      endsAt = endsAt.add(const Duration(days: 1));
    }
    var lateAt = _at(n, times.lateTime) ?? startsAt;
    if (lateAt != null && startsAt != null && lateAt.isBefore(startsAt)) {
      lateAt = lateAt.add(const Duration(days: 1));
    }
    final key = dateKey(n);

    final people = await _expectedPeople(session);
    final entries = <RosterEntry>[];
    for (final p in people.values) {
      final hit = _todayEntry(p.data, key, session.id ?? '');
      DateTime? clockIn;
      String? deviceId;
      var state = CheckState.notIn;
      int? minutesLate;
      if (hit != null) {
        clockIn = _parseTime(hit['timestamp']) ?? _parseTime(hit['date']);
        deviceId = hit['deviceId']?.toString();
        final status = (hit['status'] ?? '').toString().toLowerCase();
        final isLate = status == 'late' ||
            (clockIn != null && lateAt != null && clockIn.isAfter(lateAt));
        state = isLate ? CheckState.late : CheckState.onSite;
        if (isLate && clockIn != null && lateAt != null) {
          minutesLate = clockIn.difference(lateAt).inMinutes.clamp(0, 24 * 60);
        }
      }
      entries.add(RosterEntry(
        id: p.id,
        kind: p.kind,
        name: (p.data['name'] ?? p.data['email'] ?? 'Unnamed').toString(),
        role: _roleLabel(p),
        phone: (p.data['phone'] ?? p.data['fatherPhone'] ?? p.data['motherPhone'])?.toString(),
        code: (p.data['employeeId'] ?? p.data['registrationNumber'] ?? p.data['studentId'])?.toString(),
        clockIn: clockIn,
        deviceId: deviceId,
        state: state,
        minutesLate: minutesLate,
      ));
    }
    entries.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return ShiftBoard(
      session: session,
      day: DateTime(n.year, n.month, n.day),
      startsAt: startsAt,
      endsAt: endsAt,
      lateAt: lateAt,
      entries: entries,
    );
  }

  // --------------------------------------------------------------- helpers

  static String? _roleLabel(_Person p) {
    final role = p.data['role']?.toString();
    if (p.roleName != null && p.roleName!.isNotEmpty) return p.roleName;
    if (p.kind == AuthRoles.kindWorker && role != null && role.isNotEmpty) return role;
    if (p.kind == 'student') return null;
    return AuthRoles.kindLabel(p.kind);
  }

  static Map<String, dynamic>? _todayEntry(Map<String, dynamic> data, String key, String sessionId) {
    final history = data['attendanceHistory'];
    if (history is! List) return null;
    Map<String, dynamic>? any;
    for (final h in history) {
      if (h is! Map) continue;
      final date = (h['date'] ?? '').toString();
      if (!date.startsWith(key)) continue;
      final m = Map<String, dynamic>.from(h);
      if ((m['sessionId'] ?? '').toString() == sessionId) return m;
      any ??= m; // the server allows one check-in per person per day
    }
    return any;
  }

  static DateTime? _parseTime(dynamic v) {
    if (v == null) return null;
    if (v is Timestamp) return v.toDate();
    final t = DateTime.tryParse(v.toString());
    return t?.toLocal();
  }

  static Future<Map<String, _Person>> _expectedPeople(Session s) async {
    final out = <String, _Person>{};
    void add(String kind, DocumentSnapshot<Map<String, dynamic>> doc, {String? roleName}) {
      final data = doc.data();
      if (data == null) return;
      if (data['isActive'] == false) return;
      out.putIfAbsent('$kind:${doc.id}', () => _Person(doc.id, kind, data, roleName));
    }

    String collectionFor(String kind) {
      switch (kind) {
        case AuthRoles.kindTeacher:
          return 'teachers';
        case AuthRoles.kindWorker:
          return 'workers';
        case 'student':
          return 'students';
        default:
          return 'users';
      }
    }

    // 1. Individually picked attendees.
    final byKind = <String, List<String>>{};
    for (final a in s.attendees) {
      if (a.id.isEmpty) continue;
      byKind.putIfAbsent(a.kind, () => []).add(a.id);
    }
    for (final entry in byKind.entries) {
      for (final chunk in _chunks(entry.value, 10)) {
        final snap = await _db
            .collection(collectionFor(entry.key))
            .where(FieldPath.documentId, whereIn: chunk)
            .get();
        for (final d in snap.docs) {
          add(entry.key == AuthRoles.kindStaff ? AuthRoles.kindStaff : entry.key, d);
        }
      }
    }

    // 2. Members linked to the shift or to one of its teams.
    if (s.id != null) {
      final members = await _db.collection('students').where('sessionIds', arrayContains: s.id).get();
      for (final d in members.docs) {
        add('student', d);
      }
    }
    for (final chunk in _chunks(s.classIds.where((c) => c.isNotEmpty).toList(), 10)) {
      final snap = await _db.collection('students').where('classId', whereIn: chunk).get();
      for (final d in snap.docs) {
        add('student', d);
      }
    }

    // 3. Whole roles (built-in kinds or custom roles by name / key / id).
    if (s.audienceRoles.isNotEmpty) {
      final keys = s.audienceRoles.map((r) => r.toLowerCase().trim()).toSet();
      Future<void> addKind(String kind, String collection, {String? userRole}) async {
        Query<Map<String, dynamic>> q = _db.collection(collection).where('schoolId', isEqualTo: s.schoolId);
        if (userRole != null) q = q.where('role', isEqualTo: userRole);
        final snap = await q.get();
        for (final d in snap.docs) {
          add(kind, d);
        }
      }

      if (keys.contains(AuthRoles.kindTeacher)) await addKind(AuthRoles.kindTeacher, 'teachers');
      if (keys.contains(AuthRoles.kindWorker)) await addKind(AuthRoles.kindWorker, 'workers');
      if (keys.contains(AuthRoles.kindAdmin)) {
        await addKind(AuthRoles.kindAdmin, 'users', userRole: AuthRoles.admin);
        await addKind(AuthRoles.kindAdmin, 'users', userRole: AuthRoles.schoolAdmin);
      }
      if (keys.contains(AuthRoles.kindStaff)) await addKind(AuthRoles.kindStaff, 'users', userRole: AuthRoles.staff);

      // Custom roles.
      final roles = await _db.collection('roles').where('schoolId', isEqualTo: s.schoolId).get();
      final matched = <String, String>{}; // roleId -> name
      for (final r in roles.docs) {
        final data = r.data();
        final name = (data['name'] ?? '').toString();
        final audienceKey = (data['audienceKey'] ?? '').toString().toLowerCase();
        if (keys.contains(r.id.toLowerCase()) ||
            keys.contains(name.toLowerCase()) ||
            (audienceKey.isNotEmpty && keys.contains(audienceKey))) {
          matched[r.id] = name;
        }
      }
      for (final chunk in _chunks(matched.keys.toList(), 10)) {
        for (final c in const [('teachers', AuthRoles.kindTeacher), ('workers', AuthRoles.kindWorker), ('users', AuthRoles.kindStaff)]) {
          final snap = await _db.collection(c.$1).where('roleId', whereIn: chunk).get();
          for (final d in snap.docs) {
            add(c.$2, d, roleName: matched[d.data()['roleId']]);
          }
        }
      }
    }
    return out;
  }

  static Iterable<List<T>> _chunks<T>(List<T> items, int size) sync* {
    for (var i = 0; i < items.length; i += size) {
      yield items.sublist(i, i + size > items.length ? items.length : i + size);
    }
  }
}

class _Person {
  final String id;
  final String kind;
  final Map<String, dynamic> data;
  final String? roleName;
  const _Person(this.id, this.kind, this.data, this.roleName);
}
