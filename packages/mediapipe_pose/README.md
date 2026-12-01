# mediapipe_pose

App-owned wrapper over Google's official **MediaPipe Pose Landmarker**
(BlazePose, 33 body landmarks).

- **Android:** `com.google.mediapipe:tasks-vision` (pinned in
  `android/build.gradle`).
- **iOS:** Google's `MediaPipeTasksVision` CocoaPod, pinned to 1.0.1 in
  `ios/mediapipe_pose.podspec`. Code in
  `ios/mediapipe_pose/Sources/mediapipe_pose/MediapipePosePlugin.swift`
  mirrors the Kotlin plugin: same channel, methods and replies.

### Why CocoaPods, and the Swift package beside it

Google now marks the MediaPipe pods deprecated in favour of its Swift
package. But using Swift Package Manager on Flutter 3.38 needs a
machine-wide `flutter config` setting, and that would change the iOS
builds of every other Flutter project on that Mac. So `agora_poc`'s
pubspec turns Swift Package Manager **off for this project only**
(`flutter: config: enable-swift-package-manager: false`): every machine
builds this plugin through CocoaPods, with no setup, and other projects are
untouched.

`ios/mediapipe_pose/Package.swift` (MediaPipe 1.2.3, the same as Android)
uses the same Swift file and is kept for later. To switch: move `agora_poc`
to Flutter 3.44+ (Swift Package Manager is on by default there; FVM can do
it for this project only), remove the pubspec line, and add the
`FlutterFramework` dependency that Flutter 3.41+ templates include.

## iOS setup (on a Mac)

Written on Windows: not yet compiled or run. First build on a Mac:

1. No Flutter settings needed. Do **not** run
   `flutter config --enable-swift-package-manager` for this; the pubspec
   line handles `agora_poc` on its own.
2. From `agora_poc/`: `flutter pub get`, then `flutter build ios` (or run
   from Xcode). `pod install` fetches MediaPipeTasksVision and
   MediaPipeTasksCommon 1.0.1 the first time (expect a deprecation note).
3. Check on a real iPhone (the simulator has no camera): Pose (test) on
   your own camera, then the Pose test lab (its reference pass uses
   `AVAssetImageGenerator`), then a call where an iPhone doctor tracks.
4. Things to watch on the first run:
   - Agora on iOS must hand Dart I420 frames (`AgoraFrameStream` drops
     anything else); if the skeleton never appears, check the frame type.
   - Rotation: the frame's `rotation` is applied here, as on Android; a
     sideways skeleton means iOS reports it differently.
   - GPU delegate: if `open` fails with `gpu`, CPU still works.

Frames go in as I420 (what Agora's capture observer gives); the plugin
downsamples by 2, rotates upright and runs the model on a background thread.
Only the 33 landmarks come back.

Note: Google's release binaries send anonymous usage stats (app id and
version, MediaPipe version, task name, call counts, latency, errors) through
Firebase data transport. No images or landmarks are sent.
