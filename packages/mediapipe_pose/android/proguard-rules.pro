# Shipped to the app (consumerProguardFiles), so release builds keep what
# MediaPipe needs:
# - its native code calls back into these Java classes by name (JNI);
# - its protobuf-lite messages are read by field name via reflection.
# Without these, R8 renames them and the model fails to load
# ("Field platform_ ... not found").
-keep class com.google.mediapipe.** { *; }
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite {
    <fields>;
}
-dontwarn com.google.mediapipe.**

# MediaPipe logs through Flogger, which finds its backend by class name.
-keep class com.google.common.flogger.** { *; }
-dontwarn com.google.common.flogger.**
