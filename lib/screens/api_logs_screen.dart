import 'package:flutter/material.dart';
import '../widgets/z_loading.dart';
import 'package:intl/intl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import '../theme/terms.dart';
import '../theme/zenda_ui.dart';
import '../widgets/theme/theme_switcher.dart';

class ApiLog {
  final String id;
  final String studentId;
  final String? studentName;
  final bool success;
  final DateTime timestamp;
  final String? deviceId;
  final String? errorMessage;
  final String type; // 'fingerprint', 'authentication', etc.
  /// Optional HTTP status code, when the writer recorded one.
  final int? statusCode;

  ApiLog({
    required this.id,
    required this.studentId,
    this.studentName,
    required this.success,
    required this.timestamp,
    this.deviceId,
    this.errorMessage,
    this.type = 'authentication',
    this.statusCode,
  });

  factory ApiLog.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return ApiLog(
      id: doc.id,
      studentId: data['studentId'] ?? '',
      studentName: data['studentName'],
      success: data['success'] ?? false,
      timestamp: (data['timestamp'] as Timestamp).toDate(),
      deviceId: data['deviceId'],
      errorMessage: data['errorMessage'],
      type: data['type'] ?? 'authentication',
      statusCode: int.tryParse('${data['statusCode'] ?? ''}'),
    );
  }
}

class ApiLogsScreen extends StatefulWidget {
  const ApiLogsScreen({super.key});

  @override
  State<ApiLogsScreen> createState() => _ApiLogsScreenState();
}

class _ApiLogsScreenState extends State<ApiLogsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String _selectedFilter = 'all'; // 'all', 'success', 'failed'
  String _selectedType = 'all'; // 'all', 'fingerprint', 'authentication'

  static const _statusValues = ['all', 'success', 'failed'];
  static const _statusLabels = ['All', 'Success', 'Failed'];
  static const _typeValues = ['all', 'fingerprint', 'authentication'];
  static const _typeLabels = ['All', 'Fingerprint', 'Authentication'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('API Logs'),
        actions: const [ThemeSwitcher()],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _getLogsStream(),
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          final logs = waiting || snapshot.hasError
              ? <ApiLog>[]
              : snapshot.data?.docs
                      .map((doc) => ApiLog.fromFirestore(doc))
                      .toList() ??
                  <ApiLog>[];

          final leading = <Widget>[
            _buildHeader(context),
            const SizedBox(height: 14),
            _buildFilters(context),
            const SizedBox(height: 12),
            if (!waiting && !snapshot.hasError && logs.isNotEmpty) ...[
              ZSectionTitle('Latest calls', count: logs.length),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildStats(logs),
              ),
            ],
          ];

          Widget? state;
          if (waiting) {
            state = const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: ZLoading(),
            );
          } else if (snapshot.hasError) {
            state = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ZEmpty(
                  icon: Icons.error_outline_rounded,
                  title: 'Error loading logs',
                ),
                const SizedBox(height: 10),
                Text(
                  '${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: AppTheme.mono(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          } else if (logs.isEmpty) {
            final filtered = _selectedFilter != 'all' || _selectedType != 'all';
            state = ZEmpty(
              icon: Icons.article_outlined,
              title: 'No logs',
              action: filtered
                  ? OutlinedButton(
                      onPressed: () => setState(() {
                        _selectedFilter = 'all';
                        _selectedType = 'all';
                      }),
                      child: const Text('Show all'),
                    )
                  : null,
            );
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 640;
              final side = constraints.maxWidth > 1128
                  ? (constraints.maxWidth - 1080) / 2
                  : (compact ? 16.0 : 24.0);
              final count = leading.length + (state != null ? 1 : logs.length);
              return ListView.builder(
                padding: EdgeInsets.fromLTRB(side, compact ? 14 : 20, side, 20),
                itemCount: count,
                itemBuilder: (context, index) {
                  if (index < leading.length) return leading[index];
                  if (state != null) return state;
                  final log = logs[index - leading.length];
                  return Padding(
                    key: ValueKey(log.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _buildLogItem(log, context),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return const ZPageHeader(title: 'API logs');
  }

  Widget _buildFilters(BuildContext context) {
    final status = ZFilterChips(
      labels: _statusLabels,
      selected: _statusValues.indexOf(_selectedFilter).clamp(0, 2),
      onSelected: (i) => setState(() => _selectedFilter = _statusValues[i]),
    );
    final type = ZFilterChips(
      labels: _typeLabels,
      selected: _typeValues.indexOf(_selectedType).clamp(0, 2),
      onSelected: (i) => setState(() => _selectedType = _typeValues[i]),
    );

    Widget group(String label, Widget chips) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: zMeta(context),
              ),
            ),
            const SizedBox(height: 6),
            chips,
          ],
        );

    return ZCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Wrap(
        spacing: 24,
        runSpacing: 12,
        children: [
          group('Status', status),
          group('Type', type),
        ],
      ),
    );
  }

  /// "92 ok · 8 failed · 92%" — one line, numbers in mono.
  Widget _buildStats(List<ApiLog> logs) {
    final ok = logs.where((l) => l.success).length;
    final failed = logs.length - ok;
    final rate = logs.isEmpty ? 0 : (ok / logs.length * 100).round();
    final meta = zMeta(context);
    final numStyle = AppTheme.mono(
      fontSize: 12.5,
      color: Theme.of(context).colorScheme.onSurface,
    ).copyWith(fontWeight: FontWeight.w600);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$ok', style: numStyle),
          const TextSpan(text: ' ok · '),
          TextSpan(text: '$failed', style: numStyle),
          const TextSpan(text: ' failed · '),
          TextSpan(text: '$rate%', style: numStyle),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12.5, color: meta),
    );
  }

  Stream<QuerySnapshot> _getLogsStream() {
    Query query = _firestore
        .collection('api_logs')
        .orderBy('timestamp', descending: true)
        .limit(100);

    if (_selectedFilter != 'all') {
      query = query.where('success',
          isEqualTo: _selectedFilter == 'success');
    }

    if (_selectedType != 'all') {
      query = query.where('type', isEqualTo: _selectedType);
    }

    return query.snapshots();
  }

  /// Status tag, single hue: success = good (basalt on grey), failure = bad
  /// (white on solid orange). Shows the HTTP code when one was recorded.
  Widget _statusBadge(ApiLog log) {
    final tone = log.success ? ZTone.good : ZTone.bad;
    final code = log.statusCode;
    return ZTag(
      code != null ? '$code' : (log.success ? 'OK' : 'Failed'),
      tone: tone,
    );
  }

  /// Row: name · one meta line (type · device · id in mono) · time + status.
  Widget _buildLogItem(ApiLog log, BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final bad = ZToneColors.of(context, ZTone.bad);
    final type = log.type.isEmpty
        ? ''
        : '${log.type[0].toUpperCase()}${log.type.substring(1).toLowerCase()}';
    final ids = [
      if ((log.deviceId ?? '').isNotEmpty) log.deviceId!,
      if (log.studentId.isNotEmpty) log.studentId,
    ];

    return ZCard(
      radius: 12,
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      log.studentName ?? 'Unknown ${T.v.l(T.v.member)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: s.onSurface,
                        fontWeight: FontWeight.w500,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: type),
                          for (final id in ids) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: id,
                              style: AppTheme.mono(fontSize: 12, color: meta),
                            ),
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: meta),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    DateFormat('d MMM HH:mm:ss').format(log.timestamp),
                    style: AppTheme.mono(fontSize: 12, color: s.onSurface),
                  ),
                  const SizedBox(height: 3),
                  _statusBadge(log),
                ],
              ),
            ],
          ),
          if (log.errorMessage != null) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: bad.bg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                log.errorMessage!,
                style: AppTheme.mono(fontSize: 12, color: bad.fg),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
