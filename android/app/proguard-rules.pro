-keep class com.memoria.** { *; }
-keepattributes *Annotation*

# TFLite
-keep class org.tensorflow.** { *; }
-keep class org.tensorflow.lite.** { *; }
-keepclassmembers class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.**

# AdMob / Google Mobile Ads
-keep class com.google.android.gms.ads.** { *; }
-keep class com.google.ads.** { *; }
-dontwarn com.google.android.gms.ads.**

# Flutter
-keep class io.flutter.** { *; }
-keepclassmembers class io.flutter.** { *; }
-dontwarn io.flutter.**

# Kotlin
-keep class kotlin.** { *; }
-dontwarn kotlin.**

# Room은 만들어진 WorkDatabase_Impl을 이름으로 찾아 기본 생성자로 만든다. 광고 SDK가 쓰는
# WorkManager가 앱을 켤 때 이 클래스를 열기 때문에, 생성자가 지워지면 켜자마자 꺼진다.
-keepclassmembers class * extends androidx.room.RoomDatabase {
    <init>();
}
