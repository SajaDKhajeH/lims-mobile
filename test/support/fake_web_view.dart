import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:student_shell/ui/shell/page_content_watcher.dart';

/// Replaces the WebView plugin, so the shell is testable without a device:
/// a test plays the page's events and reads what the shell asked for.
///
/// It checks the shell's own logic only. How Android's WebView behaves still
/// needs an emulator (docs/LOCAL_WEBVIEW_TEST.md).
class FakeWebViewPlatform extends InAppWebViewPlatform {
  /// Every WebView created so far, the newest last.
  final webViews = <FakeWebView>[];

  FakeWebView get webView => webViews.last;

  static FakeWebViewPlatform install() {
    _cleared.clear();
    final platform = FakeWebViewPlatform();
    InAppWebViewPlatform.instance = platform;
    return platform;
  }

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(PlatformInAppWebViewWidgetCreationParams params) =>
      _FakeWebViewWidget(params, this);

  @override
  PlatformPullToRefreshController createPlatformPullToRefreshController(
    PlatformPullToRefreshControllerCreationParams params,
  ) =>
      FakePullToRefresh(params);

  /// Session data the app deleted: `cookies`, `storage`. Shared, because the plugin's
  /// cookie and storage managers stay bound to the platform of the first test that used them.
  List<String> get cleared => _cleared;
  static final _cleared = <String>[];

  @override
  PlatformCookieManager createPlatformCookieManager(PlatformCookieManagerCreationParams params) =>
      _FakeCookieManager(params, cleared);

  @override
  PlatformWebStorageManager createPlatformWebStorageManager(PlatformWebStorageManagerCreationParams params) =>
      _FakeWebStorageManager(params, cleared);
}

class _FakeCookieManager extends PlatformCookieManager {
  _FakeCookieManager(super.params, this._cleared) : super.implementation();
  final List<String> _cleared;

  @override
  Future<bool> deleteAllCookies() async {
    _cleared.add('cookies');
    return true;
  }
}

class _FakeWebStorageManager extends PlatformWebStorageManager {
  _FakeWebStorageManager(super.params, this._cleared) : super.implementation();
  final List<String> _cleared;

  @override
  Future<void> deleteAllData() async {
    // Like the plugin.
    if (defaultTargetPlatform == TargetPlatform.iOS) throw UnimplementedError();
    _cleared.add('storage');
  }

  @override
  Future<void> removeDataModifiedSince({required Set<WebsiteDataType> dataTypes, required DateTime date}) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) throw UnimplementedError();
    _cleared.add('storage');
  }
}

/// The shell rebuilds its WebView widget often; like the plugin, only the first
/// build creates a WebView and later ones only replace the callbacks.
class _FakeWebViewWidget extends PlatformInAppWebViewWidget {
  _FakeWebViewWidget(super.params, this._platform) : super.implementation();

  final FakeWebViewPlatform _platform;

  @override
  Widget build(BuildContext context) => _FakeWebViewHost(params: params, platform: _platform);

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

class _FakeWebViewHost extends StatefulWidget {
  const _FakeWebViewHost({required this.params, required this.platform});

  final PlatformInAppWebViewWidgetCreationParams params;
  final FakeWebViewPlatform platform;

  @override
  State<_FakeWebViewHost> createState() => _FakeWebViewHostState();
}

class _FakeWebViewHostState extends State<_FakeWebViewHost> {
  late final FakeWebView _webView;

  @override
  void initState() {
    super.initState();
    _webView = FakeWebView(widget.params);
    widget.platform.webViews.add(_webView);
    widget.params.onWebViewCreated?.call(_webView._controller);
  }

  @override
  void didUpdateWidget(_FakeWebViewHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _webView._params = widget.params;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class FakeWebView extends PlatformInAppWebViewController {
  FakeWebView(this._params)
      : url = _params.initialUrlRequest!.url,
        super.implementation(const PlatformInAppWebViewControllerCreationParams(id: 0));

  PlatformInAppWebViewWidgetCreationParams _params;
  late final Object _controller = _params.controllerFromPlatform!(this) as Object;

  /// What the shell asked for, in order: `load <url>`, `reload`, `back`, `clearHistory`.
  final calls = <String>[];

  /// Scripts the shell ran in the page.
  final scripts = <String>[];
  final _handlers = <String, JavaScriptHandlerCallback>{};

  WebUri? url;
  bool hasHistory = false;

  /// Whether the open page shows something. The portal is empty until its scripts
  /// have run. Null: the page gives no answer.
  bool? hasContent = false;

  /// Answers the shell's script that closes the top dialog of the page.
  Future<Object?> Function() closeDialog = () async => false;

  Uri get initialUrl => _params.initialUrlRequest!.url!.uriValue;
  InAppWebViewSettings get settings => _params.initialSettings!;
  FakePullToRefresh get pullToRefresh => _params.pullToRefreshController! as FakePullToRefresh;

  // Events of the page.

  void startLoad([String? to]) {
    if (to != null) url = WebUri(to);
    _params.onLoadStart!(_controller, url);
  }

  void progress(int percent) => _params.onProgressChanged!(_controller, percent);

  void finishLoad() {
    hasContent = true;
    _params.onLoadStop!(_controller, url);
  }

  /// A complete successful load.
  void load([String? to]) {
    startLoad(to);
    progress(100);
    finishLoad();
  }

  /// The navigation became a download, so no `onLoadStop` follows.
  void startDownload(String of) =>
      _params.onDownloadStartRequest!(_controller, DownloadStartRequest(url: WebUri(of), contentLength: 1));

  /// A navigation inside the single-page app, without load events.
  void navigateInPage(String to) {
    url = WebUri(to);
    _params.onUpdateVisitedHistory!(_controller, url, false);
  }

  void fail({bool mainFrame = true, WebResourceError? error}) => _params.onReceivedError!(
        _controller,
        WebResourceRequest(url: url!, isForMainFrame: mainFrame),
        error ?? WebResourceError(type: WebResourceErrorType.HOST_LOOKUP, description: 'net::ERR_NAME_NOT_RESOLVED'),
      );

  Future<NavigationActionPolicy?> openLink(String to, {bool mainFrame = true}) async =>
      await _params.shouldOverrideUrlLoading!(
        _controller,
        NavigationAction(
          request: URLRequest(url: WebUri(to)),
          isForMainFrame: mainFrame,
          // Only iOS knows the frame.
          targetFrame: defaultTargetPlatform == TargetPlatform.iOS ? FrameInfo(isMainFrame: mainFrame) : null,
        ),
      );

  /// `window.open` as iOS reports it: without a target frame.
  Future<NavigationActionPolicy?> openWindowOnIos(String to) async => await _params.shouldOverrideUrlLoading!(
        _controller,
        NavigationAction(request: URLRequest(url: WebUri(to)), isForMainFrame: false),
      );

  Future<ServerTrustAuthResponse?> askServerTrust(String host) async =>
      await _params.onReceivedServerTrustAuthRequest!(
        _controller,
        ServerTrustChallenge(protectionSpace: URLProtectionSpace(host: host)),
      );

  String get bootstrapScript => _params.initialUserScripts!.first.source;

  /// `window.flutter_inappwebview.callHandler(name, ...args)`.
  Future<Object?> callBridge(String name, [List<Object?> args = const []]) async =>
      await (_handlers[name]! as dynamic)(args) as Object?;

  // Calls of the shell.

  @override
  Future<WebUri?> getUrl() async => url;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    @Deprecated('Unused') Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    url = urlRequest.url;
    calls.add('load $url');
  }

  @override
  Future<void> reload() async => calls.add('reload');

  @override
  Future<bool> canGoBack() async => hasHistory;

  @override
  Future<void> goBack() async => calls.add('back');

  @override
  Future<void> clearHistory() async => calls.add('clearHistory');

  @override
  Future<dynamic> evaluateJavascript({required String source, ContentWorld? contentWorld}) async {
    if (source == PageContentWatcher.script) return hasContent;
    scripts.add(source);
  }

  @override
  Future<CallAsyncJavaScriptResult?> callAsyncJavaScript({
    required String functionBody,
    Map<String, dynamic> arguments = const {},
    ContentWorld? contentWorld,
  }) async =>
      CallAsyncJavaScriptResult(value: await closeDialog());

  @override
  void addJavaScriptHandler({required String handlerName, required JavaScriptHandlerCallback callback}) =>
      _handlers[handlerName] = callback;

  @override
  void dispose({bool isKeepAlive = false}) {}
}

class FakePullToRefresh extends PlatformPullToRefreshController {
  FakePullToRefresh(super.params) : super.implementation();

  bool enabled = false;
  int ended = 0;

  void pull() => onRefresh!();

  @override
  Future<void> setEnabled(bool value) async => enabled = value;

  @override
  Future<void> endRefreshing() async => ended++;

  @override
  void dispose({bool isKeepAlive = false}) {}
}
