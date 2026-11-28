import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/domain/call_message.dart';
import '../../../call/domain/camera_frames.dart';
import '../../../call/presentation/providers/call_providers.dart';
import '../../../call/presentation/state/call_state.dart';
import '../../domain/body_pose.dart';
import '../../domain/pose_detector.dart';
import '../../domain/pose_message_mapper.dart';
import '../providers/pose_providers.dart';
import 'pose_settings_controller.dart';
import 'pose_tracking_state.dart';

/// Runs pose detection on our own camera during a call.
///
/// The camera delivers 15–30 frames a second; the model runs on at most one
/// frame at a time and no more often than [PoseSettings] allows. Frames that
/// arrive meanwhile are dropped, so a slow phone gets fewer detections
/// instead of a growing backlog.
///
/// While in a call, the pose is also sent to the others (a few hundred
/// bytes, at most every [poseSendIntervalProvider]) so they can draw our
/// skeleton over our video.
class PoseTrackingController extends Notifier<PoseTrackingState> {
  static const _reportInterval = Duration(seconds: 1);

  /// Rates go to the event log every this many reports (seconds).
  static const _logEveryReports = 5;

  final _sinceLastDetection = Stopwatch();
  final _sinceLastSend = Stopwatch();

  /// We sent a body that the others are still drawing.
  bool _isBodyShared = false;
  bool _hasLoggedSendError = false;
  StreamSubscription<CameraFrame>? _frames;
  Timer? _reportTimer;

  /// Held here, not re-read, so release works while the provider disposes.
  PoseDetector? _detector;
  Duration _minInterval = Duration.zero;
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
    // New settings apply straight away: restart with them.
    ref.listen<PoseSettings>(poseSettingsProvider, (previous, next) {
      if (previous != next && state.status == PoseTrackingStatus.on) {
        unawaited(_restart());
      }
    });
    ref.onDispose(_release);
    return const PoseTrackingState();
  }

  Future<void> toggle() => state.isActive ? stop() : start();

  Future<void> start() async {
    if (state.isActive) return;
    if (!ref.read(isPoseSupportedProvider)) {
      state = const PoseTrackingState(status: PoseTrackingStatus.unsupported);
      _log('Pose: not supported on this platform yet');
      return;
    }
    state = const PoseTrackingState(status: PoseTrackingStatus.starting);
    final settings = ref.read(poseSettingsProvider);
    final openWatch = Stopwatch()..start();
    final opened = await _openWithFallback(settings.processor);
    if (opened == null) return;
    final (detector, processor) = opened;
    // Turned off (or disposed) while the model was loading.
    if (!ref.mounted || state.status != PoseTrackingStatus.starting) {
      await detector.close();
      return;
    }
    _detector = detector;
    _minInterval = settings.minDetectionInterval;
    _log(
      'Pose: model loaded on ${processor.name.toUpperCase()} in '
      '${openWatch.elapsedMilliseconds} ms, '
      'max ${settings.maxDetectionsPerSecond}/s',
    );
    _resetCounters();
    _sinceLastDetection
      ..reset()
      ..start();
    _frames = ref.read(cameraFrameSourceProvider).frames().listen(_onFrame);
    _reportTimer = Timer.periodic(_reportInterval, (_) => _report());
    state = state.copyWith(status: PoseTrackingStatus.on, processor: processor);
  }

  Future<void> stop() async {
    if (!state.isActive) return;
    // Mark as off first, so an in-flight start() or detection backs out.
    state = const PoseTrackingState();
    _shareCleared();
    await _release();
    _log('Pose: off');
  }

  /// Tries [preferred]; if the GPU cannot run the model on this phone, falls
  /// back to the CPU. Returns null (and sets a failed state) if neither works.
  Future<(PoseDetector, PoseProcessor)?> _openWithFallback(
    PoseProcessor preferred,
  ) async {
    final factory = ref.read(poseDetectorFactoryProvider);
    final order = [
      preferred,
      if (preferred != PoseProcessor.cpu) PoseProcessor.cpu,
    ];
    Object? lastError;
    for (final processor in order) {
      final detector = factory(processor);
      try {
        await detector.open();
        return (detector, processor);
      } catch (error) {
        lastError = error;
        if (!ref.mounted) return null;
        _log('Pose: ${processor.name.toUpperCase()} failed: $error');
      }
    }
    if (ref.mounted) {
      state = PoseTrackingState(
        status: PoseTrackingStatus.failed,
        failureDetail: '$lastError',
      );
    }
    return null;
  }

  Future<void> _restart() async {
    await stop();
    if (ref.mounted) await start();
  }

  void _onFrame(CameraFrame frame) {
    _framesThisReport++;
    if (_isDetecting || _sinceLastDetection.elapsed < _minInterval) return;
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
      _share(detection.pose);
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

  /// Sends [pose] to the others, throttled; a lost body is sent at once so
  /// their skeleton disappears with it.
  void _share(BodyPose? pose) {
    if (pose == null) {
      _shareCleared();
      return;
    }
    final interval = ref.read(poseSendIntervalProvider);
    if (_sinceLastSend.isRunning && _sinceLastSend.elapsed < interval) return;
    _sinceLastSend
      ..reset()
      ..start();
    _isBodyShared = true;
    _send(PoseMessageMapper.toMessage(pose));
  }

  void _shareCleared() {
    if (!_isBodyShared) return;
    _isBodyShared = false;
    _sinceLastSend
      ..stop()
      ..reset();
    _send(PoseMessageMapper.cleared);
  }

  void _send(CallMessage message) {
    if (!ref.read(callControllerProvider).isLive) return;
    unawaited(
      ref.read(callMessengerProvider).send(message).catchError((Object error) {
        // Logged once per session: it would repeat 5 times a second.
        if (_hasLoggedSendError || !ref.mounted) return;
        _hasLoggedSendError = true;
        _log('Pose: sending to others failed: $error');
      }),
    );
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
    _hasLoggedSendError = false;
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
