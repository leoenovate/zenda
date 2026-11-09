import 'dart:async';

import 'package:flutter/material.dart';

/// Page-level loading state that stays invisible for the first moments.
///
/// Data now comes from the on-device cache in a few milliseconds, so a
/// spinner would only flash. This shows nothing for [delay] and only then
/// fades a spinner in — which in practice happens only on a device's very
/// first visit to a screen on a slow network.
class ZLoading extends StatefulWidget {
  const ZLoading({super.key, this.delay = const Duration(milliseconds: 600)});

  final Duration delay;

  @override
  State<ZLoading> createState() => _ZLoadingState();
}

class _ZLoadingState extends State<ZLoading> {
  Timer? _timer;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _show ? 1 : 0,
      duration: const Duration(milliseconds: 250),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
