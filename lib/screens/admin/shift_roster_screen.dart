import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/session.dart';
import '../../services/shift_board_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';
import '../../widgets/shift/shift_rail.dart';

final _hm = DateFormat('HH:mm');

/// Today's roster for one shift: who is on site, late or not in yet.
///
/// Read-only (data from [ShiftBoardService.load]). Pull down, or use the
/// refresh button with a mouse, to reload.
class ShiftRosterScreen extends StatefulWidget {
  final Session session;

  /// Opens the shift's edit form. When set, the "no one expected" empty
  /// state offers it as the next step.
  final VoidCallback? onEditShift;

  const ShiftRosterScreen({super.key, required this.session, this.onEditShift});

  @override
  State<ShiftRosterScreen> createState() => _ShiftRosterScreenState();
}

class _ShiftRosterScreenState extends State<ShiftRosterScreen> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  final _search = TextEditingController();

  ShiftBoard? _board;
  Object? _error;
  DateTime _now = DateTime.now();

  /// 0 = all, 1 = on site, 2 = late, 3 = not in.
  int _filter = 0;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    try {
      final board = await ShiftBoardService.load(widget.session, now: now);
      if (!mounted) return;
      setState(() {
        _board = board;
        _now = now;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_board != null) {
        // Keep the roster on screen; just say the refresh failed.
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text("Couldn't refresh")));
        return;
      }
      setState(() => _error = e);
    }
  }

  void _refresh() => _refreshKey.currentState?.show();

  void _showAll() {
    _search.clear();
    setState(() {
      _filter = 0;
      _query = '';
    });
  }

  void _editShift() {
    Navigator.of(context).pop();
    widget.onEditShift?.call();
  }

  List<RosterEntry> _visible(ShiftBoard b) {
    Iterable<RosterEntry> list = b.entries;
    switch (_filter) {
      case 1:
        list = list.where((e) => e.state == CheckState.onSite);
      case 2:
        list = list.where((e) => e.state == CheckState.late);
      case 3:
        list = list.where((e) => e.state == CheckState.notIn);
    }
    if (_query.isNotEmpty) {
      list = list.where((e) =>
          e.name.toLowerCase().contains(_query) ||
          (e.code ?? '').toLowerCase().contains(_query));
    }
    final out = list.toList();
    // On site / late read as an arrival log: earliest clock-in first.
    if (_filter == 1 || _filter == 2) {
      out.sort((a, b) => (a.clockIn ?? _now).compareTo(b.clockIn ?? _now));
    }
    return out;
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final name = (widget.session.name ?? '').trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          name.isEmpty ? T.v.shift : name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          const _DayTag('Today'),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        key: _refreshKey,
        onRefresh: _load,
        child: LayoutBuilder(
          builder: (context, c) {
            final hp = c.maxWidth > 760 ? (c.maxWidth - 720) / 2 : 12.0;
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hp, 12, hp, 10),
                  sliver: SliverList.list(
                    children: [
                      _header(),
                      const SizedBox(height: 10),
                      _searchField(),
                      const SizedBox(height: 10),
                      _chips(),
                    ],
                  ),
                ),
                _list(hp),
              ],
            );
          },
        ),
      ),
    );
  }

  /// "06:00–14:00 · late after 06:10" (+ the shift rail once loaded).
  Widget _header() {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    final t = widget.session.effectiveTimesFor(_now);
    final start = clean(t.startTime);
    final end = clean(t.endTime);
    final late = clean(t.lateTime) ?? start;

    final spans = <InlineSpan>[];
    if (start != null || end != null) {
      final window = start != null && end != null ? '$start–$end' : (start ?? 'until $end');
      spans.add(TextSpan(text: window, style: AppTheme.mono(fontSize: 13.5, color: s.onSurface)));
    }
    if (late != null) {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: '  ·  '));
      spans.add(const TextSpan(text: 'late after '));
      spans.add(TextSpan(text: late, style: AppTheme.mono(fontSize: 13, color: meta)));
    }
    if (spans.isEmpty) spans.add(const TextSpan(text: 'All day'));

    final line = Text.rich(
      TextSpan(style: TextStyle(fontSize: 13, color: meta), children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final board = _board;
    if (board == null) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: line);
    }
    return ZCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          line,
          const SizedBox(height: 4),
          ShiftRail(board: board, now: _now),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
      decoration: InputDecoration(
        hintText: 'Search name',
        isDense: true,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _search.clear();
                  setState(() => _query = '');
                },
              ),
      ),
    );
  }

  Widget _chips() {
    final b = _board;
    return ZFilterChips(
      labels: const ['All', 'On site', 'Late', 'Not in'],
      counts: b == null ? null : [b.total, b.onSite, b.late, b.notIn],
      selected: _filter,
      onSelected: (i) => setState(() => _filter = i),
    );
  }

  Widget _list(double hp) {
    final s = Theme.of(context).colorScheme;
    final pad = EdgeInsets.fromLTRB(hp, 0, hp, 24);
    Widget box(Widget child) => SliverPadding(padding: pad, sliver: SliverToBoxAdapter(child: child));

    final b = _board;
    if (b == null) {
      if (_error != null) {
        return box(ZEmpty(
          icon: Icons.cloud_off_outlined,
          title: "Couldn't load",
          action: ElevatedButton(onPressed: _refresh, child: const Text('Try again')),
        ));
      }
      return box(const _SkeletonList());
    }

    if (b.total == 0) {
      return box(ZEmpty(
        icon: Icons.group_off_outlined,
        title: 'No one on this ${T.v.l(T.v.shift)}',
        action: widget.onEditShift == null
            ? null
            : ElevatedButton.icon(
                onPressed: _editShift,
                icon: const Icon(Icons.person_add_alt_rounded, size: 18),
                label: Text('Add ${T.v.l(T.v.people)}'),
              ),
      ));
    }

    final rows = _visible(b);
    if (rows.isEmpty) {
      final title = _query.isNotEmpty
          ? 'No match'
          : switch (_filter) {
              1 => 'No one on site yet',
              2 => 'No one late',
              _ => 'Everyone is in',
            };
      return box(ZEmpty(
        icon: _query.isNotEmpty ? Icons.search_off_rounded : Icons.filter_list_off_rounded,
        title: title,
        action: OutlinedButton(onPressed: _showAll, child: const Text('Show all')),
      ));
    }

    final dark = s.brightness == Brightness.dark;
    return SliverPadding(
      padding: pad,
      // Same look as ZListCard, but rows are built lazily (big rosters).
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: s.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: s.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: s.shadow.withValues(alpha: dark ? 0.5 : 0.10),
              blurRadius: 24,
              offset: const Offset(0, 10),
              spreadRadius: -12,
            ),
          ],
        ),
        sliver: SliverList.separated(
          itemCount: rows.length,
          itemBuilder: (context, i) => _RosterRow(
            key: ValueKey('${rows[i].kind}:${rows[i].id}'),
            entry: rows[i],
          ),
          separatorBuilder: (context, i) => Divider(height: 1, color: s.outlineVariant),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

/// One person: avatar · name / role · CODE · clock-in time + status tag.
class _RosterRow extends StatelessWidget {
  final RosterEntry entry;
  const _RosterRow({super.key, required this.entry});

  static String _lateLabel(int? m) {
    if (m == null || m <= 0) return 'Late';
    if (m < 60) return '+$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '+$h h' : '+$h h $r min';
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final meta = zMeta(context);
    final e = entry;
    final roleText = (e.role ?? '').trim();
    final role = roleText.isNotEmpty ? roleText : (e.kind == 'student' ? T.v.member : null);
    final code = (e.code ?? '').trim();
    final (label, tone) = switch (e.state) {
      CheckState.onSite => ('On site', ZTone.good),
      CheckState.late => (_lateLabel(e.minutesLate), ZTone.warn),
      CheckState.notIn => ('Not in', ZTone.bad),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          ZAvatar(e.name, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, height: 1.2, fontWeight: FontWeight.w500, color: s.onSurface),
                ),
                if (role != null || code.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(children: [
                      if (role != null) TextSpan(text: role),
                      if (role != null && code.isNotEmpty) const TextSpan(text: ' · '),
                      if (code.isNotEmpty) TextSpan(text: code, style: AppTheme.mono(fontSize: 12, color: meta)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: meta),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                e.clockIn == null ? '—' : _hm.format(e.clockIn!),
                style: AppTheme.mono(fontSize: 13, color: e.clockIn == null ? meta : s.onSurface),
              ),
              const SizedBox(height: 3),
              ZTag(label, tone: tone),
            ],
          ),
        ],
      ),
    );
  }
}

/// Grey placeholder rows while the roster loads (no big spinner).
class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainer;
    Widget bar(double w, double h, {double r = 4}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(r)),
        );
    return Semantics(
      label: 'Loading',
      child: ExcludeSemantics(
        child: ZListCard(
          children: [
            for (var i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    bar(32, 32, r: 16),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bar(i.isEven ? 140 : 110, 11),
                          const SizedBox(height: 7),
                          bar(80, 9),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    bar(52, 20, r: 7),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Day label in the basalt app bar ("Today").
class _DayTag extends StatelessWidget {
  final String label;
  const _DayTag(this.label);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: AppColors.shell2, borderRadius: BorderRadius.circular(8)),
        child: Text(
          label,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.cream),
        ),
      ),
    );
  }
}
