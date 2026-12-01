import 'package:agora_poc/features/call/domain/call_engine.dart';
import 'package:agora_poc/features/call/domain/call_session.dart';
import 'package:agora_poc/features/call/presentation/providers/call_providers.dart';
import 'package:agora_poc/features/video_share/domain/exercise_video.dart';
import 'package:agora_poc/features/video_share/presentation/controllers/video_share_controller.dart';
import 'package:agora_poc/features/video_share/presentation/controllers/video_share_state.dart';
import 'package:agora_poc/features/video_share/presentation/providers/video_share_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/call_fakes.dart';

ExerciseVideo exercise(String id) => ExerciseVideo(
  id: id,
  title: 'Exercise $id',
  videoUrl: Uri.parse('https://cdn.example/$id.mp4'),
);

void main() {
  late CallTestHarness h;
  final squat = exercise('squat');
  final plank = exercise('plank');

  VideoShareState share() => h.container.read(videoShareControllerProvider);
  VideoShareController controller() =>
      h.container.read(videoShareControllerProvider.notifier);

  Future<void> joinAs(ParticipantRole role) async {
    h.keepAlive(callControllerProvider);
    await h.container
        .read(callControllerProvider.notifier)
        .join(testSession(role: role));
    h.engine.emit(const CallJoined(localUid: myUid, elapsedMs: 1));
    await settle();
  }

  Future<void> player(CallEvent event) async {
    h.engine.emit(event);
    await settle();
  }

  setUp(() {
    h = CallTestHarness();
    h.keepAlive(videoShareControllerProvider);
  });

  group('starting', () {
    test('the doctor shares a library video by its URL', () async {
      await joinAs(ParticipantRole.host);
      await controller().share(squat);

      expect(h.tokens.requests.last, 'room:$myVideoShareUid');
      expect(h.videoShare.calls, [
        'start:$myVideoShareUid:https://cdn.example/squat.mp4:token-2',
      ]);
      expect(share().status, VideoShareStatus.opening);
      expect(share().video, squat);
    });

    test('a patient (guest) cannot share a video', () async {
      await joinAs(ParticipantRole.guest);
      await controller().share(squat);

      expect(h.videoShare.calls, isEmpty);
    });

    test('nothing is shared outside a call', () async {
      await controller().share(squat);

      expect(h.videoShare.calls, isEmpty);
    });

    test('a video that cannot start says so until dismissed', () async {
      await joinAs(ParticipantRole.host);
      h.videoShare.startError = Exception('no network');
      await controller().share(squat);
      expect(share().hasFailed, isTrue);
      expect(share().isSharing, isFalse);

      controller().dismissFailure();
      expect(share().hasFailed, isFalse);
    });

    test('picking another video switches to it', () async {
      await joinAs(ParticipantRole.host);
      await controller().share(squat);
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.playing),
      );
      await controller().share(plank);
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.opening),
      );

      expect(h.videoShare.calls.last, startsWith('start:$myVideoShareUid:'));
      expect(h.videoShare.calls.last, contains('plank.mp4'));
      expect(share().video, plank);
      expect(share().position, Duration.zero);
    });

    test('the same video again is ignored while shared', () async {
      await joinAs(ParticipantRole.host);
      await controller().share(squat);
      await controller().share(squat);

      expect(h.videoShare.calls, hasLength(1));
    });
  });

  group('while shared', () {
    setUp(() async {
      await joinAs(ParticipantRole.host);
      await controller().share(squat);
      h.videoShare.calls.clear();
    });

    test('player events drive the controls', () async {
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.playing),
      );
      await player(
        const VideoShareProgress(
          position: Duration(seconds: 12),
          duration: Duration(seconds: 90),
        ),
      );

      expect(share().isPlaying, isTrue);
      expect(share().position, const Duration(seconds: 12));
      expect(share().duration, const Duration(seconds: 90));
    });

    test('play/pause follows what the player is doing', () async {
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.playing),
      );
      await controller().togglePlay();
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.paused),
      );
      await controller().togglePlay();

      expect(h.videoShare.calls, ['pause', 'play']);
    });

    test('seeking moves the slider at once', () async {
      await controller().seek(const Duration(seconds: 30));

      expect(share().position, const Duration(seconds: 30));
      expect(h.videoShare.calls, ['seek:30']);
    });

    test('stopped clears the controls', () async {
      await controller().stop();
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.stopped),
      );

      expect(h.videoShare.calls, ['stop']);
      expect(share().isSharing, isFalse);
      expect(share().video, isNull);
    });

    test('a player failure is shown', () async {
      await player(
        const VideoShareStateChanged(status: VideoShareStatus.failed),
      );

      expect(share().hasFailed, isTrue);
    });

    test('the call ending clears the controls', () async {
      await h.container.read(callControllerProvider.notifier).leave();
      await settle();

      expect(share().isSharing, isFalse);
    });
  });

  test('controls do nothing when no video is shared', () async {
    await joinAs(ParticipantRole.host);
    await controller().togglePlay();
    await controller().stop();

    expect(h.videoShare.calls, isEmpty);
  });
}
