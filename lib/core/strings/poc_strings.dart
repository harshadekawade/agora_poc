/// User-facing text for the POC, kept in one place.
///
/// The real app would use its ARB localization instead.
abstract final class PocStrings {
  static const appTitle = 'Agora POC';

  // Home (stand-in for the rest of the app)
  static const homeTitle = 'QiSpine (POC)';
  static const homeStartCall = 'Start a video consultation';
  static const homeStartCallHint =
      'Pick your name and role, test your device, then join.';
  static const homeOngoingCall = 'Call in progress';
  static const homeReturnToCall = 'Return to call';
  static const homeBrowseHint =
      'Minimise the call and scroll here to test the floating window.';
  static const homeSampleItems = [
    'Today\'s exercises',
    'Pain diary',
    'Upcoming appointments',
    'Care plan',
    'Reports',
    'Help & support',
  ];

  // Pre-call
  static const preCallTitle = 'Get ready';
  static const yourName = 'Your name';
  static const channel = 'Room (channel)';
  static const tokenField = 'Token';
  static const tokenPaste = 'Paste token';
  static const tokenReset = 'Use built-in token';
  static const tokenSavedHint =
      'Pasted token, saved on this phone. Valid 24 h, only for this room.';
  static const tokenBuiltInHint =
      'Built-in token. When it expires, paste a new one from the Agora '
      'console (Generate temp token, same room name).';
  static const tokenClipboardEmpty = 'Clipboard has no text to paste.';
  static const preCallBlockedByCall =
      'You are already in a call. Leave it before starting a new one.';
  static const roleGuest = 'Patient';
  static const roleHost = 'Doctor (host)';
  static const sectionDevice = 'Check your device';
  static const sectionCall = 'Call settings';
  static const echoTest = 'Test mic & speaker';
  static const echoTestRunning =
      'Speak now — you\'ll hear yourself after 3 s. Tap to stop.';
  static const networkTest = 'Test network';
  static const networkTestRunning = 'Testing… takes about 30 s';
  static const quality = 'Video quality';
  static const noiseSuppression = 'AI noise suppression';
  static const noiseSuppressionHint = 'Paid Agora add-on';
  static const blur = 'Blur background';
  static const blurUnsupported = 'Not supported on this device';
  static const beauty = 'Beauty filter';
  static const encryption = 'Encrypt call';
  static const encryptionHint =
      'Everyone must use the same passphrase. Web demo can\'t join.';
  static const passphrase = 'Passphrase';
  static const join = 'Join call';
  static const startMuted = 'Mic';
  static const startCameraOff = 'Camera';
  static const preparing = 'Starting camera…';
  static const notConfigured =
      'Agora is not configured. Run with --dart-define-from-file=agora.local.json';
  static const permissionDenied =
      'Camera and microphone access are needed to join.';
  static const permissionPermanentlyDenied =
      'Camera or microphone is blocked. Allow it in Settings.';
  static const engineError = 'The video engine could not start.';

  // Call
  static const statusJoining = 'Joining…';
  static const joinSlow = 'No connection yet. Still trying…';
  static const cancelJoin = 'Cancel';
  static const ongoingCallTitle = 'Video consultation in progress';
  static const ongoingCallText = 'Tap to return to the call';
  static const statusInCall = 'In call';
  static const statusReconnecting = 'Reconnecting…';
  static const statusEnded = 'Call ended';
  static const statusFailed = 'Call failed';
  static const tokenUnavailable = 'Could not get a token from the server.';
  static const tokenExpired = 'The token expired and could not be renewed.';
  static const connectionFailed =
      'Could not connect to the call. Check your internet and try again.';
  static const tokenRejected =
      'This call link has expired or is not valid for this room.';
  static const removedByHost = 'The host removed you from the call.';
  static const tokenExpiring = 'Renewing access…';
  static const sharingScreen = 'You are sharing your screen';
  static const stopSharing = 'Stop';
  static const waitingForOthers = 'Waiting for others to join…';
  static const you = 'You';
  static const screenOf = 'Screen';
  static const exerciseVideo = 'Exercise video';
  static const yourSharedVideo = 'Your shared video';
  static const openingVideo = 'Opening video…';
  static const exerciseLibrary = 'Exercise videos';
  static const searchExercises = 'Search exercises';
  static const libraryFailed = 'Could not load the exercise videos.';
  static const libraryEmpty = 'No exercise videos match.';
  static const nowSharing = 'Sharing now';
  static String exerciseCount(int total) =>
      total == 1 ? '1 video' : '$total videos';
  static const videoShareFailed = 'Could not share that video';
  static const dismiss = 'OK';
  static const playVideo = 'Play';
  static const pauseVideo = 'Pause';

  /// "1:05 / 3:20" for the shared video's progress.
  static String videoProgress(Duration position, Duration duration) =>
      '${_clock(position)} / ${_clock(duration)}';

  static String _clock(Duration time) {
    final minutes = time.inMinutes;
    final seconds = time.inSeconds.remainder(Duration.secondsPerMinute);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static const videoFrozen = 'Video frozen';
  static const connectingVideo = 'Connecting video…';
  static const slowUploadWhileSharing =
      'Your connection is slow — your screen may freeze for others';
  static const encrypted = 'Encrypted';
  static const recording = 'REC';

  // Controls
  static const mute = 'Mute';
  static const unmute = 'Unmute';
  static const cameraOff = 'Stop video';
  static const cameraOn = 'Start video';
  static const speaker = 'Speaker';
  static const earpiece = 'Earpiece';
  static const soundOff = 'Sound off';
  static const audioSpeakerOption = 'Speaker';
  static const audioEarpieceOption = 'Phone';
  static const audioOffOption = 'Turn off sound';
  static const chat = 'Chat';
  static const more = 'More';
  static const leave = 'Leave';
  static const minimise = 'Minimise';

  // More sheet
  static const switchCamera = 'Flip camera';
  static const shareScreen = 'Share screen';
  static const shareScreenUnsupported = 'Needs an iOS extension (not in POC)';
  static const shareVideo = 'Share video';
  static const shareVideoDoctorOnly = 'Only the doctor (host) shares videos';
  static const raiseHand = 'Raise hand';
  static const lowerHand = 'Lower hand';
  static const gridView = 'Grid view';
  static const speakerView = 'Speaker view';
  static const participants = 'People';
  static const snapshot = 'Snapshot';
  static const record = 'Record';
  static const stopRecording = 'Stop rec';
  static const stats = 'Stats';
  static const eventLog = 'Event log';
  static const audioOnly = 'Audio only';
  static const muteEveryone = 'Mute all';
  static const hostOnlyNote =
      'Host actions are demo-grade: a real app must enforce them on the server.';

  // Participants sheet
  static const pin = 'Pin';
  static const unpin = 'Unpin';
  static const askToMute = 'Ask to mute';
  static const removeFromCall = 'Remove from call';
  static const recordThisPerson = 'Record on this phone';

  // Chat
  static const chatHint = 'Message everyone';
  static const chatEmpty = 'No messages yet. Messages are not saved.';
  static const send = 'Send';

  // Mute request
  static const muteRequestTitle = 'Host asks you to mute';
  static const muteRequestAccept = 'Mute';
  static const muteRequestIgnore = 'Not now';

  // Results
  static const retry = 'Try again';
  static const rejoin = 'Rejoin';
  static const openSettings = 'Open Settings';
  static const backHome = 'Back to home';
  static const callLasted = 'Call lasted';

  // Quality sheet
  static const qualityBillingNote =
      'Agora bills by the resolution people receive, so higher quality '
      'costs more per minute.';

  // Pose tracking (BlazePose test)
  static const poseTracking = 'Pose (test)';
  static const poseUnsupported = 'Not supported on this device';
  static const poseLoading = 'Pose: loading model…';
  static const poseSettings = 'Pose (test)';
  static const poseOnGpu = 'GPU';
  static const poseOnCpu = 'CPU';
  static const poseModelLite = 'Lite';
  static const poseModelFull = 'Full';
  static const poseModelHeavy = 'Heavy';
  static String poseEngine({
    required String processor,
    required String model,
  }) => '$processor · $model';
  static String posePerSecond(int rate) => '$rate/s';
  static const poseSmoothed = 'Smooth + predict';
  static const poseAnglesShown = 'Angles';
  static String poseStats({
    required String processor,
    required double perSecond,
    required int inferenceMs,
    required int latencyMs,
    required bool isBodyFound,
  }) =>
      'Pose $processor ${perSecond.toStringAsFixed(1)}/s · $inferenceMs ms'
      ' · lag $latencyMs ms'
      '${isBodyFound ? '' : ' · no body'}';

  /// A joint angle drawn beside the joint, e.g. "92°".
  static String jointAngle(double degrees) => '${degrees.round()}°';

  // Movement tracking (the doctor tracks a chosen person's video).
  static const trackMovement = 'Track movement';
  static const trackMovementDoctorOnly = 'Only the doctor (host) tracks';
  static const trackMovementHint =
      'Their skeleton is found in the video on this phone; their phone '
      'sends smoother video meanwhile and shows that you track them.';
  static const nobodyToTrack = 'Nobody else has joined yet';
  static const stopTracking = 'Stop tracking';
  static const trackingNow = 'Tracking';
  static String trackedBy(String doctor) => '$doctor is tracking your movement';
  static String trackingStats({
    required String processor,
    required double perSecond,
    required int inferenceMs,
    required int latencyMs,
    required bool isBodyFound,
  }) =>
      'Tracking $processor ${perSecond.toStringAsFixed(1)}/s · $inferenceMs ms'
      ' · lag $latencyMs ms'
      '${isBodyFound ? '' : ' · no body'}';

  // Pose test lab (movement tracking on stock clips).
  static const poseLab = 'Pose test lab';
  static const poseLabHint =
      'Test movement tracking on exercise clips: no person or call needed.';
  static const poseLabPickClip = 'Pick a clip to test';
  static const poseLabIdle = 'The clip plays here with its skeleton.';
  static const poseLabDownloading = 'Downloading the clip…';
  static String poseLabAnalysing(double progress) =>
      'Reference pass: ${(progress * 100).round()}% (every frame, once '
      'per clip)';
  static String poseLabPlaying(double perSecond, int latencyMs) =>
      'Tracking ${perSecond.toStringAsFixed(0)}/s · lag $latencyMs ms';
  static const poseLabStop = 'Stop';
  static const poseLabRun = 'Run test';
  static const poseLabFailed = 'Test failed';
  static const poseLabResult = 'Result';
  static const poseLabRaw = 'Raw';
  static const poseLabSmoothOnly = 'Smooth only';
  static const poseLabPredict50 = 'Predict 50 ms';
  static const poseLabPredict100 = 'Predict 100 ms';
  static const poseLabPredict150 = 'Predict 150 ms';
  static const poseLabAdaptive150 = 'Adaptive 150 ms';
  static const poseLabBraking150 = 'Braking 150 ms';
  static const poseLabRange150 = 'Range cap 150 ms';
  static const poseLabBrakingRange150 = 'Braking + range 150 ms';
  static const poseLabRhythm = 'Rhythm';
  static const poseLabRhythmBraking = 'Rhythm + braking';
  static const poseLabDrawing = 'Drawing';
  static const poseLabHands = 'Hands avg';
  static const poseLabHandsWorst = 'Worst 5%';
  static const poseLabOnTarget = 'On target';
  static const poseLabLag = 'Lag';
  static const poseLabAngles = 'Angles';
  static const poseLabScoreHint =
      'Hand error in pixels of the clip (lower is better); on target = within '
      '3% of the clip height; angles = average error of the elbow, shoulder, '
      'hip and knee angles; lag = how far the drawing trails the video. All '
      'rows use the same detections; the call draws "Predict 150 ms".';
  static const poseLabNothing = 'Nothing to compare';
  static String poseLabPx(double px) => '${px.round()} px';
  static String poseLabPercent(double share) => '${(share * 100).round()}%';
  static String poseLabMs(int ms) => '$ms ms';
  static String poseLabDegrees(double? degrees) =>
      degrees == null ? '–' : '${degrees.round()}°';
  static String poseLabSummary({
    required String processor,
    required double perSecond,
    required int latencyMs,
    required double handsLost,
    required double referenceBody,
  }) =>
      'Model on $processor · ${perSecond.toStringAsFixed(1)} checks/s · '
      'frame→points $latencyMs ms · hands lost ${(handsLost * 100).round()}% · '
      'body in reference ${(referenceBody * 100).round()}%';
  static const poseLabNote =
      "Lag is measured against the player's position, so it includes about "
      'one frame of display delay for every row.';
  static const poseLabCredit = 'Clips: Pexels (free licence)';
}
