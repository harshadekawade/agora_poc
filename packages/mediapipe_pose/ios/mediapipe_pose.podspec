#
# iOS side of mediapipe_pose through CocoaPods (what agora_poc uses: its
# pubspec turns Swift Package Manager off). Same Swift source as the Swift
# package in mediapipe_pose/Package.swift, kept for a later move to SwiftPM.
#
# Google's MediaPipeTasksVision pod is marked deprecated in favour of the
# Swift package; 1.0.1 (Nov 2026) is its last release we know of. Android
# uses tasks-vision 1.2.3.
#
Pod::Spec.new do |s|
  s.name             = 'mediapipe_pose'
  s.version          = '0.1.0'
  s.summary          = 'App-owned wrapper over Google MediaPipe Pose Landmarker.'
  s.description      = 'Runs BlazePose on I420 frames sent from Dart; returns the 33 landmarks.'
  s.homepage         = 'https://github.com/google-ai-edge/mediapipe'
  s.license          = { :type => 'Proprietary', :text => 'App-owned plugin, not published.' }
  s.author           = 'QiSpine'
  s.source           = { :path => '.' }
  s.source_files     = 'mediapipe_pose/Sources/mediapipe_pose/**/*.swift'
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.0'

  s.dependency 'Flutter'
  s.dependency 'MediaPipeTasksVision', '1.0.1'

  # MediaPipe ships static xcframeworks; the app's Podfile uses
  # use_frameworks!, so this pod must be a static framework too.
  s.static_framework = true
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
