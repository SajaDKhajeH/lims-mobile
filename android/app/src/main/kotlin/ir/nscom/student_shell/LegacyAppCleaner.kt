package ir.nscom.student_shell

import android.content.Context
import android.os.Environment
import android.util.Log
import java.io.File
import kotlin.concurrent.thread

/**
 * Deletes what the old Xamarin app left behind after an update to this app.
 *
 * The old app kept the student's user name and password as plain text in
 * `LIMS_Student.db`, so this is about security first and storage second.
 *
 * It runs on every start and needs no "done" flag: an interrupted run, or old
 * data restored from a backup, is handled on the next start. Only items the old
 * app is known to write are deleted. Never clear a whole folder here: Firebase,
 * secure storage and the WebView keep live data next to them.
 */
object LegacyAppCleaner {
    private const val TAG = "LegacyAppCleaner"

    /** SharedPreferences: session token, cookie, student code, name, portal address. */
    private const val PREFERENCES = "UserInfo"

    private val credentialFiles = listOf(
        "userinfo",
        "LIMS_Student.db",
        "LIMS_Student.db-journal",
        "LIMS_Student.db-wal",
        "LIMS_Student.db-shm",
    )

    /** Lesson files, named by their id. Only the old app could open them. */
    private val lessonFile = Regex("""(teacher_)?\d+""")

    /** Copies made for an upload or for opening a file in another app. */
    private val externalTempFolders = listOf(
        "AppTempUploadLIMS",
        "Tmp",
        "OnlineTest/Image",
        "${Environment.DIRECTORY_DOCUMENTS}/tmp",
    )

    // Kept on purpose, in the external files folder: `*/LIMS` (saved by the
    // student), `chat`, practice files and voice recordings (*.ogg), which may
    // never have been uploaded.

    fun runInBackground(context: Context) {
        thread(name = TAG, priority = Thread.MIN_PRIORITY) {
            try {
                clean(context)
            } catch (e: Exception) {
                Log.w(TAG, "stopped: ${e.javaClass.simpleName}")
            }
        }
    }

    private fun clean(context: Context) {
        val filesDir = context.filesDir
        val targets = mutableListOf<File>()
        credentialFiles.mapTo(targets) { File(filesDir, it) }
        filesDir.listFiles { file -> file.isFile && lessonFile.matches(file.name) }?.let(targets::addAll)
        // The image cache of the old app's image library (Glide).
        targets += File(context.cacheDir, "image_manager_disk_cache")
        context.getExternalFilesDir(null)?.let { external ->
            externalTempFolders.mapTo(targets) { File(external, it) }
        }

        // Counts only: names can contain a class or a person.
        val found = targets.filter { it.exists() }
        val failed = found.count { !it.deleteRecursively() }
        val hadPreferences = File(context.dataDir, "shared_prefs/$PREFERENCES.xml").exists()
        if (hadPreferences) context.deleteSharedPreferences(PREFERENCES)
        if (found.isNotEmpty() || hadPreferences) {
            Log.i(TAG, "old app data: ${found.size} items, $failed failed, preferences: $hadPreferences")
        }
    }
}
