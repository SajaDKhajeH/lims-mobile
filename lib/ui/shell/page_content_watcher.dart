import 'dart:async';

import 'package:flutter/foundation.dart';

/// Tells whether the page in the WebView has nothing to show yet.
///
/// The portal's `index.html` holds only an empty element; the page appears when
/// its scripts have been downloaded and run. That can be long before `onLoadStop`
/// (which also waits for images) and long after the load started, so the page
/// itself is asked.
class PageContentWatcher {
  PageContentWatcher(this._runScript);

  final Future<Object?> Function(String script) _runScript;

  /// True from the start, until the first page shows something.
  ValueListenable<bool> get isBlank => _isBlank;
  final _isBlank = ValueNotifier<bool>(true);

  static const interval = Duration(milliseconds: 150);

  /// A finished page is shown after this time in any case, also when the script
  /// finds nothing or never answers.
  static const limitAfterLoad = Duration(seconds: 3);

  Timer? _poll;
  Timer? _limit;
  bool _asking = false;
  bool _loading = false;
  bool _disposed = false;

  /// The WebView's own error page is not content, nor is `about:blank`.
  ///
  /// Text is invisible while its font loads. The browser waits 3 s for the font
  /// and then takes another one, so the page counts as visible then too.
  static const script = r'''
(function () {
  if (!/^https?:$/.test(location.protocol) || !document.body) return false;
  if (document.body.innerText.trim() === '' &&
      !document.body.querySelector('svg, img, canvas, video, input')) return false;
  var since = window.__nativeShellContentSince = window.__nativeShellContentSince || Date.now();
  return !document.fonts || document.fonts.status !== 'loading' || Date.now() - since > 3000;
})()
''';

  /// The page that is open now will be replaced and must not be seen. Timers of
  /// its own load must not show it either; the new load starts new ones.
  void expectNewPage() {
    _stop();
    _isBlank.value = true;
  }

  void onLoadStarted() {
    _loading = true;
    _limit?.cancel();
    _startPolling();
  }

  void onLoadStopped() {
    _loading = false;
    _limit?.cancel();
    _limit = Timer(limitAfterLoad, onNoNewPage);
    _startPolling();
  }

  /// The open page stays, for example because the link was a download.
  void onNoNewPage() {
    _loading = false;
    _stop();
    _isBlank.value = false;
  }

  void dispose() {
    _disposed = true;
    _stop();
    _isBlank.dispose();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(interval, (_) => _ask());
  }

  void _stop() {
    _poll?.cancel();
    _limit?.cancel();
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    final poll = _poll;
    Object? hasContent;
    try {
      hasContent = await _runScript(script).timeout(const Duration(seconds: 1));
    } catch (e) {
      debugPrint('PageContentWatcher: no answer: $e');
    } finally {
      _asking = false;
    }
    // An answer about the page before, or none: ask again.
    if (_disposed || poll != _poll || !poll!.isActive || hasContent is! bool) return;

    _isBlank.value = !hasContent;
    // While a load runs, the page before it stays open for a moment, so its
    // content does not end the watch.
    if (hasContent && !_loading) _stop();
  }
}
