import 'dart:async';

import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_detection_loop.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/pose_fakes.dart';

void main() {
  late FakeFrameSource frames;
  late FakeDetector detector;
  late PoseDetectionLoop loop;
  var now = Duration.zero;
  final seen = <Duration>[];

  setUp(() {
    now = const Duration(seconds: 1);
    seen.clear();
    frames = FakeFrameSource();
    detector = FakeDetector();
    loop = PoseDetectionLoop(
      frames: frames.frames(),
      detector: detector,
      minInterval: Duration.zero,
      clock: () => now,
      onDetection: (_, frameAt) => seen.add(frameAt),
      onError: (_) {},
    );
  });

  tearDown(() => loop.cancel());

  /// One frame arrives now, and its detection finishes [took] later.
  Future<void> detectOne(BodyPose? pose, {required Duration took}) async {
    final gate = Completer<void>();
    detector
      ..nextPose = pose
      ..gate = gate;
    frames.emit();
    now += took;
    gate.complete();
    await pumpEventQueue();
  }

  BodyPose handsHidden() => BodyPose(
    imageWidth: 180,
    imageHeight: 320,
    points: [
      for (final landmark in BodyLandmark.values)
        PosePoint(
          x: 0.5,
          y: 0.5,
          z: 0,
          visibility: landmark == BodyLandmark.leftWrist ? 0.1 : 0.9,
        ),
    ],
  );

  test('times each detection from its frame arriving', () async {
    await detectOne(standingPose(), took: const Duration(milliseconds: 90));
    await detectOne(standingPose(), took: const Duration(milliseconds: 110));

    final report = loop.takeReport();
    expect(report.detections, 2);
    expect(report.averageLatencyMs, 100);
    expect(seen.first, const Duration(seconds: 1));
  });

  test(
    'counts lost bodies and lost hands for the fast-movement test',
    () async {
      await detectOne(standingPose(), took: const Duration(milliseconds: 50));
      await detectOne(handsHidden(), took: const Duration(milliseconds: 50));
      await detectOne(null, took: const Duration(milliseconds: 50));
      await detectOne(standingPose(), took: const Duration(milliseconds: 50));

      final report = loop.takeReport();
      expect(report.bodyMissingShare, 0.25);
      // 1 of the 3 detections that found a body.
      expect(report.handsMissingShare, closeTo(1 / 3, 1e-9));
    },
  );

  test('a report starts counting again once taken', () async {
    await detectOne(standingPose(), took: const Duration(milliseconds: 50));
    loop.takeReport();

    expect(loop.takeReport().detections, 0);
  });

  test('reports add up over a longer window', () {
    const a = PoseLoopReport(
      detections: 2,
      totalLatencyMs: 200,
      totalCycleMs: 240,
      cycles: 2,
      frameWidth: 720,
      frameHeight: 1280,
    );
    const b = PoseLoopReport(detections: 2, totalLatencyMs: 100);

    expect((a + b).averageLatencyMs, 75);
    expect((a + b).averageCycleMs, 120);
    // A window without frames keeps the size seen before.
    expect((a + b).frameWidth, 720);
  });

  group('where the time between detections goes', () {
    test('waiting for the next frame, and the whole cycle', () async {
      await detectOne(standingPose(), took: const Duration(milliseconds: 90));
      // The next frame comes 25 ms after it was asked for.
      now += const Duration(milliseconds: 25);
      await detectOne(standingPose(), took: const Duration(milliseconds: 90));

      final report = loop.takeReport();
      expect(report.averageFrameWaitMs, 25);
      expect(report.averageCycleMs, 115);
      expect(report.averageHeldBackMs, 0);
      expect((report.frameWidth, report.frameHeight), (4, 4));
    });

    test('time held back to stay under the chosen rate', () async {
      await loop.cancel();
      loop = PoseDetectionLoop(
        frames: frames.frames(),
        detector: detector,
        minInterval: const Duration(milliseconds: 100),
        clock: () => now,
        onDetection: (_, _) {},
        onError: (_) {},
      );

      await detectOne(standingPose(), took: const Duration(milliseconds: 40));

      expect(loop.takeReport().averageHeldBackMs, 60);
    });

    test('hand-off is the delay not spent on the device', () {
      const report = PoseLoopReport(
        detections: 1,
        totalLatencyMs: 100,
        totalInferenceMs: 80,
      );

      expect(report.averageHandOffMs, 20);
    });
  });
}
