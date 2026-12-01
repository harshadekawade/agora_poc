import 'package:flutter/material.dart';

import 'pose_overlay_theme.dart';

/// Dark theme: video calls read best on a dark surround.
abstract final class PocTheme {
  static const _seedColor = Color(0xFF0F766E);

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: Brightness.dark,
    );
    return ThemeData(
      colorScheme: scheme,
      extensions: [PoseOverlayTheme.from(scheme)],
    );
  }
}
