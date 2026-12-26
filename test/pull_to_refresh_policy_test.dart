import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/ui/shell/pull_to_refresh_policy.dart';

void main() {
  final target = PortalTarget(baseUri: Uri.parse('https://my.academy.ir/'), academyCode: '1');
  bool refreshable(String url) => isRefreshablePage(Uri.parse(url), target);

  test('pages that only show data can be refreshed', () {
    expect(refreshable('https://my.academy.ir/dashboard'), isTrue);
    expect(refreshable('https://my.academy.ir/dashboard/?tab=1#x'), isTrue);
    expect(refreshable('https://my.academy.ir/my-class/12/session/3'), isTrue);
    expect(refreshable('https://my.academy.ir/academic-report/5/report'), isTrue);
  });

  test('pages with user input or a payment cannot', () {
    for (final path in [
      '',
      'login',
      'auth/login/phone-number',
      'start/personal-info',
      'survey',
      'profile',
      'register',
      'chat',
      'limsa/chat/7',
      'financial-management',
      'pre-payment',
      'payment-gateway/recipt',
      'l/some-key',
      'dashboard-new',
      'quiz/123',
    ]) {
      expect(refreshable('https://my.academy.ir/$path'), isFalse, reason: path);
    }
  });

  test('other hosts and schemes cannot', () {
    expect(refreshable('https://bank.example/dashboard'), isFalse);
    expect(refreshable('http://my.academy.ir/dashboard'), isFalse);
    expect(refreshable('about:blank'), isFalse);
    expect(isRefreshablePage(null, target), isFalse);
  });
}
