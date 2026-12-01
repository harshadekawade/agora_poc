import 'package:flutter/foundation.dart';

import '../state/call_state.dart';
import '../state/call_tile.dart';

export '../state/call_tile.dart';

@immutable
class GridShape {
  const GridShape({required this.columns, required this.rows});
  final int columns;
  final int rows;
}

/// Pure layout rules, kept out of widgets so they can be unit tested.
abstract final class CallLayoutPlanner {
  /// More tiles than this would be unreadably small on a phone.
  static const maxGridTiles = 9;

  /// Up to this many tiles, everyone is big enough to need full quality.
  static const _fullQualityTileLimit = 2;

  /// Shared videos first (the exercise to follow), then shared screens,
  /// then people in join order, then us last. Our own shared screen is not
  /// shown back to us (it would be a black self-capture; the sharing banner
  /// covers it), but a video we share is, so we see what the others see.
  static List<CallTile> tiles(CallState state) => [
    for (final uid in state.participants.keys)
      if (state.isVideoShare(uid)) CallTile.remote(uid),
    for (final uid in state.participants.keys)
      if (state.isShare(uid) && !state.isVideoShare(uid)) CallTile.remote(uid),
    for (final uid in state.participants.keys)
      if (!state.isShare(uid)) CallTile.remote(uid),
    if (state.isVideoSharing) const CallTile.localVideoShare(),
    const CallTile.localCamera(),
  ];

  /// What grid view shows: at most [maxGridTiles]. With more, the last
  /// slot stays our own camera, so we never lose sight of ourselves.
  static List<CallTile> gridTiles(CallState state) {
    final all = tiles(state);
    if (all.length <= maxGridTiles) return all;
    return [...all.take(maxGridTiles - 1), const CallTile.localCamera()];
  }

  /// Who fills the screen in speaker view: whoever the user focused (any
  /// tile, our own camera included), else the automatic choice.
  static CallTile mainTile(CallState state) =>
      _validPin(state) ?? _automaticMainTile(state);

  /// Who the OS picture-in-picture window shows. Never our own camera: a
  /// small window is for watching the others, even if we focused ourselves.
  static CallTile pipTile(CallState state) {
    final pinned = _validPin(state);
    if (pinned != null && !pinned.isLocal) return pinned;
    return _automaticMainTile(state);
  }

  /// The pinned tile, if it is still on screen (people can leave, and a
  /// shared video can stop).
  static CallTile? _validPin(CallState state) {
    final pinned = state.pinnedTile;
    if (pinned == null) return null;
    final isShown = switch (pinned.kind) {
      CallTileKind.localCamera => true,
      CallTileKind.localVideoShare => state.isVideoSharing,
      CallTileKind.remote => state.participants.containsKey(pinned.uid),
    };
    return isShown ? pinned : null;
  }

  /// Someone's shared video, else their screen, else whoever is talking,
  /// else the first other person, else us.
  static CallTile _automaticMainTile(CallState state) {
    for (final tile in tiles(state)) {
      if (!tile.isLocal && state.isShare(tile.uid)) return tile;
    }
    final speaker = state.activeSpeakerUid;
    if (speaker != null && state.participants.containsKey(speaker)) {
      return CallTile.remote(speaker);
    }
    final firstPerson = state.people.firstOrNull;
    if (firstPerson != null) return CallTile.remote(firstPerson.uid);
    return const CallTile.localCamera();
  }

  /// Portrait stacks tiles in rows; [isWide] (landscape) flips the shape
  /// so tiles stay close to the video's own proportions.
  static GridShape gridShape(int tileCount, {bool isWide = false}) {
    final portrait = switch (tileCount) {
      <= 1 => const GridShape(columns: 1, rows: 1),
      2 => const GridShape(columns: 1, rows: 2),
      <= 4 => const GridShape(columns: 2, rows: 2),
      <= 6 => const GridShape(columns: 2, rows: 3),
      _ => const GridShape(columns: 3, rows: 3),
    };
    return isWide
        ? GridShape(columns: portrait.rows, rows: portrait.columns)
        : portrait;
  }

  /// Alone or 1:1 in grid mode: video fills the screen behind the bars.
  /// Everything else is laid out between the bars so nothing overlaps.
  static bool isFullBleed(CallState state) =>
      state.layout == CallLayout.grid && tiles(state).length <= 2;

  /// Remote uids that should get the full-quality stream; everyone else
  /// gets Agora's low stream, which saves bandwidth (and cost) for small
  /// tiles. Shares always get full quality: text in a screen stays
  /// readable and an exercise video stays clear, even as a thumbnail. So
  /// does a person whose movement we track: the model reads their video,
  /// and the small stream is too coarse and too choppy for it.
  static Set<int> highQualityUids(CallState state) {
    final remoteUids = state.participants.keys;
    final always = {
      ...remoteUids.where(state.isShare),
      ?state.trackedUid,
    }.where(state.participants.containsKey);
    switch (state.layout) {
      case CallLayout.speaker:
        final main = mainTile(state);
        return {...always, if (!main.isLocal) main.uid};
      case CallLayout.grid:
        final visible = gridTiles(state).length;
        if (visible <= _fullQualityTileLimit) return remoteUids.toSet();
        return always.toSet();
    }
  }
}
