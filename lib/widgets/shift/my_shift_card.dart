import 'package:flutter/material.dart';

import '../../screens/attendee/attendee_home_screen.dart';
import '../../screens/attendee/attendee_parts.dart';
import '../../services/my_shift_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/terms.dart';
import '../../theme/zenda_ui.dart';

/// "My shift" for people who sign in with email (supervisors, managers…)
/// and are also on one of today's shifts. Shows nothing when they aren't.
///
/// One tap opens the My shift page: map, travel time and "On my way".
class MyShiftCard extends StatefulWidget {
  const MyShiftCard({super.key});

  @override
  State<MyShiftCard> createState() => _MyShiftCardState();
}

class _MyShiftCardState extends State<MyShiftCard> {
  AttendeeShift? _shift;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    try {
      final me = await MyShiftService.identity();
      final match = await MyShiftService.findToday(me);
      if (!mounted || seq != _seq) return;
      setState(() {
        _shift = match == null ? null : AttendeeShift.fromBoard(match.board, match.entry);
      });
    } catch (_) {
      // Optional card: stay hidden when it can't load.
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AttendeeHomeScreen(standalone: false)),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final sh = _shift;
    if (sh == null) return const SizedBox.shrink();
    final s = Theme.of(context).colorScheme;
    final canGo = !sh.checkedIn && !sh.ended;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ZCard(
        onTap: _open,
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: 'My ${T.v.l(T.v.shift)} · ${sh.name} '),
                        TextSpan(
                          text: sh.window,
                          style: AppTheme.mono(fontSize: 13, color: zMeta(context)),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: s.onSurface),
                  ),
                  const SizedBox(height: 4),
                  MyShiftStatus(shift: sh),
                ],
              ),
            ),
            const SizedBox(width: 8),
            canGo
                ? TextButton.icon(
                    onPressed: _open,
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Map'),
                  )
                : Icon(Icons.chevron_right_rounded, color: s.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
