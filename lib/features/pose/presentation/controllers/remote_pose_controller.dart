import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/domain/call_engine.dart';
import '../../../call/domain/call_message.dart';
import '../../../call/domain/call_messenger.dart';
import '../../../call/presentation/providers/call_providers.dart';
import '../../domain/body_pose.dart';
import '../../domain/pose_message_mapper.dart';
import '../providers/pose_providers.dart';

/// Latest body pose of each other participant (uid → pose), received over
/// the call, so their skeleton can be drawn over their video. Each is timed
/// by when the sender's camera saw it (arrival minus its age), so it can be
/// predicted to "now" like our own.
///
/// A pose that stops arriving is dropped after [remotePoseStaleAfterProvider]
/// so a frozen skeleton never lingers over live video.
class RemotePoseController extends Notifier<Map<int, TimedPose>> {
  final _staleTimers = <int, Timer>{};

  @override
  Map<int, TimedPose> build() {
    final events = ref.watch(callEngineProvider).events.listen(_onEvent);
    ref.onDispose(() {
      events.cancel();
      _cancelTimers();
    });
    return const {};
  }

  void _onEvent(CallEvent event) {
    if (!ref.mounted) return;
    switch (event) {
      case CallJoined():
        _cancelTimers();
        state = const {};
      case RemoteUserLeft(:final uid):
        _remove(uid);
      case DataMessageReceived(:final fromUid):
        if (CallMessenger.read(event) case final PoseMessage message) {
          _onPose(fromUid, message);
        }
      default:
        break;
    }
  }

  void _onPose(int uid, PoseMessage message) {
    final pose = PoseMessageMapper.fromMessage(message);
    if (pose == null) {
      _remove(uid);
      return;
    }
    final seenAt =
        ref.read(poseClockProvider)() - Duration(milliseconds: message.ageMs);
    state = {...state, uid: TimedPose(pose, seenAt)};
    _staleTimers[uid]?.cancel();
    _staleTimers[uid] = Timer(
      ref.read(remotePoseStaleAfterProvider),
      () => _remove(uid),
    );
  }

  void _remove(int uid) {
    _staleTimers.remove(uid)?.cancel();
    if (!ref.mounted || !state.containsKey(uid)) return;
    state = Map.of(state)..remove(uid);
  }

  void _cancelTimers() {
    for (final timer in _staleTimers.values) {
      timer.cancel();
    }
    _staleTimers.clear();
  }
}
