import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/domain/camera_frames.dart';
import '../../../call/presentation/providers/call_providers.dart';
import '../../../call/presentation/state/call_state.dart';
import '../../domain/pose_detector.dart';
import '../providers/pose_providers.dart';
import 'pose_tracking_state.dart';

/// Runs pose detection on our own camera during a call.
///
/// The camera delivers 15–30 frames a second; the model runs on at most one
/// frame at a time and no more often than [poseMinDetectionIntervalProvider]
/// allows. Frames that arrive meanwhile are dropped, so a slow phone gets
/// fewer detections instead of a growing backlog.
class PoseTrackingController extends Notifier<PoseTrackingState> {
  static const _reportInterval = Duration(seconds: 1);

  /// Rates go to the event log every this many reports (seconds).
  static const _logEveryReports = 5;

  final _sinceLastDetection = Stopwatch();
  StreamSubscription<CameraFrame>? _frames;

  /// Held here, not re-read, so release works while the provider disposes.
  PoseDetector? _detector;
  Timer? _reportTimer;
  bool _isDetecting = false;
  int _framesThisReport = 0;
  int _detectionsThisReport = 0;
  int _inferenceMsThisReport = 0;
  int _reportsSinceLog = 0;
  bool _hasLoggedDetectError = false;

  @override
  PoseTrackingState build() {
    ref.listen<CallState>(callControllerProvider, (previous, next) {
      if (previous?.isLive == true && !next.isLive) unawaited(stop());
    });
    ref.onDispose(_release);
    return const PoseTrackingState();
  }

  Future<void> toggle() => state.isActive ? stop() : start();

  Future<void> start() async {
    if (state.isActive) return;
    final detector = ref.read(poseDetectorProvider);
    if (!detector.isSupported) {
      state = const PoseTrackingState(status: PoseTrackingStatus.unsupported);
      _log('Pose: not supported on this platform yet');
      return;
    }
    state = const PoseTrackingState(status: PoseTrackingStatus.starting);
    _detector = detector;
    final openWatch = Stopwatch()..start();
    try {
      await detector.open();
    } catch (error) {
      _detector = null;
      if (!ref.mounted) return;
      state = PoseTrackingState(
        status: PoseTrackingStatus.failed,
        failureDetail: '$error',
      );
      _log('Pose: model failed to load: $error');
      return;
    }
    // Turned off (or disposed) while the model was loading.
    if (!ref.mounted || state.status != PoseTrackingStatus.starting) {
      if (identical(_detector, detector)) _detector = null;
      await detector.close();
      return;
    }
    _log('Pose: model loaded in ${openWatch.elapsedMilliseconds} ms');
    _resetCounters();
    _sinceLastDetection
      ..reset()
      ..start();
    _frames = ref.read(cameraFrameSourceProvider).frames().listen(_onFrame);
    _reportTimer = Timer.periodic(_reportInterval, (_) => _report());
    state = state.copyWith(status: PoseTrackingStatus.on);
  }

  Future<void> stop() async {
    if (!state.isActive) return;
    // Mark as off first, so an in-flight start() or detection backs out.
    state = const PoseTrackingState();
    await _release();
    _log('Pose: off');
  }

  void _onFrame(CameraFrame frame) {
    _framesThisReport++;
    final minInterval = ref.read(poseMinDetectionIntervalProvider);
    if (_isDetecting || _sinceLastDetection.elapsed < minInterval) return;
    _isDetecting = true;
    _sinceLastDetection
      ..reset()
      ..start();
    unawaited(_detect(frame));
  }

  Future<void> _detect(CameraFrame frame) async {
    final detector = _detector;
    if (detector == null) {
      _isDetecting = false;
      return;
    }
    try {
      final detection = await detector.detect(frame);
      if (!ref.mounted || state.status != PoseTrackingStatus.on) return;
      _detectionsThisReport++;
      _inferenceMsThisReport += detection.inferenceMs;
      state = state.copyWith(pose: () => detection.pose);
    } catch (error) {
      // Logged once per session: a bad frame repeats every 100 ms.
      if (!_hasLoggedDetectError && ref.mounted) {
        _hasLoggedDetectError = true;
        _log('Pose: detection error: $error');
      }
    } finally {
      _isDetecting = false;
    }
  }

  void _report() {
    if (!ref.mounted || state.status != PoseTrackingStatus.on) return;
    final seconds = _reportInterval.inMilliseconds / 1000;
    final detections = _detectionsThisReport;
    state = state.copyWith(
      detectionsPerSecond: detections / seconds,
      cameraFramesPerSecond: _framesThisReport / seconds,
      averageInferenceMs: detections == 0
          ? 0
          : _inferenceMsThisReport / detections,
    );
    _framesThisReport = 0;
    _detectionsThisReport = 0;
    _inferenceMsThisReport = 0;
    if (++_reportsSinceLog < _logEveryReports) return;
    _reportsSinceLog = 0;
    final body = state.pose == null ? 'not found' : 'found';
    _log(
      'Pose: ${state.detectionsPerSecond.toStringAsFixed(1)}/s, '
      '${state.averageInferenceMs.round()} ms, '
      'camera ${state.cameraFramesPerSecond.round()} fps, body $body',
    );
  }

  void _resetCounters() {
    _framesThisReport = 0;
    _detectionsThisReport = 0;
    _inferenceMsThisReport = 0;
    _reportsSinceLog = 0;
    _hasLoggedDetectError = false;
  }

  Future<void> _release() async {
    _reportTimer?.cancel();
    _reportTimer = null;
    final frames = _frames;
    _frames = null;
    await frames?.cancel();
    _sinceLastDetection.stop();
    final detector = _detector;
    _detector = null;
    await detector?.close();
  }

  void _log(String message) {
    if (!ref.mounted) return;
    ref.read(callLogProvider.notifier).add(message);
  }
}
