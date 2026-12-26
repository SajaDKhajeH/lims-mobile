import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'download_saver.dart';

/// Receives files that exist only inside the page (`blob:` URLs, for example a
/// chat attachment) in parts, and saves them to the phone's Download folder.
///
/// The page sends begin, chunk..., end (see `blob_download_script.dart`). Parts
/// go to a temporary file, so a large file is never in memory as a whole here.
class BlobDownloadReceiver {
  BlobDownloadReceiver({
    required this.saver,
    required this.onSaved,
    required this.onFailed,
    Directory? tempRoot,
  }) : _tempRoot = tempRoot ?? Directory.systemTemp;

  static const maxBytes = 512 * 1024 * 1024;

  final DownloadSaver saver;
  final void Function(SavedDownload download) onSaved;
  final VoidCallback onFailed;
  final Directory _tempRoot;

  final Map<int, _Transfer> _transfers = {};
  int _lastId = 0;

  /// The page is sending a file; a reload would lose it.
  bool get isReceiving => _transfers.isNotEmpty;

  /// Files of an earlier run, which was closed during a transfer, are deleted once.
  late final Future<Directory> _folder = _prepareFolder();

  Future<Directory> _prepareFolder() async {
    final folder = Directory('${_tempRoot.path}/blob_downloads');
    if (await folder.exists()) await folder.delete(recursive: true);
    return folder.create(recursive: true);
  }

  /// Returns the transfer id for [chunk] and [end], or null when refused.
  Future<int?> begin(Object? info) async {
    if (info is! Map) return null;
    final size = info['size'];
    if (size is! num || size < 0 || size > maxBytes) {
      onFailed();
      return null;
    }
    final id = ++_lastId;
    try {
      final file = File('${(await _folder).path}/$id');
      _transfers[id] = _Transfer(
        file: file,
        output: await file.open(mode: FileMode.write),
        name: safeFileName(info['name']),
        mimeType: _mimeType(info['mimeType']),
        size: size.toInt(),
      );
      return id;
    } catch (e) {
      debugPrint('BlobDownloadReceiver: could not start: $e');
      onFailed();
      return null;
    }
  }

  /// False tells the page to stop sending.
  Future<bool> chunk(Object? id, Object? base64Data) async {
    final transfer = _transfers[id];
    if (transfer == null) return false;
    try {
      final bytes = base64Decode(base64Data as String);
      transfer.received += bytes.length;
      if (transfer.received > transfer.size) throw const FormatException('more data than announced');
      await transfer.output.writeFrom(bytes);
      return true;
    } catch (e) {
      debugPrint('BlobDownloadReceiver: transfer failed: $e');
      await abort(id);
      return false;
    }
  }

  Future<bool> end(Object? id) async {
    final transfer = _transfers.remove(id);
    if (transfer == null) return false;
    try {
      await transfer.output.close();
      if (transfer.received != transfer.size) throw const FormatException('incomplete file');
      onSaved(await saver.save(transfer.file, name: transfer.name, mimeType: transfer.mimeType));
      return true;
    } catch (e) {
      debugPrint('BlobDownloadReceiver: could not save: $e');
      onFailed();
      return false;
    } finally {
      await _delete(transfer.file);
    }
  }

  /// The page could not read or send the file. [id] is null when that happened
  /// before [begin].
  Future<void> abort(Object? id) async {
    final transfer = _transfers.remove(id);
    if (id != null && transfer == null) return;
    onFailed();
    if (transfer != null) await _discard(transfer);
  }

  /// The page that was sending is gone, so nothing more will arrive.
  Future<void> cancelAll() async {
    final transfers = _transfers.values.toList();
    _transfers.clear();
    for (final transfer in transfers) {
      await _discard(transfer);
    }
  }

  Future<void> _discard(_Transfer transfer) async {
    try {
      await transfer.output.close();
    } catch (e) {
      debugPrint('BlobDownloadReceiver: close failed: $e');
    }
    await _delete(transfer.file);
  }

  Future<void> _delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('BlobDownloadReceiver: could not delete the temporary file: $e');
    }
  }

  /// `audio/webm;codecs=opus` -> `audio/webm`.
  static String _mimeType(Object? raw) {
    final type = raw is String ? raw.split(';').first.trim().toLowerCase() : '';
    return type.contains('/') ? type : 'application/octet-stream';
  }

  static const _maxNameLength = 100;

  /// Path separators, characters Android refuses in names, and invisible
  /// control and direction characters, which can hide the real extension.
  static final _unsafe = RegExp(r'[\\/:*?"<>|\u0000-\u001F\u007F\u200E\u200F\u202A-\u202E\u2066-\u2069]');

  @visibleForTesting
  static String safeFileName(Object? raw) {
    final name = (raw is String ? raw : '').replaceAll(_unsafe, '_').replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (name.isEmpty) return 'download';
    if (name.length <= _maxNameLength) return name;
    final dot = name.lastIndexOf('.');
    final extension = dot > 0 && name.length - dot <= 10 ? name.substring(dot) : '';
    return name.substring(0, _maxNameLength - extension.length) + extension;
  }
}

class _Transfer {
  _Transfer({
    required this.file,
    required this.output,
    required this.name,
    required this.mimeType,
    required this.size,
  });

  final File file;
  final RandomAccessFile output;
  final String name;
  final String mimeType;
  final int size;
  int received = 0;
}
