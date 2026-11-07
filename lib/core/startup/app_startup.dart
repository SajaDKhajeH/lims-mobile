import 'dart:async';

import '../../networking/connectivity_service.dart';
import '../academy/academy.dart';
import '../academy/academy_store.dart';
import '../dev/dev_overrides.dart';
import '../push/push_service.dart';
import '../tenant/tenant_config.dart';
import '../tenant/tenant_manager.dart';

/// Where the app goes after the splash.
sealed class StartupRoute {
  const StartupRoute();
}

/// Open the portal: dedicated tenant, or public tenant with a saved academy.
class OpenPortal extends StartupRoute {
  const OpenPortal(this.target, {this.academy});
  final PortalTarget target;
  final Academy? academy;
}

/// Public tenant without a saved academy.
class OpenDiscovery extends StartupRoute {
  const OpenDiscovery();
}

/// MIGRATION_SPEC.md §1 routing rules, kept pure so they are unit-tested:
///   Dedicated                      → WebView
///   Public + cached academy        → WebView (cached academy)
///   Public + no cached academy     → Academy Discovery
StartupRoute resolveStartupRoute(TenantConfig tenant, Academy? cachedAcademy) {
  if (!tenant.isPublic) return OpenPortal(tenant.dedicatedTarget!);
  if (cachedAcademy != null && tenant.publicConfig!.isAllowedAcademyUri(cachedAcademy.baseUri)) {
    return OpenPortal(cachedAcademy.toTarget(), academy: cachedAcademy);
  }
  return const OpenDiscovery();
}

class StartupResult {
  const StartupResult({required this.tenant, required this.route});
  final TenantConfig tenant;
  final StartupRoute route;
}

/// Splash-time initialization (MIGRATION_SPEC.md §3.1).
class AppStartup {
  AppStartup({
    required this.connectivity,
    required this.academyStore,
    required this.pushService,
  });

  final ConnectivityService connectivity;
  final AcademyStore academyStore;
  final PushService pushService;

  /// Spec: splash shows for at least 1.5 s, or until initialization finishes.
  static const minimumSplash = Duration(milliseconds: 1500);

  /// FCM is waited for at most this long; it continues in the background.
  static const pushWaitBudget = Duration(seconds: 3);

  /// [onTenantLoaded] fires as soon as the config is parsed, so the splash can
  /// show tenant branding (title) while the remaining tasks run.
  Future<StartupResult> run({void Function(TenantConfig tenant)? onTenantLoaded}) async {
    final minimum = Future<void>.delayed(minimumSplash);

    // 1. Load + validate tenant_config.json (throws TenantConfigException).
    //    Debug builds may point a dedicated tenant at a local portal (DEV_PORTAL_URL).
    final tenant = DevOverrides.apply((await TenantManager.load()).config);
    onTenantLoaded?.call(tenant);

    // 2-4 in parallel: FCM, cached academy (public only), connectivity.
    final results = await Future.wait<Object?>([
      pushService.initialize().timeout(pushWaitBudget, onTimeout: () {}),
      tenant.isPublic ? academyStore.load() : Future<Academy?>.value(),
      connectivity.start(),
    ]);
    await minimum;

    return StartupResult(tenant: tenant, route: resolveStartupRoute(tenant, results[1] as Academy?));
  }
}
