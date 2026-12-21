# Release builds are shrunk by R8. WorkManager (blood-request alerts, BloodAlerts.kt)
# opens its Room database by creating WorkDatabase_Impl through reflection; without
# this rule R8 removes that constructor and the app crashes the moment it starts
# ("NoSuchMethodException: androidx.work.impl.WorkDatabase_Impl.<init>").
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }

# Our workers are created by class name from WorkManager's database.
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
