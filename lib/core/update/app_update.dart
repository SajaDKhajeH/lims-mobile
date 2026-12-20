import 'package:flutter/foundation.dart';

/// One line of the release notes of the latest release.
@immutable
class UpdateNote {
  const UpdateNote({required this.text, this.englishText, required this.isFeature});

  final String text;
  final String? englishText;

  /// A new feature (true) or a fix/improvement (false).
  final bool isFeature;

  static UpdateNote? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final text = json['text'];
    final english = json['englishText'];
    final isFeature = json['isFeature'];
    if (text is! String || text.trim().isEmpty) return null;
    return UpdateNote(
      text: text.trim(),
      englishText: english is String && english.trim().isNotEmpty ? english.trim() : null,
      isFeature: isFeature == true,
    );
  }
}

/// A published release newer than the installed build (PLAN_VERSION_CHECK.md §3.1).
@immutable
class AppUpdate {
  const AppUpdate({
    required this.latestVersion,
    required this.latestBuildNumber,
    required this.isForce,
    this.downloadUri,
    this.notes = const [],
  });

  final String latestVersion;
  final int latestBuildNumber;

  /// At least one published forced release is newer than the installed build.
  final bool isForce;

  /// Only an absolute https URL is kept; otherwise the store links are used.
  final Uri? downloadUri;

  final List<UpdateNote> notes;

  /// Strict reading of the `ApiResult` envelope of
  /// `GET api/v1/mobile-application/version-check`.
  ///
  /// Returns an update only when `isSuccess == true`, `data.isForce` is a bool
  /// and `data.latestBuildNumber` is an integer greater than
  /// [currentBuildNumber]. Every other shape, including `data: null` (up to
  /// date or unknown package), means "no update" (null).
  static AppUpdate? fromEnvelope(Object? json, {required int currentBuildNumber}) {
    if (json is! Map<String, dynamic> || json['isSuccess'] != true) return null;
    final data = json['data'];
    if (data is! Map<String, dynamic>) return null;

    final latestBuildNumber = data['latestBuildNumber'];
    final isForce = data['isForce'];
    final latestVersion = data['latestVersion'];
    if (latestBuildNumber is! int || latestBuildNumber <= currentBuildNumber) return null;
    if (isForce is! bool) return null;

    final notes = data['updateNotes'];
    return AppUpdate(
      latestVersion: latestVersion is String && latestVersion.trim().isNotEmpty ? latestVersion.trim() : '$latestBuildNumber',
      latestBuildNumber: latestBuildNumber,
      isForce: isForce,
      downloadUri: _httpsUri(data['downloadUrl']),
      notes: notes is List ? notes.map(UpdateNote.tryParse).whereType<UpdateNote>().toList(growable: false) : const [],
    );
  }

  static Uri? _httpsUri(Object? raw) {
    if (raw is! String) return null;
    final uri = Uri.tryParse(raw.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? uri : null;
  }
}

/// What startup does with the version check result.
enum UpdateGate {
  /// Open the app as before.
  none,

  /// Lock the app behind the forced update screen.
  force,

  /// Open the app, then offer the update in a dialog.
  optional,
}

/// PLAN_VERSION_CHECK.md §6. A run opened by a payment deep link is neither
/// locked nor interrupted, so the payment result reaches the portal.
UpdateGate resolveUpdateGate(AppUpdate? update, {required bool openedByPayment}) {
  if (update == null || openedByPayment) return UpdateGate.none;
  return update.isForce ? UpdateGate.force : UpdateGate.optional;
}
