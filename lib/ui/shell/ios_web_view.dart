import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Differences of the iOS WebView (WKWebView) that the shell must know.

bool get isIosWebView => defaultTargetPlatform == TargetPlatform.iOS;

/// iOS reports a load that was stopped on purpose as an error of the page:
/// `URLError.cancelled` when a newer load replaces it, and WebKit's error 102
/// (frame load interrupted) when it becomes a download. The page is still there.
bool isInterruptedLoad(WebResourceError error) =>
    isIosWebView &&
    (error.type == WebResourceErrorType.CANCELLED ||
        error.description.startsWith('domain=WebKitErrorDomain, code=102,'));

/// `window.open` and `target="_blank"`: only iOS tells, by a missing target
/// frame. Such an action is not "for the main frame" there. On Android it is,
/// and [NavigationAction.targetFrame] is always null.
bool opensNewWindow(NavigationAction action) => isIosWebView && action.targetFrame == null;
