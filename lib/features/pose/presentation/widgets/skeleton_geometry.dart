import 'dart:math' as math;
import 'dart:ui';

import '../../domain/body_pose.dart';

/// The bones drawn bolder: the arms and legs, which carry the movement. The
/// rest of [BodyPose.skeleton] (torso and feet) is the thinner frame.
const limbBones = <(BodyLandmark, BodyLandmark)>{
  (BodyLandmark.leftShoulder, BodyLandmark.leftElbow),
  (BodyLandmark.leftElbow, BodyLandmark.leftWrist),
  (BodyLandmark.rightShoulder, BodyLandmark.rightElbow),
  (BodyLandmark.rightElbow, BodyLandmark.rightWrist),
  (BodyLandmark.leftHip, BodyLandmark.leftKnee),
  (BodyLandmark.leftKnee, BodyLandmark.leftAnkle),
  (BodyLandmark.rightHip, BodyLandmark.rightKnee),
  (BodyLandmark.rightKnee, BodyLandmark.rightAnkle),
};

/// Below this the two bones of an angle point almost opposite ways (the
/// limb is nearly straight): there is no clear bend to sit opposite of.
const _straightBelow = 0.35;

/// Where an angle's label is centred, [distance] from [vertex]: opposite
/// the bend, away from both bones. A nearly straight limb has no clear
/// bend, so its label goes beside it, on the side away from the body's
/// middle ([middleX]), where it cannot collide with the other side's.
Offset angleLabelCentre(
  Offset from,
  Offset vertex,
  Offset to, {
  required double distance,
  required double middleX,
}) {
  final alongFrom = _unit(from - vertex);
  final alongTo = _unit(to - vertex);
  final inside = alongFrom + alongTo;
  if (inside.distance >= _straightBelow) {
    return vertex - _unit(inside) * distance;
  }
  final outward = vertex.dx >= middleX ? 1.0 : -1.0;
  var beside = Offset(-alongFrom.dy, alongFrom.dx);
  if (beside.dx * outward < 0) beside = -beside;
  return vertex + _unit(beside) * distance;
}

/// The arc at [vertex] between the bones to [from] and [to], as Canvas
/// angles (radians, clockwise from the x axis): where it starts and how
/// far it sweeps, always the short way round (|sweep| ≤ π).
({double start, double sweep}) arcBetween(
  Offset from,
  Offset vertex,
  Offset to,
) {
  final start = (from - vertex).direction;
  var sweep = (to - vertex).direction - start;
  if (sweep > math.pi) sweep -= 2 * math.pi;
  if (sweep < -math.pi) sweep += 2 * math.pi;
  return (start: start, sweep: sweep);
}

Offset _unit(Offset offset) =>
    offset.distance == 0 ? Offset.zero : offset / offset.distance;
