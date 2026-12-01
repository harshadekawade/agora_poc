import 'dart:math' as math;

import 'body_pose.dart';

/// A position as 0–1 of a picture's width and height.
typedef PicturePoint = ({double x, double y});

/// The joint angles shown on the skeleton and scored in the pose lab: the
/// angle at [vertex] between the limbs to [from] and [to], 0–180°.
///
/// Measured in the picture (2D), so it is exact only when the limb moves
/// across the camera's view; a limb pointing at the camera looks bent.
enum BodyAngle {
  leftElbow(
    BodyLandmark.leftShoulder,
    BodyLandmark.leftElbow,
    BodyLandmark.leftWrist,
  ),
  rightElbow(
    BodyLandmark.rightShoulder,
    BodyLandmark.rightElbow,
    BodyLandmark.rightWrist,
  ),
  leftShoulder(
    BodyLandmark.leftElbow,
    BodyLandmark.leftShoulder,
    BodyLandmark.leftHip,
  ),
  rightShoulder(
    BodyLandmark.rightElbow,
    BodyLandmark.rightShoulder,
    BodyLandmark.rightHip,
  ),
  leftHip(
    BodyLandmark.leftShoulder,
    BodyLandmark.leftHip,
    BodyLandmark.leftKnee,
  ),
  rightHip(
    BodyLandmark.rightShoulder,
    BodyLandmark.rightHip,
    BodyLandmark.rightKnee,
  ),
  leftKnee(BodyLandmark.leftHip, BodyLandmark.leftKnee, BodyLandmark.leftAnkle),
  rightKnee(
    BodyLandmark.rightHip,
    BodyLandmark.rightKnee,
    BodyLandmark.rightAnkle,
  );

  const BodyAngle(this.from, this.vertex, this.to);

  final BodyLandmark from;
  final BodyLandmark vertex;
  final BodyLandmark to;

  /// Degrees in [pose]; null unless all three joints are visible.
  double? degreesIn(BodyPose pose) => measure(
    (landmark) {
      final point = pose[landmark];
      return point.isVisible ? (x: point.x, y: point.y) : null;
    },
    width: pose.imageWidth.toDouble(),
    height: pose.imageHeight.toDouble(),
  );

  /// Degrees from positions in a [width] × [height] picture (its shape
  /// matters: 0–1 across a tall picture is not 0–1 down it). Null when a
  /// joint has no position or two of them coincide.
  double? measure(
    PicturePoint? Function(BodyLandmark landmark) positionOf, {
    required double width,
    required double height,
  }) {
    final a = positionOf(from);
    final v = positionOf(vertex);
    final b = positionOf(to);
    if (a == null || v == null || b == null) return null;
    final ax = (a.x - v.x) * width;
    final ay = (a.y - v.y) * height;
    final bx = (b.x - v.x) * width;
    final by = (b.y - v.y) * height;
    final lengths = math.sqrt(ax * ax + ay * ay) * math.sqrt(bx * bx + by * by);
    if (lengths == 0) return null;
    final cosine = ((ax * bx + ay * by) / lengths).clamp(-1.0, 1.0);
    return math.acos(cosine) * 180 / math.pi;
  }
}
