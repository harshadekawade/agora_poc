import 'package:flutter/foundation.dart';

/// A short stock video of someone exercising, used to test movement
/// tracking without a person in front of the camera.
@immutable
class PoseTestClip {
  const PoseTestClip({
    required this.id,
    required this.title,
    required this.tests,
    required this.videoUrl,
    required this.sourcePage,
  });

  /// Stable, file-name safe.
  final String id;
  final String title;

  /// What the clip is good at testing (fast hands, floor pose, ...).
  final String tests;

  /// A streamable MP4.
  final Uri videoUrl;

  /// Where the clip comes from (licence and credit).
  final Uri sourcePage;
}

/// The clips on offer (Repository pattern: the lab never knows where the
/// list comes from).
abstract interface class PoseTestClipCatalog {
  List<PoseTestClip> get clips;
}
