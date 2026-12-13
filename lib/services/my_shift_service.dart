import 'auth_service.dart';
import 'firebase_service.dart';
import 'shift_board_service.dart';

/// Who "me" is on a shift roster.
///
/// Anyone linked to a shift is an attendee, whatever way they sign in:
/// ID + PIN (their worker / teacher / student record), or email (their
/// `users` record, or the teacher / worker record with the same email).
class MyShiftIdentity {
  final Set<String> ids;

  /// Preferred roster kind when the same id shows up twice (ID + PIN
  /// sign-ins know their kind).
  final String? preferredKind;

  const MyShiftIdentity(this.ids, {this.preferredKind});

  bool get isEmpty => ids.isEmpty;
}

/// My place on one of today's shifts.
class MyShiftMatch {
  final ShiftBoard board;
  final RosterEntry entry;
  const MyShiftMatch(this.board, this.entry);

  bool get ended => board.endsAt != null && DateTime.now().isAfter(board.endsAt!);
}

class MyShiftService {
  MyShiftService._();

  /// Every record id that stands for the signed-in person.
  static Future<MyShiftIdentity> identity([AuthSession? session]) async {
    final s = session ?? AuthService.currentSession;
    if (s == null) return const MyShiftIdentity({});
    final ids = <String>{};
    final uid = (s.uid ?? '').trim();
    if (uid.isNotEmpty) ids.add(uid);
    final email = (s.email ?? '').trim().toLowerCase();
    if (email.isNotEmpty) {
      try {
        for (final t in await FirebaseService.getTeachers()) {
          if (t.id != null && (t.email ?? '').trim().toLowerCase() == email) ids.add(t.id!);
        }
      } catch (_) {}
      try {
        for (final w in await FirebaseService.getWorkers()) {
          if (w.id != null && (w.email ?? '').trim().toLowerCase() == email) ids.add(w.id!);
        }
      } catch (_) {}
    }
    return MyShiftIdentity(ids, preferredKind: s.personKind);
  }

  /// My entry on [board], or null when I'm not on it.
  static RosterEntry? match(ShiftBoard board, MyShiftIdentity me) {
    if (me.isEmpty) return null;
    RosterEntry? hit;
    for (final e in board.entries) {
      if (!me.ids.contains(e.id)) continue;
      if (me.preferredKind == null || e.kind == me.preferredKind) return e;
      hit ??= e;
    }
    return hit;
  }

  /// My shift today: the first one that hasn't ended, else the last one.
  /// Null when I'm not on any of today's shifts.
  static Future<MyShiftMatch?> findToday(MyShiftIdentity me, {int limit = 6}) async {
    if (me.isEmpty) return null;
    final sessions = await FirebaseService.getSessions();
    final today = ShiftBoardService.shiftsForToday(sessions).take(limit).toList();
    final boards = await Future.wait(today.map((s) async {
      try {
        return await ShiftBoardService.load(s);
      } catch (_) {
        return null;
      }
    }));
    MyShiftMatch? last;
    for (final b in boards) {
      if (b == null) continue;
      final e = match(b, me);
      if (e == null) continue;
      final m = MyShiftMatch(b, e);
      if (!m.ended) return m;
      last = m;
    }
    return last;
  }
}
