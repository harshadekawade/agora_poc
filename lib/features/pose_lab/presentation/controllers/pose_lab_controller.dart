import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';

import '../../../call/presentation/providers/call_providers.dart';
import '../../../pose/domain/body_pose.dart';
import '../../../pose/domain/pose_detection_loop.dart';
import '../../../pose/domain/pose_detector.dart';
import '../../../pose/domain/pose_motion.dart';
import '../../../pose/domain/pose_rhythm.dart';
import '../../../pose/presentation/controllers/pose_rates_log.dart';
import '../../../pose/presentation/providers/pose_providers.dart';
import '../../domain/pose_lab_sources.dart';
import '../../domain/pose_scorer.dart';
import '../../domain/pose_test_clip.dart';
import '../../domain/reference_track.dart';
import '../providers/pose_lab_providers.dart';
import 'pose_lab_state.dart';

/// Tests movement tracking on a stock clip instead of a person:
///
/// 1. downloads the clip (once);
/// 2. reference pass: every frame analysed without time pressure (cached
///    per clip and processor), which says where each joint really is;
/// 3. live pass: the clip plays and is tracked exactly like a camera (same
///    loop, model and settings). About 60 times a second it records what
///    each drawing setting in [_drawings] would show, with the clip's
///    position at that moment;
/// 4. scores every drawing against the reference ([PoseScorer]).
///
/// All drawings come from the same detections, so the comparison is fair
/// and one run shows which smoothing/prediction setting helps on that clip.
class PoseLabController extends Notifier<PoseLabState> {
  static const _sampleEvery = Duration(milliseconds: 16);
  static const _reportEvery = Duration(seconds: 1);
  static const _positionEvery = Duration(milliseconds: 200);

  /// The playback clock is re-anchored to the player only when it drifts
  /// more than this: the player's own position moves in frame-sized steps.
  static const _maxDrift = Duration(milliseconds: 80);

  /// The reference analyses frames at half size, like the live path; scores
  /// are reported in pixels of the clip itself.
  static const _analysisScale = 2;

  /// Drawings scored in every run: raw detections, then [PoseMotion] with
  /// growing prediction, then with a turn cool-down, braking into turns,
  /// a cap at the recent range, both, then following the rhythm of a
  /// repeated movement. "Predict 150 ms" (the default config) is what the
  /// call draws.
  static const _drawings = <(String, PoseMotionConfig?)>[
    (PocStrings.poseLabRaw, null),
    (PocStrings.poseLabSmoothOnly, PoseMotionConfig(maxLead: Duration.zero)),
    (
      PocStrings.poseLabPredict50,
      PoseMotionConfig(maxLead: Duration(milliseconds: 50)),
    ),
    (
      PocStrings.poseLabPredict100,
      PoseMotionConfig(maxLead: Duration(milliseconds: 100)),
    ),
    (PocStrings.poseLabPredict150, PoseMotionConfig()),
    (
      PocStrings.poseLabAdaptive150,
      PoseMotionConfig(turnCooldown: Duration(milliseconds: 400)),
    ),
    (PocStrings.poseLabBraking150, PoseMotionConfig(brakeWhenSlowing: true)),
    (PocStrings.poseLabRange150, PoseMotionConfig(rangeWindow: _rangeWindow)),
    (
      PocStrings.poseLabBrakingRange150,
      PoseMotionConfig(brakeWhenSlowing: true, rangeWindow: _rangeWindow),
    ),
    (PocStrings.poseLabRhythm, PoseMotionConfig(rhythm: PoseRhythmConfig())),
    (
      PocStrings.poseLabRhythmBraking,
      PoseMotionConfig(brakeWhenSlowing: true, rhythm: PoseRhythmConfig()),
    ),
  ];

  /// The reference is fed to the rep search at about the live detection
  /// rate, so both search alike.
  static const _referenceRhythmEvery = Duration(milliseconds: 75);

  /// About two reps of a fast exercise (jumping jacks take ~1 s each).
  static const _rangeWindow = Duration(seconds: 2);

  /// Increases with every run; an older run that is still working backs out.
  int _run = 0;

  /// Held here, not re-read, so release works while the provider disposes.
  PoseDetector? _detector;
  TestClipPlayer? _player;
  PoseDetectionLoop? _loop;
  StreamSubscription<TestClipStatus>? _statuses;
  final _timers = <Timer>[];

  @override
  PoseLabState build() {
    ref.onDispose(() {
      _run++;
      unawaited(_release());
    });
    return const PoseLabState();
  }

  /// Tests [clip] from the start; cancels a test already running.
  Future<void> run(PoseTestClip clip) async {
    final run = ++_run;
    await _release();
    if (!_isCurrent(run)) return;
    state = PoseLabState(phase: PoseLabPhase.downloading, clip: clip);
    try {
      await _ensureEngine();
      final path = await ref
          .read(testClipFilesProvider)
          .localPathFor(clip.videoUrl);
      if (!_isCurrent(run)) return;
      final settings = ref.read(poseSettingsProvider);
      final processor = settings.processor;
      final model = settings.model;
      final reference = await _referenceFor(clip, path, processor, model, run);
      if (reference == null || !_isCurrent(run)) return;
      await _play(clip, path, reference, processor, model, run);
    } catch (error) {
      if (!_isCurrent(run)) return;
      state = state.copyWith(phase: PoseLabPhase.failed, failure: '$error');
      _log('Pose lab: ${clip.title} failed: $error');
      await _release();
    }
  }

  /// Stops the running test, if any.
  Future<void> cancel() async {
    _run++;
    await _release();
    if (ref.mounted) state = const PoseLabState();
  }

  bool _isCurrent(int run) => ref.mounted && run == _run;

  PoseClock get _clock => ref.read(poseClockProvider);

  Future<void> _ensureEngine() async {
    if (ref.read(agoraEngineHostProvider).isInitialized) return;
    await ref
        .read(callEngineProvider)
        .initialize(appId: ref.read(agoraConfigProvider).appId);
  }

  Future<ReferenceTrack?> _referenceFor(
    PoseTestClip clip,
    String path,
    PoseProcessor processor,
    PoseModel model,
    int run,
  ) async {
    final cache = ref.read(referenceTrackCacheProvider);
    // The reference runs the same model as the live pass, so the score
    // measures drawing and timing, not one model against another.
    final key = '${clip.id}/${processor.name}/${model.name}';
    final cached = cache[key];
    if (cached != null) return cached;
    state = state.copyWith(phase: PoseLabPhase.analysing, progress: 0);
    final watch = Stopwatch()..start();
    final reference = await ref
        .read(poseVideoAnalyserProvider)
        .analyse(
          path,
          processor: processor,
          model: model,
          onProgress: (progress) {
            if (_isCurrent(run)) state = state.copyWith(progress: progress);
          },
          isCancelled: () => !_isCurrent(run),
        );
    // A cancelled pass is incomplete: never cache or use it.
    if (!_isCurrent(run)) return null;
    cache[key] = reference;
    _log(
      'Pose lab: reference for ${clip.title}: ${reference.frames.length} '
      'frames in ${watch.elapsed.inSeconds} s, body in '
      '${(reference.bodyFoundShare * 100).round()}%',
    );
    return reference;
  }

  Future<void> _play(
    PoseTestClip clip,
    String path,
    ReferenceTrack reference,
    PoseProcessor preferred,
    PoseModel model,
    int run,
  ) async {
    final (detector, processor) = await openPoseDetector(
      ref.read(poseDetectorFactoryProvider),
      preferred,
      model: model,
      onFailed: (processor, error) =>
          _log('Pose lab: ${processor.name.toUpperCase()} failed: $error'),
    );
    if (!_isCurrent(run)) {
      await detector.close();
      return;
    }
    _detector = detector;
    final player = ref.read(testClipPlayerProvider);
    _player = player;
    final motions = [
      for (final (_, config) in _drawings)
        config == null ? null : PoseMotion(config: config),
    ];
    final samples = [for (final _ in _drawings) <PoseScoreSample>[]];
    final rhythms = [for (final _ in _drawings) _RhythmStats()];
    var detections = const PoseLoopReport();
    TimedPose? latest;
    ({Duration position, Duration at})? anchor;
    Duration? startedAt;

    _statuses = player.statuses.listen((status) {
      if (!_isCurrent(run)) return;
      if (status == TestClipStatus.playing) startedAt ??= _clock();
      if (status == TestClipStatus.failed) {
        state = state.copyWith(
          phase: PoseLabPhase.failed,
          failure: 'The clip could not be played',
        );
        unawaited(_release());
      }
      if (status != TestClipStatus.ended) return;
      unawaited(
        _finish(
          clip: clip,
          processor: processor,
          model: model,
          reference: reference,
          samples: samples,
          rhythms: rhythms,
          detections:
              detections + (_loop?.takeReport() ?? const PoseLoopReport()),
          playedFor: _clock() - (startedAt ?? _clock()),
          run: run,
        ),
      );
    });

    // Started first: the player (its frames and its view) exists only once a
    // clip is opened.
    _log(
      'Pose lab: playing ${clip.title}, ${model.name} model on '
      '${processor.name}',
    );
    await player.play(path);
    if (!_isCurrent(run)) return;
    state = state.copyWith(phase: PoseLabPhase.playing, sample: () => null);

    _loop = PoseDetectionLoop(
      frames: player.frames(),
      detector: detector,
      minInterval: ref.read(poseSettingsProvider).minDetectionInterval,
      clock: _clock,
      onDetection: (detection, frameAt) {
        if (!_isCurrent(run)) return;
        final pose = detection.pose;
        latest = pose == null ? null : TimedPose(pose, frameAt);
        for (var i = 0; i < motions.length; i++) {
          final motion = motions[i];
          if (motion == null) continue;
          if (latest case final sample?) {
            motion.add(sample);
          } else {
            motion.markLost(frameAt);
          }
          if (motion.config.rhythm != null) rhythms[i].record(motion);
        }
        state = state.copyWith(sample: () => latest);
      },
      onError: (error) => _log('Pose lab: detection error: $error'),
    );

    // Where the clip is on screen, on the pose clock.
    _timers.add(
      Timer.periodic(_positionEvery, (_) async {
        final asked = _clock();
        final position = await player.position();
        final now = _clock();
        if (!_isCurrent(run) || position == Duration.zero) return;
        final at = asked + (now - asked) ~/ 2;
        final current = anchor;
        final expected = current == null
            ? null
            : current.position + (at - current.at);
        if (expected == null || (expected - position).abs() > _maxDrift) {
          anchor = (position: position, at: at);
        }
      }),
    );
    // What each drawing shows, about once per screen frame.
    _timers.add(
      Timer.periodic(_sampleEvery, (_) {
        final current = anchor;
        if (!_isCurrent(run) || current == null) return;
        final now = _clock();
        final videoTime = current.position + (now - current.at);
        for (var i = 0; i < motions.length; i++) {
          samples[i].add(
            PoseScoreSample(
              videoTime: videoTime,
              shown: motions[i]?.at(now) ?? latest?.pose,
            ),
          );
        }
      }),
    );
    _timers.add(
      Timer.periodic(_reportEvery, (_) {
        final loop = _loop;
        if (!_isCurrent(run) || loop == null) return;
        final report = loop.takeReport();
        detections += report;
        state = state.copyWith(
          detectionsPerSecond: report.detections.toDouble(),
          averageLatencyMs: report.averageLatencyMs,
        );
      }),
    );
  }

  Future<void> _finish({
    required PoseTestClip clip,
    required PoseProcessor processor,
    required PoseModel model,
    required ReferenceTrack reference,
    required List<List<PoseScoreSample>> samples,
    required List<_RhythmStats> rhythms,
    required PoseLoopReport detections,
    required Duration playedFor,
    required int run,
  }) async {
    await _release();
    if (!_isCurrent(run)) return;
    final scorer = ref.read(poseScorerProvider);
    final size = reference.imageSize;
    final width = size.width * _analysisScale;
    final height = size.height * _analysisScale;
    final result = PoseLabResult(
      clip: clip,
      processor: processor,
      model: model,
      drawings: [
        for (var i = 0; i < _drawings.length; i++)
          PoseLabDrawingScore(
            label: _drawings[i].$1,
            score: scorer.score(
              reference,
              samples[i],
              clipWidth: width,
              clipHeight: height,
            ),
          ),
      ],
      detections: detections,
      playedFor: playedFor,
      referenceBodyShare: reference.bodyFoundShare,
    );
    state = state.copyWith(
      phase: PoseLabPhase.done,
      result: result,
      sample: () => null,
    );
    _log(
      'Pose lab: ${clip.title}: '
      '${poseRatesLogLine(detections, window: playedFor)}, '
      // The most detections the clip can give.
      'clip ${reference.framesPerSecond.toStringAsFixed(1)} fps',
    );
    final referenceRep = _referenceRep(reference);
    for (var i = 0; i < result.drawings.length; i++) {
      final drawing = result.drawings[i];
      _logScore(
        drawing.label,
        drawing.score,
        rhythms[i].logNote(referenceRep: referenceRep),
      );
    }
  }

  /// The rep length the rep search finds on the reference (the median while
  /// locked on), to check the live search locks onto the right rhythm.
  static Duration? _referenceRep(ReferenceTrack reference) {
    final rhythm = PoseRhythm();
    final reps = <Duration>[];
    Duration? fedAt;
    for (final frame in reference.frames) {
      final pose = frame.pose;
      if (pose == null) {
        rhythm.clear();
        continue;
      }
      final lastFed = fedAt;
      if (lastFed != null && frame.at - lastFed < _referenceRhythmEvery) {
        continue;
      }
      rhythm.add(pose, frame.at);
      fedAt = frame.at;
      final rep = rhythm.rep;
      if (rhythm.isLocked && rep != null) reps.add(rep);
    }
    return _median(reps);
  }

  void _logScore(String label, TrackingScore? score, [String note = '']) {
    if (score == null) {
      _log('Pose lab: $label: nothing to compare$note');
      return;
    }
    _log(
      'Pose lab: $label: hands ${score.handErrorPx.round()} px avg, '
      '${score.handErrorP95Px.round()} px p95, '
      '${(score.handsWithinTolerance * 100).round()}% on target, '
      'body ${score.bodyErrorPx.round()} px, '
      'angles ${PocStrings.poseLabDegrees(score.angleErrorDeg)} avg, '
      '${PocStrings.poseLabDegrees(score.angleErrorP95Deg)} p95, '
      'lag ${score.lagMs} ms${_timingCheckLog(score.timingCheck)}$note',
    );
  }

  /// Why a clip scores badly: timing, place or size (see [TimingCheck]).
  static String _timingCheckLog(TimingCheck? check) {
    if (check == null) return '';
    final ratio = check.sizeRatio;
    return ' · check: best shift ${check.bestShiftMs} ms → '
        '${(check.handsWithinTolerance * 100).round()}% on target, '
        'hands ${check.handErrorPx.round()} px, '
        'offset ${check.offsetXPx.round()}/${check.offsetYPx.round()} px, '
        'size ×${ratio == null ? '–' : ratio.toStringAsFixed(2)}';
  }

  Future<void> _release() async {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    await _statuses?.cancel();
    _statuses = null;
    final loop = _loop;
    _loop = null;
    await loop?.cancel();
    final detector = _detector;
    _detector = null;
    await detector?.close();
    final player = _player;
    _player = null;
    await player?.stop();
  }

  void _log(String message) {
    if (!ref.mounted) return;
    ref.read(callLogProvider.notifier).add(message);
  }
}

Duration? _median(List<Duration> values) {
  if (values.isEmpty) return null;
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

/// How often a rhythm drawing was locked on, and to which rep length.
class _RhythmStats {
  var _detections = 0;
  final _reps = <Duration>[];

  void record(PoseMotion motion) {
    _detections++;
    final rep = motion.rhythmRep;
    if (rep != null) _reps.add(rep);
  }

  /// For the drawing's log line; empty for drawings without a rhythm.
  String logNote({required Duration? referenceRep}) {
    if (_detections == 0) return '';
    final locked = (_reps.length * 100 / _detections).round();
    return ' · rhythm: locked $locked%, '
        'rep ${_seconds(_median(_reps))} '
        '(reference ${_seconds(referenceRep)})';
  }

  static String _seconds(Duration? value) => value == null
      ? '–'
      : '${(value.inMilliseconds / 1000).toStringAsFixed(2)} s';
}
