# mediapipe_pose

App-owned wrapper over Google's official **MediaPipe Pose Landmarker**
(BlazePose, 33 body landmarks).

- **Android:** `com.google.mediapipe:tasks-vision` (pinned in
  `android/build.gradle`).
- **iOS:** not added yet. Google has deprecated the MediaPipe CocoaPods, so
  iOS will use Google's Swift package (`google-ai-edge/mediapipe`) and must be
  built and tested on a Mac. Until then `MediaPipePose.isSupported` is false
  on iOS and nothing native is linked.

Frames go in as I420 (what Agora's capture observer gives); the plugin
downsamples by 2, rotates upright and runs the model on a background thread.
Only the 33 landmarks come back.

Note: Google's release binaries send anonymous usage stats (app id and
version, MediaPipe version, task name, call counts, latency, errors) through
Firebase data transport. No images or landmarks are sent.
