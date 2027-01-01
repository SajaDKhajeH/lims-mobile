import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var downloads: DownloadsChannel?
  private var loginCookies: LoginCookieKeeper?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Before the Flutter engine starts and reads the saved session.
    StartupCleanup.run(isProtectedDataAvailable: application.isProtectedDataAvailable)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    downloads = DownloadsChannel(messenger: engineBridge.applicationRegistrar.messenger())
    loginCookies = LoginCookieKeeper(store: WKWebsiteDataStore.default().httpCookieStore)
  }
}
