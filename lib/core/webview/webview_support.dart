import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// A WebView that is too old to run the portal.
class OutdatedWebView {
  const OutdatedWebView({required this.version, this.packageName});

  /// Chromium major version, e.g. 69.
  final int version;

  /// The app the student has to update: Chrome or Android System WebView.
  final String? packageName;
}

/// Finds out whether the phone's WebView can run the portal at all.
///
/// Android updates the WebView through the app store, so a phone that gets no
/// store updates keeps the version it was sold with. The portal's scripts then
/// stop with a syntax error and the student sees an empty white page.
///
/// iOS has no such check: its WebView is part of the system, so there is no app
/// to update. The portal starts on iOS 15, the oldest one this app installs on;
/// some of its parts need 16.4 (docs/PLAN_IOS.md).
class WebViewSupport {
  WebViewSupport({Future<String> Function()? userAgent, Future<String?> Function()? packageName})
      : _userAgent = userAgent ?? InAppWebViewController.getDefaultUserAgent,
        _packageName = packageName ?? _currentPackage;

  /// The portal's build uses `??` and `?.`, which Chromium knows since 80.
  static const minimumVersion = 80;

  final Future<String> Function() _userAgent;
  final Future<String?> Function() _packageName;

  /// Null when the WebView is new enough or its version is unknown: a failed
  /// check must never keep a student out.
  Future<OutdatedWebView?> findOutdated() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) return null;
    try {
      final version = chromiumVersion(await _userAgent());
      if (version == null || version >= minimumVersion) return null;
      return OutdatedWebView(version: version, packageName: await _packageName());
    } catch (e) {
      debugPrint('WebViewSupport: check skipped: $e');
      return null;
    }
  }

  /// From the user agent, because the version name of the package is not always
  /// Chromium's (Huawei numbers its own WebView differently).
  @visibleForTesting
  static int? chromiumVersion(String userAgent) =>
      int.tryParse(RegExp(r'\bChrome/(\d+)\.').firstMatch(userAgent)?.group(1) ?? '');

  static Future<String?> _currentPackage() async {
    try {
      return (await InAppWebViewController.getCurrentWebViewPackage())?.packageName;
    } catch (e) {
      debugPrint('WebViewSupport: WebView package unknown: $e');
      return null;
    }
  }
}
