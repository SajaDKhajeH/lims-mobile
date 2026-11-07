import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/academy/academy_store.dart';
import 'core/payment/payment_link_service.dart';
import 'core/push/push_service.dart';
import 'core/storage/session_store.dart';
import 'networking/connectivity_service.dart';

/// Injected by build_system/build_tenant.py via --dart-define.
const _appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

/// Entry point. Only constructs services: all initialization (tenant config,
/// FCM, cached academy, connectivity) runs in SplashScreen via AppStartup, and
/// routing (Splash → WebView | AcademyDiscovery) lives in StudentShellApp.
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Subscribed before the first frame: the stream also carries the link that
  // cold-started the app (lims://<applicationId>/payment?...). Links are
  // buffered until the tenant config is loaded in the splash.
  final paymentLinks = PaymentLinkService(AppLinks().uriLinkStream)..start();

  runApp(StudentShellApp(
    sessionStore: SessionStore(),
    academyStore: AcademyStore(),
    connectivity: ConnectivityService(),
    pushService: PushService(),
    paymentLinks: paymentLinks,
    appVersion: _appVersion,
  ));
}
