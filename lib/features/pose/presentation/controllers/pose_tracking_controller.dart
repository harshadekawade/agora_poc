import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/domain/call_message.dart';
import '../../../call/presentation/controllers/call_controller.dart';
import '../../../call/presentation/providers/call_providers.dart';
import '../../../call/presentation/state/call_state.dart';
import '../../domain/body_pose.dart';
import '../../domain/pose_detection_loop.dart';
import '../../domain/pose_detector.dart';
import '../../domain/pose_message_mapper.dart';
import '../providers/pose_providers.dart';
import 'pose_rates_log.dart';
import 'pose_settings_controller.dart';
import 'pose_tracking_state.dart';

/// Runs pose detection on our own camera during a call.
///
/// The model runs on at most one frame at a time and no more often than
/// [PoseSettings] allows (see [PoseDetectionLoop]). While it runs, the call
/// sends our camera at a higher frame rate, so movement looks smooth to the
/// others.
///
/// While in a call, the pose is also sent to the others (a few hundred
/// bytes, at most every [poseSendIntervalProvider]), with how old it is, so
/// they can draw our skeleton over our video and predict it to "now".
class PoseTrackingController extends Notifier<PoseTrackingState> {
  static const _reportInterval = Duration(seconds: 1);

  /// Rates go to the event log every this many reports (seconds).
  static const _logEveryReports = 5;

  final _sinceLastSend = Stopwatch();

  /// We sent a body that the others are still drawing.
  bool _isBodyShared = false;
  bool _hasLoggedSendError = false;
  PoseDetectionLoop? _loop;
  Timer? _reportTimer;

  /// Held here, not re-read, so release works while the provider disposes.
  PoseDetector? _detector;
  int _reportsSinceLog = 0;
  bool _hasLoggedDetectError = false;

  /// Detections since the last log line.
  PoseLoopReport _logWindow = const PoseLoopReport();

  @override
  PoseTrackingState build() {
    ref.listen<CallState>(callControllerProvider, (previous, next) {
      if (previous?.isLive == true && !next.isLive) unawaited(stop());
    });
    // New settings apply straight away: restart with them.
    ref.listen<PoseSettings>(poseSettingsProvider, (previous, next) {
      final needsRestart = previous == null || next.needsRestartFrom(previous);
      if (needsRestart && state.status == PoseTrackingStatus.on) {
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
    final opened = await _openWithFallback(settings.processor, settings.model);
    if (opened == null) return;
    final (detector, processor) = opened;
    // Turned off (or disposed) while the model was loading.
    if (!ref.mounted || state.status != PoseTrackingStatus.starting) {
      await detector.close();
      return;
    }
    _detector = detector;
    _log(
      'Pose: ${settings.model.name} model loaded on '
      '${processor.name.toUpperCase()} in '
      '${openWatch.elapsedMilliseconds} ms, '
      'max ${settings.maxDetectionsPerSecond}/s',
    );
    _resetCounters();
    _loop = PoseDetectionLoop(
      frames: ref.read(cameraFrameSourceProvider).frames(),
      detector: detector,
      minInterval: settings.minDetectionInterval,
      clock: _clock,
      onDetection: _onDetection,
      onError: _onDetectError,
    );
    _reportTimer = Timer.periodic(_reportInterval, (_) => _report());
    state = state.copyWith(
      status: PoseTrackingStatus.on,
      processor: processor,
      model: settings.model,
    );
    _callController.setOwnPoseTracking(true);
  }

  Future<void> stop() async {
    if (!state.isActive) return;
    // Mark as off first, so an in-flight start() or detection backs out.
    state = const PoseTrackingState();
    _shareCleared();
    _callController.setOwnPoseTracking(false);
    await _release();
    _log('Pose: off');
  }

  PoseClock get _clock => ref.read(poseClockProvider);

  CallController get _callController =>
      ref.read(callControllerProvider.notifier);

  /// Opens the model (GPU → CPU fallback). Returns null, with a failed
  /// state, if neither works.
  Future<(PoseDetector, PoseProcessor)?> _openWithFallback(
    PoseProcessor preferred,
    PoseModel model,
  ) async {
    try {
      return await openPoseDetector(
        ref.read(poseDetectorFactoryProvider),
        preferred,
        model: model,
        onFailed: (processor, error) {
          if (ref.mounted) {
            _log('Pose: ${processor.name.toUpperCase()} failed: $error');
          }
        },
      );
    } catch (error) {
      if (ref.mounted) {
        state = PoseTrackingState(
          status: PoseTrackingStatus.failed,
          failureDetail: '$error',
        );
      }
      return null;
    }
  }

  Future<void> _restart() async {
    await stop();
    if (ref.mounted) await start();
  }

  void _onDetection(PoseDetection detection, Duration frameAt) {
    if (!ref.mounted || state.status != PoseTrackingStatus.on) return;
    final pose = detection.pose;
    final sample = pose == null ? null : TimedPose(pose, frameAt);
    state = state.copyWith(sample: () => sample);
    _share(sample);
  }

  void _onDetectError(Object error) {
    // Logged once per session: a bad frame repeats every 100 ms.
    if (_hasLoggedDetectError || !ref.mounted) return;
    _hasLoggedDetectError = true;
    _log('Pose: detection error: $error');
  }

  /// Sends [sample] to the others, throttled, with its age; a lost body is
  /// sent at once so their skeleton disappears with it.
  void _share(TimedPose? sample) {
    if (sample == null) {
      _shareCleared();
      return;
    }
    final interval = ref.read(poseSendIntervalProvider);
    if (_sinceLastSend.isRunning && _sinceLastSend.elapsed < interval) return;
    _sinceLastSend
      ..reset()
      ..start();
    _isBodyShared = true;
    final age = _clock() - sample.takenAt;
    _send(PoseMessageMapper.toMessage(sample.pose, ageMs: age.inMilliseconds));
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
        // Logged once per session: it would repeat several times a second.
        if (_hasLoggedSendError || !ref.mounted) return;
        _hasLoggedSendError = true;
        _log('Pose: sending to others failed: $error');
      }),
    );
  }

  void _report() {
    final loop = _loop;
    if (!ref.mounted || state.status != PoseTrackingStatus.on || loop == null) {
      return;
    }
    final seconds = _reportInterval.inMilliseconds / 1000;
    final report = loop.takeReport();
    state = state.copyWith(
      detectionsPerSecond: report.detections / seconds,
      averageInferenceMs: report.averageInferenceMs,
      averageLatencyMs: report.averageLatencyMs,
    );
    _logWindow += report;
    if (++_reportsSinceLog < _logEveryReports) return;
    final window = _logWindow;
    _reportsSinceLog = 0;
    _logWindow = const PoseLoopReport();
    _log(
      'Pose: '
      '${poseRatesLogLine(window, window: _reportInterval * _logEveryReports)}',
    );
  }

  void _resetCounters() {
    _reportsSinceLog = 0;
    _logWindow = const PoseLoopReport();
    _hasLoggedDetectError = false;
    _hasLoggedSendError = false;
  }

  Future<void> _release() async {
    _reportTimer?.cancel();
    _reportTimer = null;
    final loop = _loop;
    _loop = null;
    await loop?.cancel();
    final detector = _detector;
    _detector = null;
    await detector?.close();
  }

  void _log(String message) {
    if (!ref.mounted) return;
    ref.read(callLogProvider.notifier).add(message);
  }
}
