# Rules for release builds (R8 shrinks and renames code). Classes that are created by name at
# run time must be kept, or the app crashes on start.

# WorkManager (pulled in by Google Mobile Ads) creates its Room database by name:
# "Failed to create an instance of androidx.work.impl.WorkDatabase" without these.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.** { *; }
-keep class androidx.startup.** { *; }

# Ad network adapters are found by name through AdMob mediation.
-keep class com.google.ads.mediation.** { *; }
-keep class com.applovin.** { *; }
-keep class com.facebook.ads.** { *; }
-dontwarn com.facebook.ads.**
-dontwarn com.applovin.**
