import '../../core/tenant/tenant_config.dart';

/// Portal pages that only show data, so a reload loses nothing.
///
/// Every other page has no pull-to-refresh: a reload there would drop what the
/// student typed or selected (survey, profile, registration, debts to pay), or
/// repeat a payment step. A new portal page has none until it is added here.
const _refreshablePages = {
  'dashboard',
  'transaction',
  'wallet',
  'notification',
  'quiz',
  'educational-file',
  'more',
  'about',
};

/// The same, including the pages below them (`/my-class/12/session/3`).
const _refreshableSections = {'my-class', 'academic-report'};

/// Whether pulling down on the page at [url] may reload it.
bool isRefreshablePage(Uri? url, PortalTarget target) {
  if (url == null || !target.isAllowedHost(url)) return false;
  final segments = url.pathSegments.where((segment) => segment.isNotEmpty).toList();
  if (segments.isEmpty) return false;
  return _refreshableSections.contains(segments.first) ||
      (segments.length == 1 && _refreshablePages.contains(segments.first));
}
