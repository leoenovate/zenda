import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

/// An attendee's shared position while they are on their way.
class LiveLocation {
  final String personId;

  /// `student` | `teacher` | `worker` | `admin` | `staff`
  final String kind;
  final String name;
  final String schoolId;
  final LatLng point;
  final double? accuracy;
  final DateTime? updatedAt;

  /// Check-in point (scanner) the estimate was computed for.
  final String? deviceId;
  final double? meters;
  final int? etaSeconds;

  const LiveLocation({
    required this.personId,
    required this.kind,
    required this.name,
    required this.schoolId,
    required this.point,
    this.accuracy,
    this.updatedAt,
    this.deviceId,
    this.meters,
    this.etaSeconds,
  });

  static DateTime? _date(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  static LiveLocation? fromFirestore(Map<String, dynamic> d) {
    final lat = (d['lat'] as num?)?.toDouble();
    final lng = (d['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return LiveLocation(
      personId: (d['personId'] ?? '').toString(),
      kind: (d['kind'] ?? '').toString(),
      name: (d['name'] ?? '').toString(),
      schoolId: (d['schoolId'] ?? '').toString(),
      point: LatLng(lat, lng),
      accuracy: (d['accuracy'] as num?)?.toDouble(),
      updatedAt: _date(d['updatedAt']),
      deviceId: d['deviceId']?.toString(),
      meters: (d['meters'] as num?)?.toDouble(),
      etaSeconds: (d['etaSeconds'] as num?)?.toInt(),
    );
  }

  /// Older than this and the position is treated as gone.
  static const Duration staleAfter = Duration(minutes: 15);

  bool get isFresh =>
      updatedAt != null && DateTime.now().difference(updatedAt!) <= staleAfter;
}

/// Opt-in live location sharing ("On my way").
///
/// Privacy: an attendee shares only after turning it on, only while the app
/// is open, and the document is deleted when they stop or check in. Each
/// document also carries `expiresAt` (3 h) so stale positions are ignored
/// (and can be removed by a Firestore TTL policy on that field).
/// NOTE: Firestore rules are open in this project, so tighten
/// `live_locations` rules before relying on this for sensitive sites.
class LiveLocationService {
  LiveLocationService._();

  static final CollectionReference<Map<String, dynamic>> _col =
      FirebaseFirestore.instance.collection('live_locations');

  static String docId(String kind, String personId) => '${kind}_$personId';

  static Future<void> publish({
    required String personId,
    required String kind,
    required String name,
    required String schoolId,
    required LatLng point,
    double? accuracy,
    String? deviceId,
    double? meters,
    int? etaSeconds,
  }) {
    final now = DateTime.now();
    return _col.doc(docId(kind, personId)).set({
      'personId': personId,
      'kind': kind,
      'name': name,
      'schoolId': schoolId,
      'lat': point.latitude,
      'lng': point.longitude,
      if (accuracy != null) 'accuracy': accuracy,
      if (deviceId != null) 'deviceId': deviceId,
      if (meters != null) 'meters': meters,
      if (etaSeconds != null) 'etaSeconds': etaSeconds,
      'updatedAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(now.add(const Duration(hours: 3))),
    });
  }

  /// Stops sharing: removes the document.
  static Future<void> stop({required String kind, required String personId}) async {
    try {
      await _col.doc(docId(kind, personId)).delete();
    } catch (_) {}
  }

  /// Whether this person currently has a (fresh) shared position.
  static Future<bool> isSharing({required String kind, required String personId}) async {
    try {
      final d = await _col.doc(docId(kind, personId)).get();
      final l = d.data() == null ? null : LiveLocation.fromFirestore(d.data()!);
      return l != null && l.isFresh;
    } catch (_) {
      return false;
    }
  }

  /// Fresh shared positions for one organisation, nearest ETA first.
  static Stream<List<LiveLocation>> watchSchool(String schoolId) {
    return _col.where('schoolId', isEqualTo: schoolId).snapshots().map((snap) {
      final list = snap.docs
          .map((d) => LiveLocation.fromFirestore(d.data()))
          .whereType<LiveLocation>()
          .where((l) => l.isFresh)
          .toList();
      list.sort((a, b) => (a.etaSeconds ?? 1 << 30).compareTo(b.etaSeconds ?? 1 << 30));
      return list;
    });
  }
}
