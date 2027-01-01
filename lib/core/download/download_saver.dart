import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// A file in the phone's Download folder (iOS: the app's folder in the Files app).
class SavedDownload {
  const SavedDownload({required this.name, required this.uri});

  /// The name the user sees; the system may have changed it to avoid a clash.
  final String name;

  /// `content://` (iOS: `file://`) address to open the file with, or null when there is none.
  final String? uri;
}

/// Moves a finished file to the place where the user looks for downloads.
abstract interface class DownloadSaver {
  Future<SavedDownload> save(File file, {required String name, required String mimeType});

  /// False when no app on the phone can open the file.
  Future<bool> open(SavedDownload download);
}

/// Native side: `DownloadsChannel.kt` and `DownloadsChannel.swift`.
class NativeDownloadSaver implements DownloadSaver {
  NativeDownloadSaver({Future<bool> Function()? requestStoragePermission})
      : _requestStoragePermission = requestStoragePermission ?? _requestFromSystem;

  @visibleForTesting
  static const channel = MethodChannel('student_shell/downloads');

  /// Android 9 and older only; newer versions and iOS need no permission.
  static const _permissionRequired = 'permission_required';

  final Future<bool> Function() _requestStoragePermission;

  @override
  Future<SavedDownload> save(File file, {required String name, required String mimeType}) async {
    try {
      return await _save(file, name, mimeType);
    } on PlatformException catch (e) {
      if (e.code != _permissionRequired || !await _requestStoragePermission()) rethrow;
      return _save(file, name, mimeType);
    }
  }

  Future<SavedDownload> _save(File file, String name, String mimeType) async {
    final saved = await channel.invokeMapMethod<String, String?>('save', {
      'path': file.path,
      'name': name,
      'mimeType': mimeType,
    });
    return SavedDownload(name: saved?['name'] ?? name, uri: saved?['uri']);
  }

  @override
  Future<bool> open(SavedDownload download) async {
    final uri = download.uri;
    if (uri == null) return false;
    try {
      return await channel.invokeMethod<bool>('open', {'uri': uri}) ?? false;
    } on PlatformException catch (e) {
      debugPrint('DownloadSaver: could not open the file: $e');
      return false;
    }
  }

  static Future<bool> _requestFromSystem() async => (await Permission.storage.request()).isGranted;
}
