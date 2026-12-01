import 'package:flutter/foundation.dart';

/// BlazePose's 33 body landmarks, in the model's output order.
enum BodyLandmark {
  nose,
  leftEyeInner,
  leftEye,
  leftEyeOuter,
  rightEyeInner,
  rightEye,
  rightEyeOuter,
  leftEar,
  rightEar,
  mouthLeft,
  mouthRight,
  leftShoulder,
  rightShoulder,
  leftElbow,
  rightElbow,
  leftWrist,
  rightWrist,
  leftPinky,
  rightPinky,
  leftIndex,
  rightIndex,
  leftThumb,
  rightThumb,
  leftHip,
  rightHip,
  leftKnee,
  rightKnee,
  leftAnkle,
  rightAnkle,
  leftHeel,
  rightHeel,
  leftFootIndex,
  rightFootIndex,
}

/// One landmark. [x] and [y] are 0–1 across the upright image; [z] is
/// depth relative to the hips (experimental); [visibility] is 0–1.
@immutable
class PosePoint {
  const PosePoint({
    required this.x,
    required this.y,
    required this.z,
    required this.visibility,
  });

  /// Below this the model is guessing (e.g. a joint out of frame or
  /// blurred), so the point is not drawn or judged.
  static const minVisibility = 0.5;

  final double x;
  final double y;
  final double z;
  final double visibility;

  bool get isVisible => visibility >= minVisibility;
}

/// One detected body in an image of [imageWidth] × [imageHeight].
@immutable
class BodyPose {
  BodyPose({
    required this.imageWidth,
    required this.imageHeight,
    required List<PosePoint> points,
  }) : points = List.unmodifiable(points) {
    if (points.length != BodyLandmark.values.length) {
      throw ArgumentError.value(
        points.length,
        'points',
        'expected ${BodyLandmark.values.length} landmarks',
      );
    }
  }

  /// Body lines worth drawing (the face is left out on purpose).
  static const skeleton = <(BodyLandmark, BodyLandmark)>[
    (BodyLandmark.leftShoulder, BodyLandmark.rightShoulder),
    (BodyLandmark.leftShoulder, BodyLandmark.leftElbow),
    (BodyLandmark.leftElbow, BodyLandmark.leftWrist),
    (BodyLandmark.rightShoulder, BodyLandmark.rightElbow),
    (BodyLandmark.rightElbow, BodyLandmark.rightWrist),
    (BodyLandmark.leftShoulder, BodyLandmark.leftHip),
    (BodyLandmark.rightShoulder, BodyLandmark.rightHip),
    (BodyLandmark.leftHip, BodyLandmark.rightHip),
    (BodyLandmark.leftHip, BodyLandmark.leftKnee),
    (BodyLandmark.leftKnee, BodyLandmark.leftAnkle),
    (BodyLandmark.rightHip, BodyLandmark.rightKnee),
    (BodyLandmark.rightKnee, BodyLandmark.rightAnkle),
    (BodyLandmark.leftAnkle, BodyLandmark.leftHeel),
    (BodyLandmark.leftHeel, BodyLandmark.leftFootIndex),
    (BodyLandmark.rightAnkle, BodyLandmark.rightHeel),
    (BodyLandmark.rightHeel, BodyLandmark.rightFootIndex),
  ];

  final int imageWidth;
  final int imageHeight;
  final List<PosePoint> points;

  PosePoint operator [](BodyLandmark landmark) => points[landmark.index];
}

/// The outcome of one detection: a body, or none in view.
@immutable
class PoseDetection {
  const PoseDetection({
    required this.pose,
    required this.inferenceMs,
    this.convertMs = 0,
  });

  final BodyPose? pose;

  /// On-device time for frame conversion plus the model.
  final int inferenceMs;

  /// The part of [inferenceMs] spent turning the frame into the model's
  /// picture (rotation, scaling, colour).
  final int convertMs;
}

/// Monotonic time since an arbitrary start. Every pose time ([TimedPose])
/// is on this one timeline, so ages and predictions can be compared.
typedef PoseClock = Duration Function();

/// A body and when it was in front of the camera: the moment its video
/// frame reached this phone, on the [PoseClock] timeline.
@immutable
class TimedPose {
  const TimedPose(this.pose, this.takenAt);

  final BodyPose pose;
  final Duration takenAt;
}
