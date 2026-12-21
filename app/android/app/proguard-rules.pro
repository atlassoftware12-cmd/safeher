# Release builds are shrunk by R8. If any library brings in WorkManager / Room, keep the
# database class it creates by reflection: R8 removing it crashed SafeHer on launch in
# 1.4.0-1.6.0 ("NoSuchMethodException: androidx.work.impl.WorkDatabase_Impl.<init>").
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-dontwarn androidx.room.**
