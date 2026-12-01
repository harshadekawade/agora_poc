import 'package:flutter/material.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../../../core/theme/pose_overlay_theme.dart';
import '../../domain/body_pose.dart';
import '../../domain/joint_angles.dart';
import '../../domain/pose_motion.dart';
import 'skeleton_geometry.dart';

/// Draws a body over a video tile, styled by [PoseOverlayTheme], with each
/// [BodyAngle] as an arc and its number when [areAnglesShown]. Shared by our
/// own tile and other people's tiles, so both look and line up the same.
///
/// When [isSmoothed], the poses found a few times a second go through
/// [PoseMotion] and the skeleton is redrawn every screen frame where the
/// body most likely is now, so it moves with the video instead of jumping
/// behind it. Otherwise each pose is drawn as it comes.
///
/// Keep it in the tree while tracking runs, even with no body: a body that
/// drops out for a moment is then held instead of flickering.
class SkeletonView extends StatefulWidget {
  const SkeletonView({
    super.key,
    required this.sample,
    required this.clock,
    required this.isMirrored,
    required this.isSmoothed,
    this.areAnglesShown = false,
    this.fit = BoxFit.cover,
  });

  /// Latest body found, or null while none is in view.
  final TimedPose? sample;

  /// The timeline [sample] is on.
  final PoseClock clock;

  /// True when the video under it is shown mirrored (our front camera).
  final bool isMirrored;
  final bool isSmoothed;
  final bool areAnglesShown;

  /// How the video under it fills the box: cropped to fill (call tiles) or
  /// whole picture with bars (the test lab).
  final BoxFit fit;

  @override
  State<SkeletonView> createState() => _SkeletonViewState();
}

class _SkeletonViewState extends State<SkeletonView>
    with SingleTickerProviderStateMixin {
  final _motion = PoseMotion();

  /// What is drawn now; the painter repaints when it changes.
  final _shown = ValueNotifier<BodyPose?>(null);
  late final _ticker = createTicker((_) => _showNow());

  @override
  void initState() {
    super.initState();
    _take(widget.sample);
  }

  @override
  void didUpdateWidget(SkeletonView old) {
    super.didUpdateWidget(old);
    if (old.isSmoothed != widget.isSmoothed) {
      _motion.clear();
      _take(widget.sample);
    } else if (!identical(old.sample, widget.sample)) {
      _take(widget.sample);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _take(TimedPose? sample) {
    if (!widget.isSmoothed) {
      _stopTicker();
      _shown.value = sample?.pose;
      return;
    }
    if (sample == null) {
      _motion.markLost(widget.clock());
    } else {
      _motion.add(sample);
    }
    _showNow();
  }

  /// Draws the body as it most likely is at this moment; runs every screen
  /// frame while there is one, and stops when there is nothing to show.
  void _showNow() {
    final pose = _motion.at(widget.clock());
    _shown.value = pose;
    if (pose == null) {
      _stopTicker();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SkeletonPainter(
          shown: _shown,
          isMirrored: widget.isMirrored,
          fit: widget.fit,
          areAnglesShown: widget.areAnglesShown,
          style: PoseOverlayTheme.of(context),
          labelStyle:
              (Theme.of(context).textTheme.labelMedium ?? const TextStyle())
                  .copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// A joint as drawn: where on the tile, and whether the model is unsure.
typedef _Joint = ({Offset at, bool isUnsure});

/// A bone between two drawn joints.
typedef _Bone = ({BodyLandmark from, BodyLandmark to, _Joint a, _Joint b});

/// An angle that can be drawn: its value and its three joints on the tile.
typedef _Angle = ({double degrees, Offset from, Offset vertex, Offset to});

/// Maps the model's 0–1 coordinates onto the tile, with the same fit as the
/// video under it (cropped to fill, or whole with bars), and draws in
/// layers so nothing covers what matters: shadow, bones, arcs, joints,
/// numbers.
class _SkeletonPainter extends CustomPainter {
  _SkeletonPainter({
    required this.shown,
    required this.isMirrored,
    required this.fit,
    required this.areAnglesShown,
    required this.style,
    required this.labelStyle,
  }) : super(repaint: shown);

  /// The shadow falls slightly down, as from a light above.
  static const _shadowOffset = Offset(0, 0.6);

  final ValueNotifier<BodyPose?> shown;
  final bool isMirrored;
  final BoxFit fit;
  final bool areAnglesShown;
  final PoseOverlayTheme style;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final pose = shown.value;
    if (pose == null) return;
    final joints = _jointsOnTile(pose, size);
    if (joints.isEmpty) return;

    final bones = <_Bone>[
      for (final (from, to) in BodyPose.skeleton)
        if ((joints[from], joints[to]) case (final a?, final b?))
          (from: from, to: to, a: a, b: b),
    ];
    final drawn = {
      for (final bone in bones) ...[bone.from, bone.to],
    };
    final angles = areAnglesShown
        ? <_Angle>[
            for (final angle in BodyAngle.values)
              if ((
                    angle.degreesIn(pose),
                    joints[angle.from],
                    joints[angle.vertex],
                    joints[angle.to],
                  )
                  case (final degrees?, final from?, final vertex?, final to?))
                (degrees: degrees, from: from.at, vertex: vertex.at, to: to.at),
          ]
        : const <_Angle>[];

    _drawShadow(canvas, bones, angles, [for (final l in drawn) joints[l]!]);
    for (final bone in bones) {
      final isUnsure = bone.a.isUnsure || bone.b.isUnsure;
      canvas.drawLine(
        bone.a.at,
        bone.b.at,
        _stroke(_faded(style.boneColor, isUnsure), _widthOf(bone)),
      );
    }
    for (final angle in angles) {
      _drawArc(canvas, angle, _stroke(style.accentColor, style.arcWidth));
    }
    for (final landmark in drawn) {
      _drawJoint(canvas, joints[landmark]!);
    }
    final middleX = _middleX(joints, size);
    for (final angle in angles) {
      _drawNumber(canvas, angle, middleX);
    }
  }

  /// The visible joints, placed on the tile.
  Map<BodyLandmark, _Joint> _jointsOnTile(BodyPose pose, Size size) {
    final imageWidth = pose.imageWidth.toDouble();
    final imageHeight = pose.imageHeight.toDouble();
    if (imageWidth <= 0 || imageHeight <= 0) return const {};
    final widthScale = size.width / imageWidth;
    final heightScale = size.height / imageHeight;
    final scale = fit == BoxFit.contain
        ? (widthScale < heightScale ? widthScale : heightScale)
        : (widthScale > heightScale ? widthScale : heightScale);
    final dx = (size.width - imageWidth * scale) / 2;
    final dy = (size.height - imageHeight * scale) / 2;
    return {
      for (final landmark in BodyLandmark.values)
        if (pose[landmark] case final point when point.isVisible)
          landmark: (
            at: Offset(
              isMirrored
                  ? size.width - (point.x * imageWidth * scale + dx)
                  : point.x * imageWidth * scale + dx,
              point.y * imageHeight * scale + dy,
            ),
            isUnsure: point.visibility < style.unsureBelow,
          ),
    };
  }

  /// Across the body: between the hips, else the shoulders, else the tile.
  static double _middleX(Map<BodyLandmark, _Joint> joints, Size size) {
    for (final (left, right) in const [
      (BodyLandmark.leftHip, BodyLandmark.rightHip),
      (BodyLandmark.leftShoulder, BodyLandmark.rightShoulder),
    ]) {
      if ((joints[left], joints[right]) case (final a?, final b?)) {
        return (a.at.dx + b.at.dx) / 2;
      }
    }
    return size.width / 2;
  }

  double _widthOf(_Bone bone) => limbBones.contains((bone.from, bone.to))
      ? style.limbWidth
      : style.frameWidth;

  Color _faded(Color color, bool isUnsure) =>
      isUnsure ? color.withValues(alpha: style.unsureOpacity) : color;

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  /// One soft shadow under every bone, arc and joint, so they read on any
  /// video.
  void _drawShadow(
    Canvas canvas,
    List<_Bone> bones,
    List<_Angle> angles,
    List<_Joint> joints,
  ) {
    final blur = MaskFilter.blur(BlurStyle.normal, style.shadowBlur);
    canvas
      ..save()
      ..translate(_shadowOffset.dx, _shadowOffset.dy);
    for (final bone in bones) {
      canvas.drawLine(
        bone.a.at,
        bone.b.at,
        _stroke(style.shadowColor, _widthOf(bone))..maskFilter = blur,
      );
    }
    for (final angle in angles) {
      _drawArc(
        canvas,
        angle,
        _stroke(style.shadowColor, style.arcWidth)..maskFilter = blur,
      );
    }
    final dot = Paint()
      ..color = style.shadowColor
      ..maskFilter = blur;
    for (final joint in joints) {
      canvas.drawCircle(
        joint.at,
        style.jointRadius + style.jointRingWidth,
        dot,
      );
    }
    canvas.restore();
  }

  /// The short arc between the angle's two bones, at its joint.
  void _drawArc(Canvas canvas, _Angle angle, Paint paint) {
    final (:start, :sweep) = arcBetween(angle.from, angle.vertex, angle.to);
    canvas.drawArc(
      Rect.fromCircle(center: angle.vertex, radius: style.arcRadius),
      start,
      sweep,
      false,
      paint,
    );
  }

  /// An accent dot in a white ring.
  void _drawJoint(Canvas canvas, _Joint joint) {
    canvas
      ..drawCircle(
        joint.at,
        style.jointRadius + style.jointRingWidth,
        Paint()..color = _faded(style.boneColor, joint.isUnsure),
      )
      ..drawCircle(
        joint.at,
        style.jointRadius,
        Paint()..color = _faded(style.accentColor, joint.isUnsure),
      );
  }

  /// The angle's number in white with a dark outline, opposite the bend.
  void _drawNumber(Canvas canvas, _Angle angle, double middleX) {
    final text = PocStrings.jointAngle(angle.degrees);
    final outline = TextPainter(
      text: TextSpan(
        text: text,
        style: labelStyle.copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = style.labelOutlineWidth
            ..strokeJoin = StrokeJoin.round
            ..color = style.shadowColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final fill = TextPainter(
      text: TextSpan(
        text: text,
        style: labelStyle.copyWith(color: style.labelColor),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final centre = angleLabelCentre(
      angle.from,
      angle.vertex,
      angle.to,
      distance: style.labelDistance,
      middleX: middleX,
    );
    final topLeft = centre - Offset(fill.width / 2, fill.height / 2);
    outline
      ..paint(canvas, topLeft)
      ..dispose();
    fill
      ..paint(canvas, topLeft)
      ..dispose();
  }

  @override
  bool shouldRepaint(_SkeletonPainter old) =>
      old.shown != shown ||
      old.isMirrored != isMirrored ||
      old.fit != fit ||
      old.areAnglesShown != areAnglesShown ||
      old.style != style ||
      old.labelStyle != labelStyle;
}
