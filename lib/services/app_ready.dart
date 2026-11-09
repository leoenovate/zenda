import 'dart:async';

import 'package:flutter/widgets.dart';

/// Keeps the launch screen (Android splash / the web logo screen) up until
/// the first screen has its data, so the app opens straight onto a full
/// screen instead of an empty one that fills in.
///
/// [hold] defers Flutter's first frame; the first screen calls [release]
/// once it can draw real content (login form, or a dashboard after its first
/// data load). A safety timer releases anyway, so a slow network can never
/// keep the logo up for long.
class AppReady {
  AppReady._();

  static bool _held = false;
  static bool _released = false;

  static void hold({Duration maxWait = const Duration(milliseconds: 2500)}) {
    if (_held) return;
    _held = true;
    WidgetsBinding.instance.deferFirstFrame();
    Timer(maxWait, release);
  }

  static void release() {
    if (!_held || _released) return;
    _released = true;
    WidgetsBinding.instance.allowFirstFrame();
  }
}
