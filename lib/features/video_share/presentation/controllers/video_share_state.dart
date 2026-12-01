import 'package:flutter/foundation.dart';

import '../../../call/domain/call_engine.dart';
import '../../domain/exercise_video.dart';

/// The video we share, as the sharer's controls show it.
@immutable
class VideoShareState {
  const VideoShareState({
    this.status,
    this.video,
    this.hasFailed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  /// Null while nothing is shared.
  final VideoShareStatus? status;

  /// What is shared (or being started).
  final ExerciseVideo? video;

  /// The last video could not be shared (cleared by the next try).
  final bool hasFailed;
  final Duration position;

  /// Zero until the video is open.
  final Duration duration;

  bool get isSharing => switch (status) {
    VideoShareStatus.opening ||
    VideoShareStatus.playing ||
    VideoShareStatus.paused ||
    VideoShareStatus.ended => true,
    VideoShareStatus.stopped || VideoShareStatus.failed || null => false,
  };

  bool get isPlaying => status == VideoShareStatus.playing;

  VideoShareState copyWith({
    VideoShareStatus? status,
    Duration? position,
    Duration? duration,
  }) => VideoShareState(
    status: status ?? this.status,
    video: video,
    hasFailed: hasFailed,
    position: position ?? this.position,
    duration: duration ?? this.duration,
  );
}
