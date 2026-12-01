import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapipe_pose/mediapipe_pose.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  for (final (platform, isSupported) in const [
    (TargetPlatform.android, true),
    (TargetPlatform.iOS, true),
    (TargetPlatform.macOS, false),
    (TargetPlatform.windows, false),
  ]) {
    test('${platform.name} supported: $isSupported', () {
      debugDefaultTargetPlatformOverride = platform;

      expect(MediaPipePose.isSupported, isSupported);
    });
  }

  test('opening where unsupported says so', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    expect(MediaPipePose.open(), throwsUnsupportedError);
  });
}
