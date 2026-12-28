import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_update.dart';

/// Opens the place where the user installs [AppUpdate] (PLAN_VERSION_CHECK.md §6).
///
/// Order: the release's https `downloadUrl`, then the Cafe Bazaar app, then
/// the Cafe Bazaar website. `launchUrl` is tried directly (no `canLaunchUrl`),
/// so no `<queries>` entry is needed in the manifest.
///
/// Cafe Bazaar has no iOS apps, so on iOS only `downloadUrl` counts: every iOS
/// release needs one.
class UpdateLauncher {
  UpdateLauncher({Future<bool> Function(Uri uri)? launch}) : _launch = launch ?? _launchExternal;

  final Future<bool> Function(Uri uri) _launch;

  static Future<bool> _launchExternal(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  /// The links to try, best first.
  static List<Uri> candidates(AppUpdate update, String applicationId) => [
        ?update.downloadUri,
        if (defaultTargetPlatform != TargetPlatform.iOS) ...[
          Uri.parse('bazaar://details?id=${Uri.encodeQueryComponent(applicationId)}'),
          Uri.https('cafebazaar.ir', '/app/$applicationId'),
        ],
      ];

  /// True when one of the links was opened.
  Future<bool> open(AppUpdate update, String applicationId) async {
    for (final uri in candidates(update, applicationId)) {
      try {
        if (await _launch(uri)) return true;
      } catch (e) {
        // No handler for the scheme (e.g. Bazaar not installed): try the next one.
        debugPrint('UpdateLauncher: could not open $uri: $e');
      }
    }
    return false;
  }
}
