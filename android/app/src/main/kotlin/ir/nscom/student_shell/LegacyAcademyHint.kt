package ir.nscom.student_shell

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.util.Log
import java.io.File

/**
 * Remembers which academy the student used in the old Xamarin app, before
 * [LegacyAppCleaner] deletes that app's database.
 *
 * In the public app this is the only record of the academy on the phone. Only
 * the academy's id and portal host are read, never the user name or password.
 * Both are hints: the host is the *old* portal, so the new portal address must
 * come from the server.
 */
object LegacyAcademyHint {
    private const val TAG = "LegacyAcademyHint"

    const val PREFERENCES = "legacy_academy"

    /** `Tbl_Academy.A_ID` of the old system. It is not the CustomerId of Next. */
    const val ACADEMY_ID = "academyId"
    const val PORTAL_HOST = "portalHost"

    /** The old app's default address when it knew no academy. */
    private const val DEFAULT_PORTAL_HOST = "limsnet.nscom.ir"

    private class Row(val academyId: String?, val portalHost: String?, val isLogin: Boolean)

    /**
     * Must finish before the cleaner starts, so it runs on the caller's thread.
     * It does work only while the old database exists: once, after the update.
     */
    fun capture(context: Context) {
        val database = File(context.filesDir, "LIMS_Student.db")
        if (!database.exists()) return
        try {
            val all = readAcademies(database)
            // One row per branch. Without a logged-in row the academy is known
            // only when every row agrees; never guess between two academies.
            val rows = all.filter { it.isLogin }.ifEmpty { all }
            val academyId = rows.map { it.academyId }.distinct().singleOrNull()
            val portalHost = rows.map { it.portalHost }.distinct().singleOrNull()
            if (academyId != null || portalHost != null) {
                context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).edit()
                    .putString(ACADEMY_ID, academyId)
                    .putString(PORTAL_HOST, portalHost)
                    .commit()
            }
            Log.i(TAG, "rows: ${all.size}, id: ${academyId != null}, host: ${portalHost != null}")
        } catch (e: Exception) {
            // The database is deleted anyway: removing the password matters more.
            Log.w(TAG, "not read: ${e.javaClass.simpleName}")
        }
    }

    private fun readAcademies(file: File): List<Row> {
        // Read-write, so rows that are still in the write-ahead log are included.
        val flags = SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS
        return SQLiteDatabase.openDatabase(file.path, null, flags).use { database ->
            val columns = database.rawQuery("PRAGMA table_info(Tbl_Academy)", null).use { cursor ->
                generateSequence { if (cursor.moveToNext()) cursor.getString(1) else null }.toSet()
            }
            // Older versions of the old app had fewer columns.
            fun column(name: String) = if (name in columns) name else "NULL"
            if (columns.isEmpty()) return emptyList()
            val query = "SELECT ${column("AcademyId")}, ${column("PortalUrl")}, ${column("IsLogin")} FROM Tbl_Academy"
            database.rawQuery(query, null).use { cursor ->
                generateSequence { if (cursor.moveToNext()) cursor.toRow() else null }.toList()
            }
        }
    }

    private fun Cursor.toRow() = Row(
        academyId = getString(0)?.trim()?.ifEmpty { null },
        portalHost = hostOf(getString(1)),
        isLogin = getInt(2) != 0,
    )

    private fun hostOf(address: String?): String? {
        val text = address?.trim().orEmpty()
        if (text.isEmpty()) return null
        val host = Uri.parse(if ("://" in text) text else "https://$text").host?.lowercase()
        return host?.takeIf { it.isNotEmpty() && it != DEFAULT_PORTAL_HOST }
    }
}
