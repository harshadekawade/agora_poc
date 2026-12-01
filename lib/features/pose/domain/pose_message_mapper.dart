import '../../call/domain/call_message.dart';
import 'body_pose.dart';

/// Converts between [BodyPose] and the compact [PoseMessage] sent over the
/// call. Depth (z) is dropped: it is experimental and not needed to draw.
abstract final class PoseMessageMapper {
  /// "Nothing to show any more" (no body in view, or tracking stopped).
  static const cleared = PoseMessage(
    imageWidth: 1,
    imageHeight: 1,
    values: null,
  );

  /// [ageMs]: how long ago the camera saw [pose].
  static PoseMessage toMessage(BodyPose pose, {int ageMs = 0}) {
    return PoseMessage(
      imageWidth: pose.imageWidth,
      imageHeight: pose.imageHeight,
      ageMs: ageMs,
      values: [
        for (final point in pose.points) ...[
          _coordinate(point.x),
          _coordinate(point.y),
          (point.visibility.clamp(0.0, 1.0) * PoseMessage.visibilityScale)
              .round(),
        ],
      ],
    );
  }

  /// Null when the message carries no body.
  static BodyPose? fromMessage(PoseMessage message) {
    final values = message.values;
    if (values == null) return null;
    const stride = PoseMessage.valuesPerLandmark;
    return BodyPose(
      imageWidth: message.imageWidth,
      imageHeight: message.imageHeight,
      points: [
        for (var i = 0; i + stride <= values.length; i += stride)
          PosePoint(
            x: values[i] / PoseMessage.coordinateScale,
            y: values[i + 1] / PoseMessage.coordinateScale,
            z: 0,
            visibility: values[i + 2] / PoseMessage.visibilityScale,
          ),
      ],
    );
  }

  static int _coordinate(double value) =>
      (value * PoseMessage.coordinateScale).round().clamp(
        -PoseMessage.coordinateMargin,
        PoseMessage.coordinateScale + PoseMessage.coordinateMargin,
      );
}
