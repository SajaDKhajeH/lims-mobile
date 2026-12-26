import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/tenant/tenant_config.dart';
import 'js_bridge.dart';

/// Sends `<a download href="blob:...">` clicks to the app (`BlobDownloadReceiver`).
///
/// The portal's chat loads an attachment into a blob and clicks such a link. A
/// WebView cannot save it, and Android's download listener gets neither the data
/// nor the file name, so the page itself must read the blob. The portal needs no
/// change for this. Handlers: `download.begin`, `.chunk`, `.end`, `.abort`.
UserScript buildBlobDownloadScript(PortalTarget target) {
  final allowedHosts = jsonEncode(target.allowedHosts.toList());
  return UserScript(
    groupName: 'native_shell_blob_downloads',
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    allowedOriginRules: JsBridge.allowedOriginRules(target),
    source: '''
(function () {
  if ($allowedHosts.indexOf(location.hostname.toLowerCase()) === -1) return;
  var CHUNK_BYTES = 512 * 1024;

  function call() {
    var shell = window.flutter_inappwebview;
    return shell.callHandler.apply(shell, arguments);
  }

  function toBase64(part) {
    return new Promise(function (resolve, reject) {
      var reader = new FileReader();
      reader.onload = function () { resolve(reader.result.slice(reader.result.indexOf(',') + 1)); };
      reader.onerror = function () { reject(reader.error); };
      reader.readAsDataURL(part);
    });
  }

  async function send(href, name) {
    var id = null;
    try {
      // First of all: the page may revoke the URL right after the click.
      var blob = await (await fetch(href)).blob();
      id = await call('download.begin', { name: name, mimeType: blob.type, size: blob.size });
      if (id === null) return;
      for (var offset = 0; offset < blob.size; offset += CHUNK_BYTES) {
        var part = await toBase64(blob.slice(offset, offset + CHUNK_BYTES));
        if (await call('download.chunk', id, part) !== true) return;
      }
      await call('download.end', id);
    } catch (e) {
      console.error('Blob download failed', e);
      call('download.abort', id);
    }
  }

  document.addEventListener('click', function (event) {
    var target = event.target;
    var link = target && target.closest ? target.closest('a[download]') : null;
    if (!link || link.href.indexOf('blob:') !== 0) return;
    event.preventDefault();
    send(link.href, link.download);
  }, true);
})();
''',
  );
}
