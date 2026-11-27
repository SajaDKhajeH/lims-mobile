package ir.nscom.student_shell

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build

/** Creates the FCM channel even on a cold notification start without an Activity. */
class StudentApplication : Application() {
    override fun onCreate() {
        super.onCreate()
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
