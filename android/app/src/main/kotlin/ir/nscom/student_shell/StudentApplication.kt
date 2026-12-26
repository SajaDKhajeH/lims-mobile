package ir.nscom.student_shell

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build

/** Runs on every process start, also on a cold notification start without an Activity. */
class StudentApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        LegacyAcademyHint.capture(this) // Reads what the cleaner deletes.
        LegacyAppCleaner.runInBackground(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "lims_updates",
                "Student updates",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Academy messages and student notifications"
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }
}
