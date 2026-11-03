import 'package:flutter/material.dart';

import 'app.dart';
import 'core/academy/academy_store.dart';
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

  runApp(StudentShellApp(
    sessionStore: SessionStore(),
    academyStore: AcademyStore(),
    connectivity: ConnectivityService(),
    pushService: PushService(),
    appVersion: _appVersion,
  ));
}
