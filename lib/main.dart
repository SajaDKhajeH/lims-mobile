import 'package:app_links/app_links.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/academy/academy_lookup_service.dart';
import 'core/academy/academy_store.dart';
import 'core/academy/qr_academy_resolver.dart';
import 'core/config/app_environment.dart';
import 'core/dev/dev_overrides.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/payment/payment_link_service.dart';
import 'core/portal/portal_resolver.dart';
import 'core/portal/portal_url_service.dart';
import 'core/portal/portal_url_store.dart';
import 'core/push/push_messaging.dart';
import 'core/push/push_service.dart';
import 'core/storage/session_store.dart';
import 'core/update/update_launcher.dart';
import 'core/update/update_prompt_store.dart';
import 'core/update/version_check_service.dart';
import 'core/webview/webview_support.dart';
import 'networking/connectivity_service.dart';

/// Injected by build_system/build_tenant.py via --dart-define.
const _appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

/// Firebase is initialized explicitly before any messaging use or runApp.
/// Tenant loading, FCM registration, cached academy and connectivity then run
/// in SplashScreen via AppStartup; routing lives in StudentShellApp.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Subscribed before the first frame: the stream also carries the link that
  // cold-started the app (lims://<applicationId>/payment?...). Links are
  // buffered until the tenant config is loaded in the splash.
  final paymentLinks = PaymentLinkService(AppLinks().uriLinkStream)..start();

  final hasPush = FirebaseBootstrap.isConfigured;
  if (hasPush) {
    await FirebaseBootstrap.initialize();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  // APP_BUILD_NUMBER / API_BASE_URL. The version check needs both; a dedicated
  // app needs API_BASE_URL to find its portal.
  final environment = AppEnvironment.fromDefines();

  runApp(
    StudentShellApp(
      sessionStore: SessionStore(),
      academyStore: AcademyStore(),
      connectivity: ConnectivityService(),
      pushService: PushService(messaging: hasPush ? null : const NoPushMessaging()),
      portalResolver: PortalResolver(
        service: PortalUrlService.forEnvironment(environment),
        store: SecurePortalUrlStore(),
        // Debug builds may use a local portal (DEV_PORTAL_URL).
        overrideUri: DevOverrides.portalUrl(),
      ),
      paymentLinks: paymentLinks,
      appVersion: _appVersion,
      updatePromptStore: SecureUpdatePromptStore(),
      updateLauncher: UpdateLauncher(),
      webViewSupport: WebViewSupport(),
      qrAcademyResolver: QrAcademyResolver(PortalUrlService.forEnvironment(environment)),
      academyLookup: AcademyLookupService.forEnvironment(environment),
      versionCheckFor: (tenant) => VersionCheckService.forEnvironment(environment, appPackage: tenant.applicationId),
    ),
  );
}
