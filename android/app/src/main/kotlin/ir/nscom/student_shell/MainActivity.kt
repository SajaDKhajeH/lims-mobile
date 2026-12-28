package ir.nscom.student_shell

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var downloads: DownloadsChannel? = null
    private val cameraChooser = CameraChooser(this) {
        super.startActivityForResult(it, CameraChooser.PLUGIN_REQUEST, null)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Android restores the activity with the intent that first started it. If that was a payment
        // link, it was handled long ago; without this the student sees the old payment result again.
        // A new link comes through onNewIntent. Before super: the plugins read the intent there.
        if (savedInstanceState != null) intent?.data = null
        super.onCreate(savedInstanceState)
        // Flutter's splash shows the same picture at the same place. Android's fade between the two
        // would let it disappear for a moment.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) splashScreen.setOnExitAnimationListener { it.remove() }
    }

    override fun onPause() {
        super.onPause()
        // The WebView writes cookies to disk only every 30 seconds or so. A refresh token works once,
        // so losing a renewed one when the app is closed right after signs the student out.
        CookieManager.getInstance().flush()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        downloads = DownloadsChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        downloads?.dispose()
        downloads = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) {
        if (cameraChooser.handles(intent, requestCode)) {
            cameraChooser.open(intent)
        } else {
            super.startActivityForResult(intent, requestCode, options)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (!cameraChooser.onPermissionResult(requestCode, grantResults)) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, cameraChooser.resultFor(requestCode, resultCode, data))
    }
}
