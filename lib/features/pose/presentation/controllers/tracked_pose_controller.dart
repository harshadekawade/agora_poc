import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/presentation/providers/call_providers.dart';
import '../../../call/presentation/state/participant_names.dart';
import '../../domain/body_pose.dart';
import '../../domain/pose_detection_loop.dart';
import '../../domain/pose_detector.dart';
import '../providers/pose_providers.dart';
import 'pose_rates_log.dart';
import 'pose_settings_controller.dart';
import 'pose_tracking_state.dart';

/// Doctor side: finds the body of the person the doctor chose to track
/// (`CallState.trackedUid`) in that person's video as it arrives here.
///
/// It reads the decoded video, so the skeleton belongs to exactly the
/// picture the doctor sees (no drift against it), nothing runs on the
/// patient's phone, and any patient device works. Uses the same model,
/// settings and pacing as tracking our own camera.
class TrackedPoseController extends Notifier<PoseTrackingState> {
  static const _reportInterval = Duration(seconds: 1);

  /// Rates go to the event log every this many reports (seconds).
  static const _logEveryReports = 5;

  /// Held here, not re-read, so release works while the provider disposes.
  PoseDetector? _detector;
  PoseDetectionLoop? _loop;
  Timer? _reportTimer;

  /// Increases with every change of who is tracked; an older start that is
  /// still loading the model backs out.
  int _generation = 0;
  int _reportsSinceLog = 0;
  bool _hasLoggedDetectError = false;

  /// Detections since the last log line.
  PoseLoopReport _logWindow = const PoseLoopReport();

  @override
  PoseTrackingState build() {
    ref.listen<int?>(
      callControllerProvider.select(
        (call) => call.isLive ? call.trackedUid : null,
      ),
      (previous, next) {
        // Deferred: the first call can come while build() is still running,
        // before there is a state to read.
        if (previous != next) scheduleMicrotask(() => _track(next));
      },
      // Someone may already be chosen when this starts.
      fireImmediately: true,
    );
    // New settings apply straight away: restart with them.
    ref.listen<PoseSettings>(poseSettingsProvider, (previous, next) {
      final needsRestart = previous == null || next.needsRestartFrom(previous);
      if (needsRestart && state.isActive) {
        unawaited(_track(ref.read(callControllerProvider).trackedUid));
      }
    });
    ref.onDispose(() {
      _generation++;
      unawaited(_release());
    });
    return const PoseTrackingState();
  }

  Future<void> _track(int? uid) async {
    final generation = ++_generation;
    final wasActive = state.isActive;
    await _release();
    if (!ref.mounted || generation != _generation) return;
    if (uid == null) {
      state = const PoseTrackingState();
      if (wasActive) _log('Movement tracking: off');
      return;
    }
    if (!ref.read(isPoseSupportedProvider)) {
      state = const PoseTrackingState(status: PoseTrackingStatus.unsupported);
      _log('Movement tracking: not supported on this phone yet');
      return;
    }

    state = const PoseTrackingState(status: PoseTrackingStatus.starting);
    final settings = ref.read(poseSettingsProvider);
    final opened = await _open(settings.processor, settings.model, generation);
    if (opened == null) return;
    final (detector, processor) = opened;
    if (!ref.mounted || generation != _generation) {
      await detector.close();
      return;
    }
    _detector = detector;
    _reportsSinceLog = 0;
    _logWindow = const PoseLoopReport();
    _hasLoggedDetectError = false;
    _loop = PoseDetectionLoop(
      frames: ref.read(remoteVideoFrameSourceProvider).framesOf(uid),
      detector: detector,
      minInterval: settings.minDetectionInterval,
      clock: ref.read(poseClockProvider),
      onDetection: _onDetection,
      onError: _onDetectError,
    );
    _reportTimer = Timer.periodic(_reportInterval, (_) => _report());
    state = state.copyWith(
      status: PoseTrackingStatus.on,
      processor: processor,
      model: settings.model,
    );
    final name = ref.read(callControllerProvider).nameOfUid(uid);
    _log(
      'Movement tracking: $name, ${settings.model.name} model on '
      '${processor.name.toUpperCase()}, '
      'max ${settings.maxDetectionsPerSecond}/s',
    );
  }

  /// Opens the model (GPU → CPU fallback); null, with a failed state, if
  /// neither works or another person was chosen meanwhile.
  Future<(PoseDetector, PoseProcessor)?> _open(
    PoseProcessor preferred,
    PoseModel model,
    int generation,
  ) async {
    try {
      return await openPoseDetector(
        ref.read(poseDetectorFactoryProvider),
        preferred,
        model: model,
        onFailed: (processor, error) {
          if (ref.mounted) {
            _log(
              'Movement tracking: ${processor.name.toUpperCase()} failed: '
              '$error',
            );
          }
        },
      );
    } catch (error) {
      if (ref.mounted && generation == _generation) {
        state = PoseTrackingState(
          status: PoseTrackingStatus.failed,
          failureDetail: '$error',
        );
      }
      return null;
    }
  }

  void _onDetection(PoseDetection detection, Duration frameAt) {
    if (!ref.mounted || state.status != PoseTrackingStatus.on) return;
    final pose = detection.pose;
    state = state.copyWith(
      sample: () => pose == null ? null : TimedPose(pose, frameAt),
    );
  }

  void _onDetectError(Object error) {
    // Logged once per person: a bad frame repeats every 100 ms.
    if (_hasLoggedDetectError || !ref.mounted) return;
    _hasLoggedDetectError = true;
    _log('Movement tracking: detection error: $error');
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
      'Movement tracking: '
      '${poseRatesLogLine(window, window: _reportInterval * _logEveryReports)}',
    );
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
