import '../../../../core/strings/poc_strings.dart';
import '../layout/call_layout_planner.dart';
import 'call_state.dart';

extension CallStateNames on CallState {
  /// Last 4 digits keep fallback names short but distinct.
  static const _shortUidModulo = 10000;

  String nameOfUid(int uid) {
    final share = shares[uid];
    if (share != null) {
      final what = switch (share.kind) {
        ShareKind.screen => PocStrings.screenOf,
        ShareKind.video => PocStrings.exerciseVideo,
      };
      return '${nameOfUid(share.ownerUid)} · $what';
    }
    return participants[uid]?.name ?? 'Guest ${uid % _shortUidModulo}';
  }

  /// The person's name, used for avatar initials.
  String nameOfTile(CallTile tile) => switch (tile.kind) {
    CallTileKind.localCamera => session?.displayName ?? PocStrings.you,
    CallTileKind.localVideoShare => PocStrings.yourSharedVideo,
    CallTileKind.remote => nameOfUid(tile.uid),
  };

  /// The name tag on a tile. Our own tile just says "You": it is often a
  /// small thumbnail, and "Guest 4808 (You)" got cut off and was easy to
  /// confuse with the other person's auto-generated "Guest" name.
  String labelOfTile(CallTile tile) => switch (tile.kind) {
    CallTileKind.localCamera => PocStrings.you,
    CallTileKind.localVideoShare || CallTileKind.remote => nameOfTile(tile),
  };
}
