import 'package:flutter/foundation.dart';

import '../../domain/call_engine.dart';
import '../../domain/call_session.dart';
import 'call_tile.dart';

enum CallStatus { idle, joining, inCall, reconnecting, ended, failed }

/// Where everyone else's sound plays: loudspeaker, earpiece, or nowhere.
enum CallAudioOutput { speaker, earpiece, off }

enum CallFailure {
  tokenUnavailable,
  tokenExpired,
  connectionFailed,
  tokenRejected,
  engineError,
  removedByHost,
}

enum CallLayout { grid, speaker }

enum ShareKind { screen, video }

/// Something a participant shares as an extra uid: their screen, or a video
/// file (a doctor's exercise video).
@immutable
class SharedStream {
  const SharedStream({required this.ownerUid, required this.kind});

  final int ownerUid;
  final ShareKind kind;

  @override
  bool operator ==(Object other) =>
      other is SharedStream && other.ownerUid == ownerUid && other.kind == kind;

  @override
  int get hashCode => Object.hash(ownerUid, kind);
}

@immutable
class Participant {
  const Participant({
    required this.uid,
    this.name,
    this.role = ParticipantRole.guest,
    this.isMicOn = true,
    this.videoStatus = RemoteVideoStatus.connecting,
    this.isHandRaised = false,
    this.isFrozenNoticeVisible = false,
    this.trackedUid,
  });

  final int uid;

  /// Null until their presence message arrives (web-demo users never send
  /// one).
  final String? name;
  final ParticipantRole role;
  final bool isMicOn;
  final RemoteVideoStatus videoStatus;
  final bool isHandRaised;

  /// Frozen long enough to tell the user (see CallController).
  final bool isFrozenNoticeVisible;

  /// Whose movement they track (from their presence; doctors only).
  final int? trackedUid;

  Participant copyWith({
    String? name,
    ParticipantRole? role,
    bool? isMicOn,
    RemoteVideoStatus? videoStatus,
    bool? isHandRaised,
    bool? isFrozenNoticeVisible,
    ValueGetter<int?>? trackedUid,
  }) => Participant(
    uid: uid,
    name: name ?? this.name,
    role: role ?? this.role,
    isMicOn: isMicOn ?? this.isMicOn,
    videoStatus: videoStatus ?? this.videoStatus,
    isHandRaised: isHandRaised ?? this.isHandRaised,
    isFrozenNoticeVisible: isFrozenNoticeVisible ?? this.isFrozenNoticeVisible,
    trackedUid: trackedUid != null ? trackedUid() : this.trackedUid,
  );
}

@immutable
class CallState {
  const CallState({
    this.status = CallStatus.idle,
    this.session,
    this.participants = const {},
    this.shares = const {},
    this.isMicMuted = false,
    this.isCameraOn = true,
    this.isFrontCamera = true,
    this.isSpeakerOn = true,
    this.isSoundOff = false,
    this.isHandRaised = false,
    this.isScreenSharing = false,
    this.isVideoSharing = false,
    this.trackedUid,
    this.isOwnPoseTracking = false,
    this.audioRoute,
    this.uplink = CallNetworkQuality.unknown,
    this.downlink = CallNetworkQuality.unknown,
    this.isTokenExpiring = false,
    this.isPipActive = false,
    this.isMinimized = false,
    this.layout = CallLayout.grid,
    this.pinnedTile,
    this.activeSpeakerUid,
    this.pendingMuteRequestFromUid,
    this.failure,
    this.failureDetail,
    this.joinedAt,
    this.isJoinSlow = false,
  });

  final CallStatus status;
  final CallSession? session;

  /// Everyone else in the call, in join order (map literal order is kept).
  /// Includes other people's shares, which join as their own uid.
  final Map<int, Participant> participants;

  /// Share uid → whose share it is, and what is shared.
  final Map<int, SharedStream> shares;

  final bool isMicMuted;
  final bool isCameraOn;

  /// Calls start on the front camera; "Flip camera" toggles this.
  final bool isFrontCamera;
  final bool isSpeakerOn;

  /// Everyone else's sound is muted on this phone.
  final bool isSoundOff;
  final bool isHandRaised;
  final bool isScreenSharing;

  /// We are sharing a video file (see VideoShare).
  final bool isVideoSharing;

  /// The person whose movement we (a doctor) track on this phone.
  final int? trackedUid;

  /// We run pose tracking on our own camera.
  final bool isOwnPoseTracking;
  final String? audioRoute;
  final CallNetworkQuality uplink;
  final CallNetworkQuality downlink;
  final bool isTokenExpiring;

  /// The OS picture-in-picture window is showing.
  final bool isPipActive;

  /// The call is shrunk to the in-app floating window.
  final bool isMinimized;
  final CallLayout layout;

  /// The tile the user chose to show big (focus view); our own camera
  /// can be focused too. Null means the automatic choice.
  final CallTile? pinnedTile;
  final int? activeSpeakerUid;

  /// A host asked us to mute; we show a prompt until answered.
  final int? pendingMuteRequestFromUid;
  final CallFailure? failure;
  final String? failureDetail;
  final DateTime? joinedAt;

  /// Still joining after a while, usually because there is no connection.
  final bool isJoinSlow;

  /// Joined (or rejoining) a channel, so video views and controls apply.
  bool get isLive =>
      status == CallStatus.inCall || status == CallStatus.reconnecting;

  /// A join is in progress or done; a second join must be ignored.
  bool get isBusy => isLive || status == CallStatus.joining;

  bool get isHost => session?.isHost ?? false;

  CallAudioOutput get audioOutput => isSoundOff
      ? CallAudioOutput.off
      : isSpeakerOn
      ? CallAudioOutput.speaker
      : CallAudioOutput.earpiece;

  /// Someone's shared screen or video rather than a person's camera.
  bool isShare(int uid) => shares.containsKey(uid);

  bool isVideoShare(int uid) => shares[uid]?.kind == ShareKind.video;

  /// We are sending a screen or a video, which shares our upload.
  bool get isSharingAnything => isScreenSharing || isVideoSharing;

  /// People only (shares excluded), for counts and lists.
  Iterable<Participant> get people =>
      participants.values.where((p) => !isShare(p.uid));

  /// Exercise videos others are sharing (their uids).
  Iterable<int> get remoteVideoShareUids =>
      shares.keys.where((uid) => isVideoShare(uid));

  /// Whose movement the doctor can track: a person, or a shared exercise
  /// video (to test tracking on a clip instead of a person).
  bool canTrack(int uid) =>
      people.any((person) => person.uid == uid) || isVideoShare(uid);

  /// The doctor tracking our movement, if any.
  Participant? get trackingHost {
    final myUid = session?.localUid;
    if (myUid == null) return null;
    for (final person in people) {
      if (person.role == ParticipantRole.host && person.trackedUid == myUid) {
        return person;
      }
    }
    return null;
  }

  /// Someone analyses our movement, so smooth motion matters more than
  /// sharpness: the camera then sends more frames a second.
  bool get isMotionCaptured => isOwnPoseTracking || trackingHost != null;

  CallState copyWith({
    CallStatus? status,
    Map<int, Participant>? participants,
    Map<int, SharedStream>? shares,
    bool? isMicMuted,
    bool? isCameraOn,
    bool? isFrontCamera,
    bool? isSpeakerOn,
    bool? isSoundOff,
    bool? isHandRaised,
    bool? isScreenSharing,
    bool? isVideoSharing,
    ValueGetter<int?>? trackedUid,
    bool? isOwnPoseTracking,
    String? audioRoute,
    CallNetworkQuality? uplink,
    CallNetworkQuality? downlink,
    bool? isTokenExpiring,
    bool? isPipActive,
    bool? isMinimized,
    CallLayout? layout,
    ValueGetter<CallTile?>? pinnedTile,
    ValueGetter<int?>? activeSpeakerUid,
    ValueGetter<int?>? pendingMuteRequestFromUid,
    CallFailure? failure,
    String? failureDetail,
    DateTime? joinedAt,
    bool? isJoinSlow,
  }) {
    return CallState(
      status: status ?? this.status,
      session: session,
      participants: participants ?? this.participants,
      shares: shares ?? this.shares,
      isMicMuted: isMicMuted ?? this.isMicMuted,
      isCameraOn: isCameraOn ?? this.isCameraOn,
      isFrontCamera: isFrontCamera ?? this.isFrontCamera,
      isSpeakerOn: isSpeakerOn ?? this.isSpeakerOn,
      isSoundOff: isSoundOff ?? this.isSoundOff,
      isHandRaised: isHandRaised ?? this.isHandRaised,
      isScreenSharing: isScreenSharing ?? this.isScreenSharing,
      isVideoSharing: isVideoSharing ?? this.isVideoSharing,
      trackedUid: trackedUid != null ? trackedUid() : this.trackedUid,
      isOwnPoseTracking: isOwnPoseTracking ?? this.isOwnPoseTracking,
      audioRoute: audioRoute ?? this.audioRoute,
      uplink: uplink ?? this.uplink,
      downlink: downlink ?? this.downlink,
      isTokenExpiring: isTokenExpiring ?? this.isTokenExpiring,
      isPipActive: isPipActive ?? this.isPipActive,
      isMinimized: isMinimized ?? this.isMinimized,
      layout: layout ?? this.layout,
      pinnedTile: pinnedTile != null ? pinnedTile() : this.pinnedTile,
      activeSpeakerUid: activeSpeakerUid != null
          ? activeSpeakerUid()
          : this.activeSpeakerUid,
      pendingMuteRequestFromUid: pendingMuteRequestFromUid != null
          ? pendingMuteRequestFromUid()
          : this.pendingMuteRequestFromUid,
      failure: failure ?? this.failure,
      failureDetail: failureDetail ?? this.failureDetail,
      joinedAt: joinedAt ?? this.joinedAt,
      isJoinSlow: isJoinSlow ?? this.isJoinSlow,
    );
  }
}
