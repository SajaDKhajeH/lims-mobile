import '../../core/tenant/tenant_config.dart';

/// Portal pages that only show data, so a reload loses nothing.
///
/// Every other page has no pull-to-refresh: a reload there would drop what the
/// student typed or selected (survey, profile, registration, debts to pay), or
/// repeat a payment step. A new portal page has none until it is added here.
const _refreshablePages = {
  'dashboard',
  'my-class',
  'transaction',
  'wallet',
  'academic-report',
  'notification',
  'quiz',
  'educational-file',
  'more',
  'about',
};

/// Whether pulling down on the page at [url] may reload it. Pages below a
/// listed one count too (`/my-class/12/session/3`).
bool isRefreshablePage(Uri? url, PortalTarget target) {
  if (url == null || !target.isAllowedHost(url)) return false;
  final segments = url.pathSegments.where((segment) => segment.isNotEmpty);
  return segments.isNotEmpty && _refreshablePages.contains(segments.first);
}
