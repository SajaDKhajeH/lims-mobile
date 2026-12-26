import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens [uri] in another app; false when no app can open it.
///
/// Never throws. `launchUrl` throws when no app handles the link (a `mailto:`
/// link on a phone without an email app). If that exception left
/// `shouldOverrideUrlLoading`, the WebView plugin would load the link itself
/// and replace the portal with an error page.
Future<bool> openExternally(Uri uri, {Future<bool> Function(Uri uri) launch = _launch}) async {
  try {
    return await launch(uri);
  } catch (e) {
    // The scheme only: the link can carry a token (online class, quiz).
    debugPrint('openExternally: could not open a ${uri.scheme} link: ${e.runtimeType}');
    return false;
  }
}

Future<bool> _launch(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
