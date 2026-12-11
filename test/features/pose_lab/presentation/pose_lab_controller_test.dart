import 'dart:async';

import 'package:agora_poc/features/call/domain/camera_frames.dart';
import 'package:agora_poc/features/pose/domain/pose_detector.dart';
import 'package:agora_poc/features/pose/presentation/providers/pose_providers.dart';
import 'package:agora_poc/features/pose_lab/domain/pose_lab_sources.dart';
import 'package:agora_poc/features/pose_lab/domain/pose_test_clip.dart';
import 'package:agora_poc/features/pose_lab/domain/reference_track.dart';
import 'package:agora_poc/features/pose_lab/presentation/controllers/pose_lab_controller.dart';
import 'package:agora_poc/features/pose_lab/presentation/controllers/pose_lab_state.dart';
import 'package:agora_poc/features/pose_lab/presentation/providers/pose_lab_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/call_fakes.dart';
import '../../../support/pose_fakes.dart';

class _FakeClipPlayer implements TestClipPlayer {
  final frameSource = FakeFrameSource();
  final _statuses = StreamController<TestClipStatus>.broadcast(sync: true);
  String? played;
  int stops = 0;
  Duration playPosition = const Duration(milliseconds: 500);

  void report(TestClipStatus status) => _statuses.add(status);

  @override
  Stream<TestClipStatus> get statuses => _statuses.stream;

  @override
  Future<void> play(String source) async => played = source;

  @override
  Stream<CameraFrame> frames() => frameSource.frames();

  @override
  Future<Duration> position() async => playPosition;

  @override
  Future<void> stop() async => stops++;
}

class _FakeFiles implements TestClipFiles {
  @override
  Future<String> localPathFor(Uri video) async =>
      '/cache/${video.pathSegments.last}';
}

class _FakeAnalyser implements PoseVideoAnalyser {
  int runs = 0;
  final models = <PoseModel>[];

  /// When set, analyse() waits on it (a slow reference pass).
  Completer<void>? gate;

  @override
  Future<ReferenceTrack> analyse(
    String path, {
    required PoseProcessor processor,
    required PoseModel model,
    required void Function(double progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    runs++;
    models.add(model);
    onProgress(0.5);
    await gate?.future;
    return ReferenceTrack([
      for (var ms = 0; ms <= 3000; ms += 40)
        ReferenceFrame(
          at: Duration(milliseconds: ms),
          pose: standingPose(),
        ),
    ]);
  }
}

void main() {
  late CallTestHarness h;
  late _FakeClipPlayer player;
  late _FakeAnalyser analyser;
  late FakeDetector detector;

  final clip = PoseTestClip(
    id: 'squats',
    title: 'Squats',
    tests: 'Moderate pace',
    videoUrl: Uri.parse('https://clips/squats.mp4'),
    sourcePage: Uri.parse('https://clips/squats'),
  );

  PoseLabState lab() => h.container.read(poseLabControllerProvider);
  PoseLabController controller() =>
      h.container.read(poseLabControllerProvider.notifier);

  setUp(() {
    player = _FakeClipPlayer();
    analyser = _FakeAnalyser();
    detector = FakeDetector()..nextPose = standingPose();
    h = CallTestHarness(
      extraOverrides: [
        testClipPlayerProvider.overrideWithValue(player),
        testClipFilesProvider.overrideWithValue(_FakeFiles()),
        poseVideoAnalyserProvider.overrideWithValue(analyser),
        poseDetectorFactoryProvider.overrideWithValue((processor, model) {
          detector.requested.add(processor);
          detector.requestedModels.add(model);
          return detector;
        }),
      ],
    );
    h.keepAlive(poseLabControllerProvider);
  });

  Future<void> settleAll() async {
    for (var i = 0; i < 5; i++) {
      await settle();
    }
  }

  test('plays the downloaded clip after its reference pass', () async {
    await controller().run(clip);
    await settleAll();

    expect(analyser.runs, 1);
    expect(player.played, '/cache/squats.mp4');
    expect(lab().phase, PoseLabPhase.playing);
    expect(detector.opens, 1);
  });

  test('the reference pass runs once per clip and processor', () async {
    await controller().run(clip);
    await settleAll();
    await controller().run(clip);
    await settleAll();

    expect(analyser.runs, 1);
  });

  test(
    'a different model gets its own reference pass, on that model',
    () async {
      await controller().run(clip);
      await settleAll();
      h.container.read(poseSettingsProvider.notifier).setModel(PoseModel.full);
      await controller().run(clip);
      await settleAll();

      expect(analyser.models, [PoseModel.lite, PoseModel.full]);
      expect(detector.requestedModels.last, PoseModel.full);
    },
  );

  test('a full run ends with both drawings scored', () async {
    await controller().run(clip);
    await settleAll();
    player.report(TestClipStatus.playing);
    player.frameSource.emit();
    await settleAll();
    // Long enough for the playback clock to anchor and samples to collect.
    await Future<void>.delayed(const Duration(milliseconds: 450));

    player.report(TestClipStatus.ended);
    await settleAll();

    final result = lab().result!;
    expect(lab().phase, PoseLabPhase.done);
    expect(result.detections.detections, greaterThan(0));
    // Every drawing of a body that matches the reference scores no error.
    expect(result.drawings, hasLength(11));
    for (final drawing in result.drawings) {
      expect(
        drawing.score!.handErrorPx,
        closeTo(0, 1e-6),
        reason: drawing.label,
      );
    }
    expect(detector.closes, 1);
  });

  test('stopping during the reference pass keeps nothing half-done', () async {
    analyser.gate = Completer<void>();
    final running = controller().run(clip);
    await settleAll();
    expect(lab().phase, PoseLabPhase.analysing);

    await controller().cancel();
    analyser.gate!.complete();
    await running;

    expect(lab().phase, PoseLabPhase.idle);
    expect(player.played, isNull);
    expect(h.container.read(referenceTrackCacheProvider), isEmpty);
  });

  test('a clip that cannot play says so and frees the model', () async {
    await controller().run(clip);
    await settleAll();

    player.report(TestClipStatus.failed);
    await settleAll();

    expect(lab().phase, PoseLabPhase.failed);
    expect(detector.closes, 1);
  });
}
