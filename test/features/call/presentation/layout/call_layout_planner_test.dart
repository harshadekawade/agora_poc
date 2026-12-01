import 'package:agora_poc/features/call/presentation/layout/call_layout_planner.dart';
import 'package:agora_poc/features/call/presentation/state/call_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// [screens] and [videos]: share uid → owner uid.
CallState callWith(
  List<int> uids, {
  Map<int, int> screens = const {},
  Map<int, int> videos = const {},
  bool isVideoSharing = false,
  CallLayout layout = CallLayout.grid,
  CallTile? pinned,
  int? speaker,
}) => CallState(
  status: CallStatus.inCall,
  participants: {for (final uid in uids) uid: Participant(uid: uid)},
  shares: {
    for (final MapEntry(key: uid, value: owner) in screens.entries)
      uid: SharedStream(ownerUid: owner, kind: ShareKind.screen),
    for (final MapEntry(key: uid, value: owner) in videos.entries)
      uid: SharedStream(ownerUid: owner, kind: ShareKind.video),
  },
  isVideoSharing: isVideoSharing,
  layout: layout,
  pinnedTile: pinned,
  activeSpeakerUid: speaker,
);

void main() {
  group('tiles', () {
    test('screens first, then people, then us last', () {
      final tiles = CallLayoutPlanner.tiles(
        callWith([1, 9, 2], screens: {9: 1}),
      );
      expect(tiles, [
        const CallTile.remote(9),
        const CallTile.remote(1),
        const CallTile.remote(2),
        const CallTile.localCamera(),
      ]);
    });
  });

  group('grid tiles', () {
    test('up to the limit, everyone is shown', () {
      final state = callWith(List.generate(8, (i) => i + 1));

      expect(
        CallLayoutPlanner.gridTiles(state),
        CallLayoutPlanner.tiles(state),
      );
    });

    test('over the limit, the last slot is still our own camera', () {
      final state = callWith(List.generate(12, (i) => i + 1));
      final grid = CallLayoutPlanner.gridTiles(state);

      expect(grid, hasLength(CallLayoutPlanner.maxGridTiles));
      expect(grid.last, const CallTile.localCamera());
      expect(grid.first, const CallTile.remote(1));
      expect(grid, isNot(contains(const CallTile.remote(9))));
    });
  });

  group('main tile', () {
    test('pinned beats screen share beats active speaker', () {
      final base = {9: 1};
      expect(
        CallLayoutPlanner.mainTile(
          callWith(
            [1, 2, 9],
            screens: base,
            pinned: const CallTile.remote(2),
            speaker: 1,
          ),
        ),
        const CallTile.remote(2),
      );
      expect(
        CallLayoutPlanner.mainTile(
          callWith([1, 2, 9], screens: base, speaker: 2),
        ),
        const CallTile.remote(9),
      );
      expect(
        CallLayoutPlanner.mainTile(callWith([1, 2], speaker: 2)),
        const CallTile.remote(2),
      );
    });

    test('falls back to the first person, then to us', () {
      expect(
        CallLayoutPlanner.mainTile(callWith([4, 5])),
        const CallTile.remote(4),
      );
      expect(
        CallLayoutPlanner.mainTile(callWith([])),
        const CallTile.localCamera(),
      );
    });

    test('focusing our own camera makes it the main tile', () {
      expect(
        CallLayoutPlanner.mainTile(
          callWith([4], pinned: const CallTile.localCamera(), speaker: 4),
        ),
        const CallTile.localCamera(),
      );
    });

    test('PiP never shows our own camera, even when it is focused', () {
      final state = callWith([4], pinned: const CallTile.localCamera());
      expect(CallLayoutPlanner.pipTile(state), const CallTile.remote(4));
      expect(
        CallLayoutPlanner.pipTile(
          callWith([4, 5], pinned: const CallTile.remote(5)),
        ),
        const CallTile.remote(5),
      );
    });

    test('a pin on someone who left is ignored', () {
      expect(
        CallLayoutPlanner.mainTile(
          callWith([4], pinned: const CallTile.remote(99)),
        ),
        const CallTile.remote(4),
      );
    });
  });

  test('grid shapes for 1–9 tiles', () {
    String shape(int n) {
      final s = CallLayoutPlanner.gridShape(n);
      return '${s.columns}x${s.rows}';
    }

    expect(
      [for (var n = 1; n <= 9; n++) shape(n)],
      ['1x1', '1x2', '2x2', '2x2', '2x3', '2x3', '3x3', '3x3', '3x3'],
    );
  });

  group('high-quality streams', () {
    test('1:1 grid: the other person gets full quality', () {
      expect(CallLayoutPlanner.highQualityUids(callWith([5])), {5});
    });

    test('crowded grid: only screen shares get full quality', () {
      expect(
        CallLayoutPlanner.highQualityUids(
          callWith([1, 2, 3, 9], screens: {9: 1}),
        ),
        {9},
      );
    });

    test('speaker view: the main tile and screens get full quality', () {
      expect(
        CallLayoutPlanner.highQualityUids(
          callWith([1, 2, 3], layout: CallLayout.speaker, speaker: 3),
        ),
        {3},
      );
    });

    test('focused own camera: the others are thumbnails, so low quality', () {
      expect(
        CallLayoutPlanner.highQualityUids(
          callWith(
            [1, 2],
            layout: CallLayout.speaker,
            pinned: const CallTile.localCamera(),
          ),
        ),
        isEmpty,
      );
    });
  });

  test('landscape flips the grid so tiles stay wide', () {
    String shape(int n) {
      final s = CallLayoutPlanner.gridShape(n, isWide: true);
      return '${s.columns}x${s.rows}';
    }

    expect([shape(2), shape(4), shape(6)], ['2x1', '2x2', '3x2']);
  });

  test('only alone or 1:1 in grid mode is full-bleed', () {
    expect(CallLayoutPlanner.isFullBleed(callWith([])), isTrue);
    expect(CallLayoutPlanner.isFullBleed(callWith([5])), isTrue);
    expect(CallLayoutPlanner.isFullBleed(callWith([5, 6])), isFalse);
    expect(
      CallLayoutPlanner.isFullBleed(callWith([5], layout: CallLayout.speaker)),
      isFalse,
    );
  });

  group('shared videos', () {
    test('a shared video comes first, before screens and people', () {
      expect(
        CallLayoutPlanner.tiles(
          callWith([1, 9, 8], screens: {9: 1}, videos: {8: 1}),
        ),
        [
          const CallTile.remote(8),
          const CallTile.remote(9),
          const CallTile.remote(1),
          const CallTile.localCamera(),
        ],
      );
    });

    test('a shared video is the automatic main tile, over a screen', () {
      expect(
        CallLayoutPlanner.mainTile(
          callWith(
            [1, 9, 8],
            screens: {9: 1},
            videos: {8: 1},
            speaker: 1,
            layout: CallLayout.speaker,
          ),
        ),
        const CallTile.remote(8),
      );
    });

    test('our own shared video has a tile only while we share it', () {
      expect(CallLayoutPlanner.tiles(callWith([5], isVideoSharing: true)), [
        const CallTile.remote(5),
        const CallTile.localVideoShare(),
        const CallTile.localCamera(),
      ]);
      expect(
        CallLayoutPlanner.tiles(callWith([5])),
        isNot(contains(const CallTile.localVideoShare())),
      );
    });

    test('a pin on our shared video lapses once it stops', () {
      const pin = CallTile.localVideoShare();
      expect(
        CallLayoutPlanner.mainTile(
          callWith([5], isVideoSharing: true, pinned: pin),
        ),
        pin,
      );
      expect(
        CallLayoutPlanner.mainTile(callWith([5], pinned: pin)),
        const CallTile.remote(5),
      );
    });

    test('PiP never shows our own shared video', () {
      expect(
        CallLayoutPlanner.pipTile(
          callWith(
            [5],
            isVideoSharing: true,
            pinned: const CallTile.localVideoShare(),
          ),
        ),
        const CallTile.remote(5),
      );
    });

    test('crowded grid: a shared video keeps full quality', () {
      expect(
        CallLayoutPlanner.highQualityUids(
          callWith([1, 2, 3, 8], videos: {8: 1}),
        ),
        {8},
      );
    });
  });
}
