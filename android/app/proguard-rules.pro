# ML Kit / Google Mobile Ads keep rules are bundled with their AARs.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.ads.** { *; }
# Optional ML Kit script packs not bundled (Latin OCR only) — plugin references them.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
# WorkManager/Room (pulled in by ads/ML Kit) — R8 must not break WorkDatabase creation.
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.startup.** { *; }
-dontwarn androidx.work.**
# Mp3Encoder JNI: native method name is bound to the Kotlin class/method
# name (Java_com_vorinkit_vorinkit_Mp3Encoder_nativeEncode) — do not rename.
-keep class com.vorinkit.vorinkit.Mp3Encoder { *; }
# ONNX Runtime (AiEngine): JNI-bound classes must keep their names.
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
