import 'package:flutter/foundation.dart';

/// [localVideoShare]: the video we are sharing, so the doctor sees what
/// the patient sees.
enum CallTileKind { localCamera, localVideoShare, remote }

/// One video slot on screen.
@immutable
class CallTile {
  const CallTile.localCamera() : kind = CallTileKind.localCamera, uid = 0;
  const CallTile.localVideoShare()
    : kind = CallTileKind.localVideoShare,
      uid = 0;
  const CallTile.remote(this.uid) : kind = CallTileKind.remote;

  final CallTileKind kind;

  /// Remote uid; 0 for our own tiles.
  final int uid;

  bool get isLocal => kind != CallTileKind.remote;

  @override
  bool operator ==(Object other) =>
      other is CallTile && other.kind == kind && other.uid == uid;

  @override
  int get hashCode => Object.hash(kind, uid);
}
