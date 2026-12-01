import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/call_engine.dart';
import '../../domain/call_metrics.dart';
import '../providers/call_providers.dart';
import '../state/feature_states.dart';
import '../state/participant_names.dart';

/// Live numbers for the stats overlay, updated about every 2 seconds.
///
/// Every [logEveryReports] reports the video numbers also go to the event
/// log (and logcat), so delay and freezes can be compared between builds
/// without watching the overlay.
class StatsController extends Notifier<StatsState> {
  /// Agora reports about every 2 seconds, so this logs about every 10.
  static const logEveryReports = 5;

  final _reportsSinceLog = <int, int>{};
  final _audioReportsSinceLog = <int, int>{};

  /// Loudest volume (0–255) heard from each uid since its last audio log.
  final _loudestSinceLog = <int, int>{};
  int _localReportsSinceLog = 0;

  @override
  StatsState build() {
    final events = ref.watch(callEngineProvider).events.listen(_onEvent);
    ref.onDispose(events.cancel);
    return const StatsState();
  }

  void toggleOverlay() =>
      state = state.copyWith(isOverlayVisible: !state.isOverlayVisible);

  void _onEvent(CallEvent event) {
    if (!ref.mounted) return;
    switch (event) {
      case CallJoined():
        _reportsSinceLog.clear();
        _audioReportsSinceLog.clear();
        _localReportsSinceLog = 0;
        state = StatsState(isOverlayVisible: state.isOverlayVisible);
      case CallStatsUpdated(:final stats):
        state = state.copyWith(call: stats);
      case LocalVideoStatsUpdated(:final metrics):
        state = state.copyWith(localVideo: metrics);
        _logLocal(metrics);
      case RemoteVideoStatsUpdated(:final metrics):
        state = state.copyWith(
          remoteVideo: {...state.remoteVideo, metrics.uid: metrics},
        );
        _logRemote(metrics);
      case RemoteAudioStatsUpdated(:final metrics):
        state = state.copyWith(
          remoteAudio: {...state.remoteAudio, metrics.uid: metrics},
        );
        _logRemoteAudio(metrics);
      case VolumesUpdated(:final volumes):
        for (final MapEntry(key: uid, value: volume) in volumes.entries) {
          if (volume > (_loudestSinceLog[uid] ?? 0)) {
            _loudestSinceLog[uid] = volume;
          }
        }
      case RemoteUserLeft(:final uid):
        _reportsSinceLog.remove(uid);
        _audioReportsSinceLog.remove(uid);
        state = state.copyWith(
          remoteVideo: Map.of(state.remoteVideo)..remove(uid),
          remoteAudio: Map.of(state.remoteAudio)..remove(uid),
        );
      default:
        break;
    }
  }

  void _logLocal(LocalVideoMetrics video) {
    if (++_localReportsSinceLog < logEveryReports) return;
    _localReportsSinceLog = 0;
    _log(
      'Camera sends ${video.width}×${video.height} ${video.frameRate} fps '
      '${video.bitrateKbps} kbps',
    );
  }

  void _logRemote(RemoteVideoMetrics video) {
    final reports = (_reportsSinceLog[video.uid] ?? 0) + 1;
    if (reports < logEveryReports) {
      _reportsSinceLog[video.uid] = reports;
      return;
    }
    _reportsSinceLog[video.uid] = 0;
    final name = ref.read(callControllerProvider).nameOfUid(video.uid);
    _log(
      'Video from $name: ${video.width}×${video.height} '
      '${video.frameRate} fps ${video.isLowStream ? 'LOW' : 'HIGH'}, '
      'delay ${video.delayMs} ms, frozen ${video.frozenRatePercent}% '
      '(${video.totalFrozenMs} ms)',
    );
  }

  /// Shows whose sound arrives (a muted person sends none), so a voice
  /// heard while everyone is muted can be traced to its stream.
  void _logRemoteAudio(RemoteAudioMetrics audio) {
    final reports = (_audioReportsSinceLog[audio.uid] ?? 0) + 1;
    if (reports < logEveryReports) {
      _audioReportsSinceLog[audio.uid] = reports;
      return;
    }
    _audioReportsSinceLog[audio.uid] = 0;
    final loudest = _loudestSinceLog.remove(audio.uid) ?? 0;
    final name = ref.read(callControllerProvider).nameOfUid(audio.uid);
    _log(
      'Audio from $name: ${audio.bitrateKbps} kbps, '
      'loudest $loudest/255',
    );
  }

  void _log(String message) => ref.read(callLogProvider.notifier).add(message);
}
