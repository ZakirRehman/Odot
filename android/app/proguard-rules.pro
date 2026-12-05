# Keep ODOT app classes, native bridges, BroadcastReceivers, Services, and AppWidgets
-keep class com.alldotstudios.odot.** { *; }

# Keep Flutter plugins and generated registrant accessed via reflection/JNI
-keep class io.flutter.plugins.** { *; }
-keep class com.dexterous.** { *; }
-keep class es.antonborri.home_widget.** { *; }
-keep class com.github.dart_lang.jni.** { *; }
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-keep class dev.fluttercommunity.plus.** { *; }
-keep class com.istornz.live_activities.** { *; }
-keep class com.baseflow.permissionhandler.** { *; }
-keep class com.csdcorp.speech_to_text.** { *; }

# Keep SQLite / SQLCipher classes accessed via JNI or reflection
-keep class org.sqlite.** { *; }
-keep class net.sqlcipher.** { *; }

# Preserve annotations, generic signatures, and inner/enclosing class metadata
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Suppress harmless missing-annotation warnings from Guava / ErrorProne
-dontwarn com.google.errorprone.annotations.**
