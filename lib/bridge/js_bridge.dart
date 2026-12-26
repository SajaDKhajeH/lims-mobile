import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/download/blob_download_receiver.dart';
import '../core/payment/payment_deep_link.dart';
import '../core/payment/payment_link_service.dart';
import '../core/push/push_service.dart';
import '../core/storage/session_store.dart';
import '../core/tenant/tenant_config.dart';

/// Native <-> Web contract (v3).
///
/// Web -> Native (returns a Promise in JS):
///   window.flutter_inappwebview.callHandler('auth.setToken', token)   -> true
///   window.flutter_inappwebview.callHandler('auth.clearToken')         -> true
///       (the portal's logout: also resets the WebView back history, see [onSignedOut])
///   window.flutter_inappwebview.callHandler('auth.getToken')           -> string | null
///   window.flutter_inappwebview.callHandler('app.getInfo')             -> {...}
///   window.flutter_inappwebview.callHandler('push.getToken')           -> string | null (FCM)
///       waits up to 10 s for a token; the portal registers it for the signed-in student.
///       After `auth.clearToken` the app replaces the token, so register again after a login
///   window.flutter_inappwebview.callHandler('academy.switch')          -> true | false
///   window.flutter_inappwebview.callHandler('payment.getPendingResult') -> PaymentResult | null (v3)
///   window.flutter_inappwebview.callHandler('navigation.resetHistory')  -> true (v3)
///       call right before leaving a page that must not stay in the back history (e.g. the
///       login page redirecting into the portal); the shell clears the history after the next
///       navigation. Needed because `location.replace` adds an entry on Android (see WebShell).
///   FlutterBridge.postMessage('switch_academy')   (MIGRATION_SPEC.md §3.3 alias)
///   `download.*` is internal: only the script of `blob_download_script.dart` calls it.
///
/// Native -> Web (injected at document start, allowed origins only):
///   window.NativeShell = { version: 3, platform, applicationId, academyCode, appType, appMode,
///                          paymentCallbackUrl, ... }
///   window.FlutterBridge = { postMessage(message) }
///   `localStorage[tokenStorageKey] = persistedToken`   (only if present)
///   window.dispatchEvent(new Event('nativeshellready'))
///
/// Native -> Web (on payment deep link, v3):
///   window.dispatchEvent(new CustomEvent('nativepaymentresult',
///       { detail: { status, tracking, session, synced, receivedAt, verified: false } }))
///   `session` (Finance pay session GUID) and `synced` (bool) are null when the link lacks them.
///   Each result is delivered once: by this event OR by payment.getPendingResult.
///   `verified: false` always: confirm with the backend using `tracking`.
///
/// Every handler rejects calls when the current page is not on an allowed host
/// of the current [PortalTarget], so a third-party page that ends up in the
/// WebView can never read or overwrite the session.
class JsBridge {
  JsBridge({
    required this.tenant,
    required this.target,
    required this.sessionStore,
    required this.pushService,
    required this.paymentLinks,
    required this.appVersion,
    this.downloads,
    this.onSwitchAcademy,
    this.onSignedOut,
    this.onResetHistory,
  });

  static const contractVersion = 3;
  static const paymentEventName = 'nativepaymentresult';

  /// Tells the portal that `push.getToken` has a new value to register. The
  /// event carries no token, so it is harmless on any page.
  static const pushTokenEventScript = "window.dispatchEvent(new Event('nativepushtoken'));";

  final TenantConfig tenant;
  final PortalTarget target;
  final SessionStore sessionStore;
  final PushService pushService;
  final PaymentLinkService paymentLinks;
  final String appVersion;

  /// Receives the files that the page has only as a `blob:` URL.
  final BlobDownloadReceiver? downloads;

  /// Public mode only. Null in dedicated mode, where switching is refused.
  final Future<void> Function()? onSwitchAcademy;

  /// Called after `auth.clearToken` (the portal logged out), so the shell can
  /// drop the signed-in pages from the back history.
  final Future<void> Function()? onSignedOut;

  /// Called for `navigation.resetHistory`: the page the portal is leaving must
  /// not stay in the back history.
  final Future<void> Function()? onResetHistory;

  /// Origins the bootstrap script is injected into. An origin rule without a port
  /// means the scheme's default port (443), so a portal on a non-default port (a dev
  /// server such as `https://192.168.65.1:5173`) needs an explicit `host:port` rule,
  /// otherwise `window.NativeShell` is never set there.
  static Set<String> allowedOriginRules(PortalTarget target) {
    final base = target.baseUri;
    return {
      for (final h in target.allowedHosts) 'https://$h',
      if (base.hasPort && base.port != 443) 'https://${base.host.toLowerCase()}:${base.port}',
    };
  }

  /// Builds the document-start script. [initialToken] is read once before the
  /// WebView is created so the web app sees the session on its first render.
  UserScript buildBootstrapScript({String? initialToken}) {
    final shellInfo = jsonEncode(_appInfo());
    final allowedHosts = jsonEncode(target.allowedHosts.toList());
    final tokenKey = jsonEncode(tenant.tokenStorageKey);
    // jsonEncode produces a valid JS string literal, so the token can never
    // break out of the script regardless of its content.
    final token = initialToken == null ? 'null' : jsonEncode(initialToken);

    return UserScript(
      groupName: 'native_shell_bootstrap',
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      allowedOriginRules: allowedOriginRules(target),
      // `location.hostname` (no port), matching target.allowedHosts. `location.host`
      // includes a non-default port (e.g. a dev server on :5173) and never matched.
      source: '''
(function () {
  if ($allowedHosts.indexOf(location.hostname.toLowerCase()) === -1) return;
  window.NativeShell = Object.freeze($shellInfo);
  window.FlutterBridge = Object.freeze({
    postMessage: function (message) {
      return window.flutter_inappwebview.callHandler('bridge.message', String(message));
    }
  });
  var token = $token;
  try {
    if (token !== null && !localStorage.getItem($tokenKey)) {
      localStorage.setItem($tokenKey, token);
    }
  } catch (e) {}
  window.dispatchEvent(new Event('nativeshellready'));
})();
''',
    );
  }

  /// Registers all handlers on a freshly created controller.
  void attach(InAppWebViewController controller) {
    void handle(String name, Future<Object?> Function(List<dynamic> args) fn) =>
        controller.addJavaScriptHandler(handlerName: name, callback: _guarded(controller, fn));

    handle('auth.setToken', (args) async {
      final token = args.isNotEmpty ? args.first : null;
      if (token is! String || token.isEmpty) return false;
      await sessionStore.writeToken(token);
      return true;
    });
    handle('auth.clearToken', (_) async {
      await sessionStore.clearToken();
      // Not awaited: logging out must not wait for the network.
      unawaited(pushService.rotateToken());
      await onSignedOut?.call();
      return true;
    });
    handle('auth.getToken', (_) => sessionStore.readToken());
    handle('app.getInfo', (_) async => _appInfo());
    handle('push.getToken', (_) => pushService.requestToken());
    handle('academy.switch', (_) => _switchAcademy());
    handle('payment.getPendingResult', (_) async => paymentLinks.consume()?.toJson());
    handle('navigation.resetHistory', (_) async {
      await onResetHistory?.call();
      return true;
    });
    if (downloads case final downloads?) {
      Object? at(List<dynamic> args, int index) => index < args.length ? args[index] : null;
      handle('download.begin', (args) => downloads.begin(at(args, 0)));
      handle('download.chunk', (args) => downloads.chunk(at(args, 0), at(args, 1)));
      handle('download.end', (args) => downloads.end(at(args, 0)));
      handle('download.abort', (args) async {
        await downloads.abort(at(args, 0));
        return true;
      });
    }
    handle('bridge.message', (args) async {
      final message = args.isNotEmpty ? args.first : null;
      return switch (message) {
        'switch_academy' => _switchAcademy(),
        _ => false,
      };
    });
  }

  Future<bool> _switchAcademy() async {
    final callback = onSwitchAcademy;
    if (callback == null) return false;
    await callback();
    return true;
  }

  /// Script that delivers [result] to the page as a `nativepaymentresult`
  /// event. The payload goes through jsonEncode, so no field can break out of
  /// the script. Callers must check the page origin first (see WebShellScreen).
  static String paymentEventScript(PaymentResult result) {
    final detail = jsonEncode(result.toJson());
    return "window.dispatchEvent(new CustomEvent('$paymentEventName', { detail: $detail }));";
  }

  Map<String, Object> _appInfo() => {
        'version': contractVersion,
        'platform': defaultTargetPlatform.name,
        'applicationId': tenant.applicationId,
        'academyCode': target.academyCode,
        'appType': tenant.appType.name,
        'appMode': tenant.appMode.name,
        'canSwitchAcademy': onSwitchAcademy != null,
        // Return URL to give the payment gateway; routes back to this app only.
        'paymentCallbackUrl': paymentCallbackUri(tenant.applicationId).toString(),
        'appVersion': appVersion,
      };

  JavaScriptHandlerCallback _guarded(
    InAppWebViewController controller,
    Future<Object?> Function(List<dynamic> args) handler,
  ) {
    return (args) async {
      final url = await controller.getUrl();
      if (url == null || !target.isAllowedHost(url)) {
        debugPrint('JsBridge: rejected call from untrusted origin $url');
        return null;
      }
      return handler(args);
    };
  }
}
