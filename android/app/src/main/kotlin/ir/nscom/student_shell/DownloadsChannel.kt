package ir.nscom.student_shell

import android.Manifest
import android.app.Activity
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** Copies finished files to the public Download folder and opens them. Dart side: download_saver.dart. */
class DownloadsChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "student_shell/downloads")
    private val executor = Executors.newSingleThreadExecutor()
    private val mainThread = Handler(Looper.getMainLooper())
    private val resolver = activity.applicationContext.contentResolver

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "save" -> save(
                File(call.argument<String>("path")!!),
                call.argument<String>("name")!!,
                call.argument<String>("mimeType")!!,
                result,
            )
            "open" -> result.success(open(Uri.parse(call.argument<String>("uri")!!)))
            else -> result.notImplemented()
        }
    }

    private fun save(file: File, name: String, mimeType: String, result: MethodChannel.Result) {
        val usesMediaStore = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        if (!usesMediaStore &&
            activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            result.error("permission_required", "Storage permission is not granted.", null)
            return
        }
        executor.execute {
            try {
                val (finalName, finalType) = withExtension(name, mimeType)
                val saved = if (usesMediaStore) {
                    saveToMediaStore(file, finalName, finalType)
                } else {
                    saveToFolder(file, finalName, finalType)
                }
                mainThread.post { result.success(saved) }
            } catch (e: Exception) {
                mainThread.post { result.error("save_failed", e.message, null) }
            }
        }
    }

    /** The extension decides the type when Android knows it; a name without one gets it from the type. */
    private fun withExtension(name: String, mimeType: String): Pair<String, String> {
        val types = MimeTypeMap.getSingleton()
        types.getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())?.let { return name to it }
        val extension = if ('.' in name) null else types.getExtensionFromMimeType(mimeType)
        return (if (extension == null) name else "$name.$extension") to mimeType
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun saveToMediaStore(file: File, name: String, mimeType: String): Map<String, String?> {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("MediaStore refused the file.")
        try {
            val output = resolver.openOutputStream(uri) ?: throw IOException("MediaStore gave no stream.")
            output.use { target -> file.inputStream().use { it.copyTo(target) } }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return mapOf("name" to (displayName(uri) ?: name), "uri" to uri.toString())
    }

    private fun displayName(uri: Uri): String? =
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    /** Android 9 and older. The system download list gives the content:// address, so no FileProvider is needed. */
    @Suppress("DEPRECATION")
    private fun saveToFolder(file: File, name: String, mimeType: String): Map<String, String?> {
        val folder = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        folder.mkdirs()
        val base = File(name).nameWithoutExtension
        val suffix = File(name).extension.let { if (it.isEmpty()) "" else ".$it" }
        val target = generateSequence(0) { it + 1 }
            .map { File(folder, if (it == 0) name else "$base ($it)$suffix") }
            .first { !it.exists() }
        try {
            file.copyTo(target)
        } catch (e: Exception) {
            target.delete()
            throw e
        }
        val manager = activity.getSystemService(DownloadManager::class.java)
        val id = manager.addCompletedDownload(
            target.name, target.name, true, mimeType, target.path, target.length(), true,
        )
        return mapOf("name" to target.name, "uri" to manager.getUriForDownloadedFile(id)?.toString())
    }

    private fun open(uri: Uri): Boolean {
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, resolver.getType(uri))
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return try {
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
