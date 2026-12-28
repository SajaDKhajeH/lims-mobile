import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:permission_handler/permission_handler.dart';

import '../../bridge/blob_download_script.dart';
import '../../bridge/js_bridge.dart';
import '../../bridge/payment_result_dispatcher.dart';
import '../../core/dev/dev_overrides.dart';
import '../../core/download/blob_download_receiver.dart';
import '../../core/download/download_saver.dart';
import '../../core/payment/payment_link_service.dart';
import '../../bridge/web_media_permissions.dart';
import '../../core/push/push_notice.dart';
import '../../core/push/push_service.dart';
import '../../core/storage/session_store.dart';
import '../../core/tenant/tenant_config.dart';
import '../../networking/connectivity_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_message.dart';
import '../widgets/lims_loading.dart';
import '../widgets/offline_overlay.dart';
import 'external_links.dart';
import 'ios_web_view.dart';
import 'page_content_watcher.dart';
import 'pull_to_refresh_policy.dart';
import 'web_dialogs.dart';

/// The hybrid shell (MIGRATION_SPEC.md §3.3): one full-screen InAppWebView
/// pointed at [target], plus native back handling and an offline overlay.
class WebShellScreen extends StatefulWidget {
  const WebShellScreen({
    super.key,
    required this.tenant,
    required this.target,
    required this.sessionStore,
    required this.connectivity,
    required this.pushService,
    required this.paymentLinks,
    required this.appVersion,
    this.onSwitchAcademy,
    this.reopenIfPortalMoved,
  });

  final TenantConfig tenant;
  final PortalTarget target;
  final SessionStore sessionStore;
  final ConnectivityService connectivity;
  final PushService pushService;
  final PaymentLinkService paymentLinks;
  final String appVersion;

  /// Public mode only: leave the current academy and return to discovery.
  final Future<void> Function()? onSwitchAcademy;

  /// Dedicated mode only: asks the server for the portal address again and
  /// replaces this screen when it changed (then returns true).
  final Future<bool> Function()? reopenIfPortalMoved;

  @override
  State<WebShellScreen> createState() => _WebShellScreenState();
}

class _WebShellScreenState extends State<WebShellScreen> {
  static const _exitWindow = Duration(seconds: 2);

  /// A server that does not answer fails only after about 2.5 minutes. The
  /// spinner stops earlier; the load goes on under the progress bar.
  static const _refreshSpinnerLimit = Duration(seconds: 15);

  late final JsBridge _bridge = JsBridge(
    tenant: widget.tenant,
    target: widget.target,
    sessionStore: widget.sessionStore,
    pushService: widget.pushService,
    paymentLinks: widget.paymentLinks,
    appVersion: widget.appVersion,
    downloads: _downloads,
    onSwitchAcademy: widget.onSwitchAcademy,
    onSignedOut: _onSignedOut,
    onResetHistory: () async => _resetHistoryAfterNavigation(),
  );

  final DownloadSaver _downloadSaver = NativeDownloadSaver();

  /// Files the page has only as a `blob:` URL (chat attachments).
  late final BlobDownloadReceiver _downloads = BlobDownloadReceiver(
    saver: _downloadSaver,
    onSaved: _showSavedDownload,
    onFailed: _showDownloadFailed,
  );

  /// Payment-gateway results (deep links) → `nativepaymentresult` event.
  late final PaymentResultDispatcher _payments = PaymentResultDispatcher(
    target: widget.target,
    paymentLinks: widget.paymentLinks,
    currentUrl: () async => (await _controller?.getUrl())?.uriValue,
    runScript: (source) async => _controller?.evaluateJavascript(source: source),
  );

  /// getUserMedia (voice recorder, camera) for the portal's own pages only.
  late final WebMediaPermissions _mediaPermissions = WebMediaPermissions(
    target: widget.target,
    onPermanentlyDenied: _showPermissionSettingsHint,
  );

  /// Enabled per page, see [isRefreshablePage]. Only works on pages that scroll
  /// as a whole; the plugin ignores pulls inside a scrolling part of a page.
  late PullToRefreshController _pullToRefresh = _createPullToRefresh();

  PullToRefreshController _createPullToRefresh() => PullToRefreshController(
    settings: PullToRefreshSettings(
      enabled: false,
      color: widget.tenant.primaryColorOverride ?? AppColors.primary,
      backgroundColor: AppColors.surface,
    ),
    onRefresh: _onPullToRefresh,
  );

  /// Resolved before the WebView is built so the bootstrap script can carry it.
  late final Future<String?> _initialToken = widget.sessionStore.readToken();

  InAppWebViewController? _controller;
  late final StreamSubscription<PushNotice> _notices;

  /// The portal's start page, or the portal page a tapped notification leads to.
  late final Uri _initialUri;
  double _progress = 0;
  bool _mainFrameFailed = false;
  bool _retrying = false;
  DateTime? _lastBackPress;
  bool _closingDialog = false;

  /// The back history is cleared once the next navigation has finished (see
  /// [_resetHistoryAfterNavigation]).
  bool _resetHistoryPending = false;

  /// iOS only: the student signed out and the WebView must be replaced, see
  /// [_replaceWebView]. The number of replacements so far is its key.
  bool _replacePending = false;
  int _webViewNumber = 0;
  Timer? _replaceTimer;

  /// How long the portal has to start loading its login page after a logout.
  static const _signOutGrace = Duration(seconds: 2);

  /// Between onLoadStart and onLoadStop of a main-frame load.
  bool _pageLoading = false;

  /// The current page began to load without network, see [_reloadIfLoadedOffline].
  bool _loadStartedOffline = false;

  /// The page is reloading after a pull; the spinner replaces the progress bar.
  bool _refreshing = false;
  Timer? _refreshTimer;

  /// The portal's page is empty until its scripts have run. The student sees the
  /// loading animation until then instead of a white screen.
  late final PageContentWatcher _content = PageContentWatcher(
    (script) async => _controller?.evaluateJavascript(source: script),
  );

  bool get _showOverlay => !widget.connectivity.isOnline || _mainFrameFailed;

  @override
  void initState() {
    super.initState();
    final tapped = widget.pushService.pendingOpen.value;
    final startsAtTapped = tapped != null && widget.target.isAllowedHost(tapped);
    _initialUri = startsAtTapped ? widget.pushService.consumePendingOpen()! : widget.target.baseUri;
    widget.connectivity.addListener(_onConnectivityChanged);
    widget.paymentLinks.pending.addListener(_payments.deliver);
    widget.pushService.token.addListener(_onPushTokenChanged);
    widget.pushService.pendingOpen.addListener(_openTappedNotification);
    _notices = widget.pushService.notices.listen(_showNotice);
  }

  @override
  void dispose() {
    widget.connectivity.removeListener(_onConnectivityChanged);
    widget.paymentLinks.pending.removeListener(_payments.deliver);
    widget.pushService.token.removeListener(_onPushTokenChanged);
    widget.pushService.pendingOpen.removeListener(_openTappedNotification);
    _notices.cancel();
    unawaited(_downloads.cancelAll());
    _refreshTimer?.cancel();
    _replaceTimer?.cancel();
    _content.dispose();
    _pullToRefresh.dispose();
    super.dispose();
  }

  void _onConnectivityChanged() {
    setState(() {});
    // Coming back online after a failed load: retry automatically.
    if (widget.connectivity.isOnline && _mainFrameFailed) _retry();
  }

  /// The portal registers the device again (bridge `push.getToken`).
  void _onPushTokenChanged() {
    if (widget.pushService.token.value == null) return;
    _controller?.evaluateJavascript(source: JsBridge.pushTokenEventScript);
  }

  /// Opens the link of a tapped notification. Before the WebView exists the
  /// link stays pending; onWebViewCreated calls this again.
  void _openTappedNotification() {
    if (_controller == null) return;
    final uri = widget.pushService.consumePendingOpen();
    if (uri != null) _openLink(uri);
  }

  /// Portal pages open here; other sites never run inside the trusted shell.
  Future<void> _openLink(Uri uri) async {
    if (widget.target.isAllowedHost(uri)) {
      await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(uri)));
    } else {
      await _openInOtherApp(uri);
    }
  }

  Future<void> _openInOtherApp(Uri uri) async {
    if (!await openExternally(uri)) _showMessage('برنامه‌ای برای باز کردن این لینک پیدا نشد.');
  }

  /// Android shows no notification while the app is open, so the shell does.
  void _showNotice(PushNotice notice) {
    if (!mounted) return;
    final uri = notice.openUri;
    _showMessage(
      [notice.title, notice.body].where((text) => text.isNotEmpty).join('\n'),
      action: uri == null ? null : (label: 'مشاهده', onPressed: () => _openLink(uri)),
    );
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    // The overlay stays until this is done, over the WebView's error page.
    final reopened = await widget.reopenIfPortalMoved?.call() ?? false;
    if (reopened || !mounted) return;
    setState(() {
      _retrying = false;
      _mainFrameFailed = false;
    });
    _content.expectNewPage();
    final controller = _controller;
    if (controller == null) return;
    final current = await controller.getUrl();
    if (current == null || !widget.target.isAllowedHost(current)) {
      await controller.loadUrl(urlRequest: URLRequest(url: WebUri.uri(widget.target.baseUri)));
    } else {
      await controller.reload();
    }
  }

  Future<void> _onPullToRefresh() async {
    final controller = _controller;
    // Checked again: the page may have changed since the last history event.
    final url = (await controller?.getUrl())?.uriValue;
    if (controller == null || _downloads.isReceiving || !isRefreshablePage(url, widget.target)) {
      return _pullToRefresh.endRefreshing();
    }
    if (!mounted) return;
    setState(() => _refreshing = true);
    _refreshTimer = Timer(_refreshSpinnerLimit, _endRefreshing);
    await controller.reload();
  }

  void _endRefreshing() {
    if (!_refreshing) return;
    _refreshTimer?.cancel();
    setState(() => _refreshing = false);
    unawaited(_pullToRefresh.endRefreshing());
  }

  /// After logout, back must not return to the signed-in pages: clear the
  /// history now (the portal may already be on its login page) and again after
  /// the next navigation (in case it navigates there after logging out).
  Future<void> _onSignedOut() async {
    if (isIosWebView) {
      _replacePending = true;
      _replaceTimer?.cancel();
      _replaceTimer = Timer(_signOutGrace, () {
        if (!_pageLoading) _replaceWebView();
      });
      return;
    }
    _resetHistoryAfterNavigation();
    await _clearHistory();
  }

  /// iOS cannot clear the back history, and a swipe from the edge would show the
  /// pages of the student who left, from memory. So after a logout the WebView is
  /// replaced by a new one, when the portal has reached its login page or, if it
  /// loads nothing, after [_signOutGrace].
  void _replaceWebView() {
    if (!_replacePending || !mounted) return;
    _replacePending = false;
    _replaceTimer?.cancel();
    final oldPullToRefresh = _pullToRefresh;
    setState(() {
      _controller = null;
      _webViewNumber++;
      _pullToRefresh = _createPullToRefresh();
    });
    // The new WebView is empty until the login page has loaded in it.
    _content.expectNewPage();
    WidgetsBinding.instance.addPostFrameCallback((_) => oldPullToRefresh.dispose());
  }

  /// The portal is about to leave a page that must not stay in the back
  /// history (bridge `navigation.resetHistory`, e.g. login -> dashboard).
  ///
  /// Needed because on Android the plugin cancels every main-frame navigation
  /// and re-issues it with `loadUrl` (useShouldOverrideUrlLoading), so the
  /// portal's `location.replace` adds a history entry instead of replacing one.
  void _resetHistoryAfterNavigation() => _resetHistoryPending = true;

  /// A link that the WebView cannot show, such as a PDF on the portal's host.
  /// The browser downloads it, with progress; no session data is given to it.
  Future<void> _onDownloadStart(DownloadStartRequest request) async {
    // The navigation became a download: the page stays and no onLoadStop comes.
    _pageLoading = false;
    _content.onNoNewPage();
    // Otherwise a payment result would wait for a page load that never comes.
    unawaited(_payments.onPageLoaded());
    if (mounted) setState(() => _progress = 1);
    final uri = request.url;
    final isWeb = uri.scheme == 'https' || uri.scheme == 'http';
    if (!isWeb || !await openExternally(uri)) _showDownloadFailed();
  }

  void _showSavedDownload(SavedDownload download) => _showMessage(
        isIosWebView
            ? 'فایل «${download.name}» در برنامهٔ Files، پوشهٔ «${widget.tenant.appName}» ذخیره شد.'
            : 'فایل «${download.name}» در پوشهٔ Download ذخیره شد.',
        kind: MessageKind.success,
        action: download.uri == null
            ? null
            : (
                label: 'باز کردن',
                onPressed: () async {
                  if (!await _downloadSaver.open(download)) _showMessage('برنامه‌ای برای باز کردن این فایل پیدا نشد.');
                },
              ),
      );

  void _showDownloadFailed() => _showMessage('دانلود فایل انجام نشد. دوباره تلاش کنید.', kind: MessageKind.error);

  void _showMessage(
    String text, {
    MessageKind kind = MessageKind.info,
    ({String label, VoidCallback onPressed})? action,
  }) {
    if (mounted) showAppMessage(context, text, kind: kind, action: action);
  }

  void _onPageLoadStarted() {
    _pageLoading = true;
    _content.onLoadStarted();
    _loadStartedOffline = !widget.connectivity.isOnline;
    // The page that was sending a file is gone.
    unawaited(_downloads.cancelAll());
  }

  Future<void> _onPageLoadStopped() async {
    _pageLoading = false;
    _content.onLoadStopped();
    _reloadIfLoadedOffline();
    await _resetHistoryIfPending();
  }

  /// Without network the portal's page still loads, from the WebView's cache, but
  /// its requests fail and it stays without data. So it counts as a failed load:
  /// it is loaded again when the network is back.
  void _reloadIfLoadedOffline() {
    final isOnline = widget.connectivity.isOnline;
    if (!mounted || (isOnline && !_loadStartedOffline)) return;
    setState(() => _mainFrameFailed = true);
    if (isOnline) _retry();
  }

  /// Also fires for SPA navigations (history.pushState), which have no load
  /// events; during a full page load the clear waits for onLoadStop.
  Future<void> _onVisitedHistoryUpdated(Uri? url) async {
    unawaited(_pullToRefresh.setEnabled(isRefreshablePage(url, widget.target)));
    if (_pageLoading) return;
    await _resetHistoryIfPending();
  }

  Future<void> _resetHistoryIfPending() async {
    if (_replacePending) return _replaceWebView();
    if (!_resetHistoryPending) return;
    _resetHistoryPending = false;
    await _clearHistory();
  }

  /// Keeps only the current page. Android only: iOS has no such call (after a
  /// logout see [_replaceWebView]) and keeps the portal's `location.replace` as
  /// it is, so `navigation.resetHistory` needs nothing there.
  Future<void> _clearHistory() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _controller?.clearHistory();
    } catch (e) {
      debugPrint('WebShell: clearHistory failed: $e');
    }
  }

  /// Hardware back: an open portal dialog first, then the WebView history, then
  /// double-press to exit.
  Future<void> _handleBack() async {
    // A second press while a dialog is closing must not also leave the page.
    if (_closingDialog) return;
    final controller = _controller;
    if (!_showOverlay && controller != null) {
      _closingDialog = true;
      final closed = await closeTopDialog(
        (script) async => (await controller.callAsyncJavaScript(functionBody: script))?.value,
      );
      _closingDialog = false;
      if (closed || !mounted) return;
      if (await controller.canGoBack()) {
        await controller.goBack();
        return;
      }
    }

    final now = DateTime.now();
    if (_lastBackPress != null && now.difference(_lastBackPress!) < _exitWindow) {
      await SystemNavigator.pop();
      return;
    }
    _lastBackPress = now;
    if (!mounted) return;
    showAppMessage(context, 'برای خروج دوباره دکمه بازگشت را بزنید', duration: _exitWindow);
  }

  /// Android no longer prompts once a permission is permanently denied; the
  /// only way back is the app's system settings.
  void _showPermissionSettingsHint(Set<Permission> permissions) {
    if (!mounted) return;
    final what = permissions.contains(Permission.microphone) && permissions.contains(Permission.camera)
        ? 'میکروفون و دوربین'
        : permissions.contains(Permission.microphone)
            ? 'میکروفون'
            : 'دوربین';
    _showMessage(
      'دسترسی به $what غیرفعال است. آن را از تنظیمات برنامه فعال کنید.',
      action: (label: 'تنظیمات', onPressed: openAppSettings),
    );
  }

  Future<NavigationActionPolicy> _shouldOverrideUrlLoading(
    InAppWebViewController controller,
    NavigationAction action,
  ) async {
    final uri = action.request.url;
    final newWindow = opensNewWindow(action);
    if (uri == null || widget.target.isAllowedHost(uri)) {
      if (uri == null || !newWindow) return NavigationActionPolicy.ALLOW;
      // There is only one window: show the page here, as Android does.
      await controller.loadUrl(urlRequest: action.request);
      return NavigationActionPolicy.CANCEL;
    }
    // Inside iframes, let third-party content load (payment widgets, video).
    if (!action.isForMainFrame && !newWindow) return NavigationActionPolicy.ALLOW;

    // tel:, mailto:, intent links, bank gateways, external sites: hand off to
    // the OS so they never run inside the trusted shell.
    await _openInOtherApp(uri);
    return NavigationActionPolicy.CANCEL;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        body: FutureBuilder<String?>(
          future: _initialToken,
          builder: (context, snapshot) => Stack(
            fit: StackFit.expand,
            children: [
              if (snapshot.connectionState == ConnectionState.done)
                SafeArea(child: _buildWebView(snapshot.data))
              else
                const SizedBox.expand(),
              _buildLoadingCover(),
              if (_progress < 1 && !_showOverlay && !_refreshing)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: LinearProgressIndicator(value: _progress, minHeight: 2),
                  ),
                ),
              if (_showOverlay)
                SafeArea(
                  child: OfflineOverlay(
                    isDeviceOffline: !widget.connectivity.isOnline,
                    isRetrying: _retrying,
                    onRetry: _retry,
                    onSwitchAcademy: widget.onSwitchAcademy,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// In the middle of the whole screen, as on the splash before it. During a
  /// pull-to-refresh the spinner is enough.
  Widget _buildLoadingCover() {
    return ValueListenableBuilder(
      valueListenable: _content.isBlank,
      builder: (context, isBlank, _) => AnimatedSwitcher(
        // Comes at once, or the WebView's error page shines through; only leaves softly.
        duration: Duration.zero,
        reverseDuration: const Duration(milliseconds: 200),
        layoutBuilder: (child, previous) => Stack(fit: StackFit.expand, children: [...previous, ?child]),
        child: isBlank && !_showOverlay && !_refreshing
            ? const ColoredBox(color: AppColors.background, child: Center(child: LimsLoading()))
            : const IgnorePointer(child: SizedBox.expand()),
      ),
    );
  }

  Widget _buildWebView(String? initialToken) {
    final isFirst = _webViewNumber == 0;
    return InAppWebView(
      key: ValueKey(_webViewNumber),
      initialUrlRequest: URLRequest(url: WebUri.uri(isFirst ? _initialUri : widget.target.baseUri)),
      initialUserScripts: UnmodifiableListView([
        // A later WebView opens after a logout: the first token is no longer valid.
        _bridge.buildBootstrapScript(initialToken: isFirst ? initialToken : null),
        buildBlobDownloadScript(widget.target),
      ]),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        // The portal calls window.open after a server answer (online class, quiz).
        // Without this, Android ignores it once the tap is older than about 5 s.
        // No supportMultipleWindows: the link must reach shouldOverrideUrlLoading.
        javaScriptCanOpenWindowsAutomatically: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        useShouldOverrideUrlLoading: true,
        useOnDownloadStart: true,
        mediaPlaybackRequiresUserGesture: false,
        supportZoom: false,
        builtInZoomControls: false,
        allowFileAccess: false,
        allowContentAccess: false,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
      ),
      pullToRefreshController: _pullToRefresh,
      onWebViewCreated: (controller) {
        _controller = controller;
        _bridge.attach(controller);
        _openTappedNotification();
      },
      shouldOverrideUrlLoading: _shouldOverrideUrlLoading,
      onDownloadStartRequest: (_, request) => _onDownloadStart(request),
      onPermissionRequest: (_, request) => _mediaPermissions.handle(request),
      // Untrusted TLS certificate (e.g. a self-signed dev server, net_error -202). Release
      // builds always cancel, like the platform default; debug builds accept only
      // loopback / private-network hosts (DevOverrides.acceptsUntrustedCertificate).
      onReceivedServerTrustAuthRequest: (_, challenge) async {
        final host = challenge.protectionSpace.host;
        final accept = DevOverrides.acceptsUntrustedCertificate(host);
        // iOS asks for every https connection, also for a valid certificate. No
        // answer means the system's own check, which refuses an untrusted one.
        if (isIosWebView && !accept) return null;
        if (accept) debugPrint('WebShell: accepting untrusted dev certificate for $host (debug build)');
        return ServerTrustAuthResponse(
          action: accept ? ServerTrustAuthResponseAction.PROCEED : ServerTrustAuthResponseAction.CANCEL,
        );
      },
      onLoadStart: (_, _) {
        _onPageLoadStarted();
        _payments.onPageLoading();
        if (_mainFrameFailed) setState(() => _mainFrameFailed = false);
      },
      onLoadStop: (_, _) {
        _payments.onPageLoaded();
        _endRefreshing();
        _onPageLoadStopped();
      },
      onUpdateVisitedHistory: (_, url, _) => _onVisitedHistoryUpdated(url?.uriValue),
      onProgressChanged: (_, progress) => setState(() => _progress = progress / 100),
      onReceivedError: (_, request, error) {
        if ((request.isForMainFrame ?? false) && !isInterruptedLoad(error)) {
          setState(() => _mainFrameFailed = true);
          _endRefreshing();
        }
      },
    );
  }
}
