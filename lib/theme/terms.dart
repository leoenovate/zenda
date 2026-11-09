import 'package:flutter/foundation.dart';

import '../services/firebase_service.dart';

/// Kind of organisation using Zenda. Drives the vocabulary on screen only —
/// Firestore collections and field names never change (`schools`,
/// `students`, `teachers`, `classes`, `sessions`, `parents`… stay as-is).
enum OrgType { general, mining, business, school }

/// One vocabulary preset. Every user-visible word for a domain concept comes
/// from here, so the app reads naturally for a mine, a business or a school.
///
/// Data model → general wording:
///   School   → Organisation        Student → Member
///   Teacher  → Supervisor          Worker  → Worker
///   Class    → Team                Session → Shift
///   Parent   → Emergency contact   Time off → Leave
class Vocab {
  final OrgType type;
  final String typeLabel;

  final String org, orgs; // School(s)
  final String member, members; // Student(s)
  final String lead, leads; // Teacher(s)
  final String worker, workers; // Worker(s)
  final String admin, admins; // School admin(s)
  final String group, groups; // Class(es)
  final String shift, shifts; // Session(s)
  final String contact, contacts; // Parent(s) / guardians
  final String leave; // Time off
  final String people; // Everyone

  const Vocab({
    required this.type,
    required this.typeLabel,
    required this.org,
    required this.orgs,
    required this.member,
    required this.members,
    required this.lead,
    required this.leads,
    required this.worker,
    required this.workers,
    required this.admin,
    required this.admins,
    required this.group,
    required this.groups,
    required this.shift,
    required this.shifts,
    required this.contact,
    required this.contacts,
    required this.leave,
    this.people = 'People',
  });

  static const general = Vocab(
    type: OrgType.general,
    typeLabel: 'General organisation',
    org: 'Organisation', orgs: 'Organisations',
    member: 'Member', members: 'Members',
    lead: 'Supervisor', leads: 'Supervisors',
    worker: 'Worker', workers: 'Workers',
    admin: 'Manager', admins: 'Managers',
    group: 'Team', groups: 'Teams',
    shift: 'Shift', shifts: 'Shifts',
    contact: 'Emergency contact', contacts: 'Emergency contacts',
    leave: 'Leave',
  );

  static const mining = Vocab(
    type: OrgType.mining,
    typeLabel: 'Mining',
    org: 'Site', orgs: 'Sites',
    member: 'Miner', members: 'Miners',
    lead: 'Shift supervisor', leads: 'Shift supervisors',
    worker: 'Worker', workers: 'Workers',
    admin: 'Site manager', admins: 'Site managers',
    group: 'Crew', groups: 'Crews',
    shift: 'Shift', shifts: 'Shifts',
    contact: 'Next of kin', contacts: 'Next of kin',
    leave: 'Leave',
  );

  static const business = Vocab(
    type: OrgType.business,
    typeLabel: 'Business',
    org: 'Branch', orgs: 'Branches',
    member: 'Employee', members: 'Employees',
    lead: 'Team lead', leads: 'Team leads',
    worker: 'Worker', workers: 'Workers',
    admin: 'Manager', admins: 'Managers',
    group: 'Department', groups: 'Departments',
    shift: 'Shift', shifts: 'Shifts',
    contact: 'Emergency contact', contacts: 'Emergency contacts',
    leave: 'Leave',
  );

  static const school = Vocab(
    type: OrgType.school,
    typeLabel: 'School',
    org: 'School', orgs: 'Schools',
    member: 'Student', members: 'Students',
    lead: 'Teacher', leads: 'Teachers',
    worker: 'Worker', workers: 'Workers',
    admin: 'School admin', admins: 'School admins',
    group: 'Class', groups: 'Classes',
    shift: 'Session', shifts: 'Sessions',
    contact: 'Parent', contacts: 'Parents',
    leave: 'Time off',
  );

  static const all = [general, mining, business, school];

  static Vocab forType(OrgType t) => all.firstWhere((v) => v.type == t);

  /// Lower-case helpers for running text: `T.v.l(T.v.members)` → "members".
  String l(String word) => word.toLowerCase();
}

/// Global vocabulary holder. Read words with `T.v.members`, `T.v.org`…
/// The app root listens to [T.instance] and rebuilds when the organisation
/// type changes in System settings.
class T extends ChangeNotifier {
  T._();
  static final T instance = T._();

  Vocab _v = Vocab.general;

  /// Current vocabulary.
  static Vocab get v => instance._v;

  static OrgType parse(String? s) => OrgType.values.firstWhere(
    (t) => t.name == (s ?? '').trim().toLowerCase(),
    orElse: () => OrgType.general,
  );

  void set(OrgType type) {
    final next = Vocab.forType(type);
    if (identical(next, _v)) return;
    _v = next;
    notifyListeners();
  }

  /// Loads the organisation type from `system/config` (settings.organizationType).
  /// Falls back to the general vocabulary if it is missing or unreadable.
  Future<void> load() async {
    try {
      final config = await FirebaseService.getSystemConfig();
      set(parse(config.organizationType));
    } catch (_) {
      // keep general
    }
  }
}
