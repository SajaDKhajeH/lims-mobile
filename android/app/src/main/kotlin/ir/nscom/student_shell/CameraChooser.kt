package ir.nscom.student_shell

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Parcelable
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File
import java.util.concurrent.TimeUnit

/** A class of our own, so the manifest entry cannot clash with a plugin's FileProvider. */
class CaptureFileProvider : FileProvider()

/**
 * Adds "take a photo / video" to the file chooser of the portal's
 * `<input type="file">` (profile photo and chat).
 *
 * flutter_inappwebview 6.1.5 cannot do this here: it offers the camera only
 * when the CAMERA permission is already granted, never asks for it, and has no
 * place to save the photo unless the app declares its FileProvider. So
 * [MainActivity] passes the plugin's chooser through this class. The plugin
 * still gets the result, as if the user had picked a file.
 */
class CameraChooser(private val activity: Activity, private val launch: (Intent) -> Unit) {
    private class Capture(val file: File, val uri: Uri)

    private var waitingForPermission: Intent? = null
    private var captures = emptyList<Capture>()

    /** True for the chooser that the WebView plugin opens for a file input. */
    fun handles(intent: Intent, requestCode: Int): Boolean =
        requestCode == PLUGIN_REQUEST && intent.action == Intent.ACTION_CHOOSER &&
            fileIntentOf(intent)?.action == Intent.ACTION_GET_CONTENT

    fun open(chooser: Intent) {
        val hasPermission =
            activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        val ask = !hasPermission && (accepts(chooser, "image/") || accepts(chooser, "video/")) &&
            activity.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)
        if (ask) {
            waitingForPermission = chooser
            activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
        } else {
            show(chooser, withCamera = hasPermission)
        }
    }

    /** Without the permission the chooser still opens, only without the camera. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val chooser = waitingForPermission ?: return true
        waitingForPermission = null
        show(chooser, withCamera = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        return true
    }

    /** Puts the captured file in the result, because camera apps return no address. */
    fun resultFor(requestCode: Int, resultCode: Int, data: Intent?): Intent? {
        if (requestCode != PLUGIN_REQUEST) return data
        val taken = captures
        captures = emptyList()
        val picked = data?.data != null || data?.clipData != null
        val capture = if (resultCode == Activity.RESULT_OK && !picked) taken.find { it.file.length() > 0 } else null
        taken.filter { it.file.length() == 0L }.forEach { it.file.delete() }
        deletePluginLeftovers()
        return if (capture == null) data else Intent().setData(capture.uri)
    }

    private fun show(chooser: Intent, withCamera: Boolean) {
        val folder = File(activity.cacheDir, "captures").apply { mkdirs() }
        // Not right after use: the page may still be uploading the last one.
        val expired = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(1)
        folder.listFiles { file -> file.lastModified() < expired }?.forEach { it.delete() }

        val intents = mutableListOf<Intent>()
        captures = if (!withCamera) emptyList() else buildList {
            val name = System.currentTimeMillis()
            if (accepts(chooser, "image/")) {
                add(capture(File(folder, "photo-$name.jpg"), MediaStore.ACTION_IMAGE_CAPTURE, intents))
            }
            if (accepts(chooser, "video/")) {
                add(capture(File(folder, "video-$name.mp4"), MediaStore.ACTION_VIDEO_CAPTURE, intents))
            }
        }
        chooser.putExtra(Intent.EXTRA_INITIAL_INTENTS, intents.toTypedArray<Parcelable>())
        launch(chooser)
    }

    /** The plugin creates an empty output file each time, although it cannot use it. */
    private fun deletePluginLeftovers() {
        activity.getExternalFilesDir(null)
            ?.listFiles { file -> file.length() == 0L && pluginOutputFile.matches(file.name) }
            ?.forEach { it.delete() }
    }

    private fun capture(file: File, action: String, intents: MutableList<Intent>): Capture {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.captures", file)
        intents += Intent(action).apply {
            putExtra(MediaStore.EXTRA_OUTPUT, uri)
            clipData = ClipData.newRawUri(null, uri)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return Capture(file, uri)
    }

    /**
     * False for an input that takes any file: with a camera in the list, Android
     * no longer opens the file browser directly and documents are hard to find.
     */
    private fun accepts(chooser: Intent, type: String): Boolean =
        fileIntentOf(chooser)?.getStringArrayExtra(Intent.EXTRA_MIME_TYPES).orEmpty().any { it.startsWith(type) }

    @Suppress("DEPRECATION") // The typed variant needs API 33.
    private fun fileIntentOf(chooser: Intent): Intent? = chooser.getParcelableExtra(Intent.EXTRA_INTENT)

    companion object {
        /** `InAppWebViewChromeClient.PICKER`. */
        const val PLUGIN_REQUEST = 1
        private const val PERMISSION_REQUEST = 4207
        private val pluginOutputFile = Regex("""image\d+\.jpg|video\d+\.mp4""")
    }
}
