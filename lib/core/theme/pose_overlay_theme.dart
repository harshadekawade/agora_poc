import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// How the movement-tracking skeleton is drawn over video ("goniometer"
/// style, picked from the style options page on 30 Nov 2026):
///
/// - thin white bones, arms and legs a little bolder than torso and feet;
/// - joints as small accent dots with a white ring;
/// - with angles on, each angle is an accent arc at its joint plus its
///   number, the way a physio measures by hand;
/// - a soft dark shadow under everything, so it reads on light walls,
///   dark clothes and grass alike;
/// - joints the model is unsure of are faded.
@immutable
class PoseOverlayTheme extends ThemeExtension<PoseOverlayTheme> {
  const PoseOverlayTheme({
    required this.boneColor,
    required this.accentColor,
    required this.labelColor,
    required this.shadowColor,
    required this.limbWidth,
    required this.frameWidth,
    required this.jointRadius,
    required this.jointRingWidth,
    required this.arcRadius,
    required this.arcWidth,
    required this.labelDistance,
    required this.labelOutlineWidth,
    required this.shadowBlur,
    required this.unsureBelow,
    required this.unsureOpacity,
  });

  /// The standard look, with the app's accent from [scheme].
  factory PoseOverlayTheme.from(ColorScheme scheme) => PoseOverlayTheme(
    boneColor: Colors.white,
    accentColor: scheme.primary,
    labelColor: Colors.white,
    shadowColor: Colors.black.withValues(alpha: 0.7),
    limbWidth: 3,
    frameWidth: 2,
    jointRadius: 3.6,
    jointRingWidth: 1.4,
    arcRadius: 14,
    arcWidth: 2.5,
    labelDistance: 26,
    labelOutlineWidth: 3,
    shadowBlur: 1.4,
    unsureBelow: 0.7,
    unsureOpacity: 0.5,
  );

  /// The theme's own, or the standard look for the current colours.
  static PoseOverlayTheme of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<PoseOverlayTheme>() ??
        PoseOverlayTheme.from(theme.colorScheme);
  }

  final Color boneColor;

  /// Joints and angle arcs.
  final Color accentColor;

  /// Angle numbers (outlined in [shadowColor]).
  final Color labelColor;

  /// Soft shadow under bones, joints and arcs, for contrast with the video.
  final Color shadowColor;

  /// Arms and legs.
  final double limbWidth;

  /// Torso and feet.
  final double frameWidth;
  final double jointRadius;

  /// White ring around each joint dot.
  final double jointRingWidth;
  final double arcRadius;
  final double arcWidth;

  /// How far from its joint an angle's number is centred.
  final double labelDistance;
  final double labelOutlineWidth;

  /// Blur (sigma) of the shadow.
  final double shadowBlur;

  /// Joints seen with less visibility than this (but still drawn) count as
  /// unsure: the model is partly guessing.
  final double unsureBelow;
  final double unsureOpacity;

  @override
  PoseOverlayTheme copyWith({
    Color? boneColor,
    Color? accentColor,
    Color? labelColor,
    Color? shadowColor,
    double? limbWidth,
    double? frameWidth,
    double? jointRadius,
    double? jointRingWidth,
    double? arcRadius,
    double? arcWidth,
    double? labelDistance,
    double? labelOutlineWidth,
    double? shadowBlur,
    double? unsureBelow,
    double? unsureOpacity,
  }) => PoseOverlayTheme(
    boneColor: boneColor ?? this.boneColor,
    accentColor: accentColor ?? this.accentColor,
    labelColor: labelColor ?? this.labelColor,
    shadowColor: shadowColor ?? this.shadowColor,
    limbWidth: limbWidth ?? this.limbWidth,
    frameWidth: frameWidth ?? this.frameWidth,
    jointRadius: jointRadius ?? this.jointRadius,
    jointRingWidth: jointRingWidth ?? this.jointRingWidth,
    arcRadius: arcRadius ?? this.arcRadius,
    arcWidth: arcWidth ?? this.arcWidth,
    labelDistance: labelDistance ?? this.labelDistance,
    labelOutlineWidth: labelOutlineWidth ?? this.labelOutlineWidth,
    shadowBlur: shadowBlur ?? this.shadowBlur,
    unsureBelow: unsureBelow ?? this.unsureBelow,
    unsureOpacity: unsureOpacity ?? this.unsureOpacity,
  );

  @override
  PoseOverlayTheme lerp(PoseOverlayTheme? other, double t) {
    if (other == null) return this;
    Color color(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    double size(double a, double b) => lerpDouble(a, b, t) ?? a;
    return PoseOverlayTheme(
      boneColor: color(boneColor, other.boneColor),
      accentColor: color(accentColor, other.accentColor),
      labelColor: color(labelColor, other.labelColor),
      shadowColor: color(shadowColor, other.shadowColor),
      limbWidth: size(limbWidth, other.limbWidth),
      frameWidth: size(frameWidth, other.frameWidth),
      jointRadius: size(jointRadius, other.jointRadius),
      jointRingWidth: size(jointRingWidth, other.jointRingWidth),
      arcRadius: size(arcRadius, other.arcRadius),
      arcWidth: size(arcWidth, other.arcWidth),
      labelDistance: size(labelDistance, other.labelDistance),
      labelOutlineWidth: size(labelOutlineWidth, other.labelOutlineWidth),
      shadowBlur: size(shadowBlur, other.shadowBlur),
      unsureBelow: size(unsureBelow, other.unsureBelow),
      unsureOpacity: size(unsureOpacity, other.unsureOpacity),
    );
  }
}
