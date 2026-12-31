import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:student_shell/core/payment/payment_link_service.dart';
import 'package:student_shell/core/push/push_messaging.dart';
import 'package:student_shell/core/push/push_service.dart';
import 'package:student_shell/core/storage/session_store.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/core/tenant/tenant_manager.dart';
import 'package:student_shell/networking/connectivity_service.dart';
import 'package:student_shell/ui/shell/web_shell_screen.dart';
import 'package:url_launcher/url_launcher.dart';

/// Test app, never shipped: the real [WebShellScreen] with a small local page in
/// place of the portal, to see how WKWebView behaves. `probe.sh` builds it, runs
/// it on a simulator and checks the results.
///
/// A simulator app can use the Mac's files, so the results go to a text file.
const _folder = String.fromEnvironment('PROBE_DIR');
const _port = 8443;
const _site = 'https://localhost:$_port';

void _report(String name, Object? value) =>
    File('$_folder/results.txt').writeAsStringSync('$name=$value\n', mode: FileMode.append, flush: true);

/// The bundle id of this build.
late final String _appId;

/// Whether the steps of the start page ran in this start of the app.
bool _stepsRan = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final links = PaymentLinkService(AppLinks().uriLinkStream)..start();
  final tenant = (await TenantManager.load()).config;
  _appId = tenant.applicationId;
  links.bindTenant(_appId);
  _report('permission.microphone', (await Permission.microphone.status).name);
  _report('permission.camera', (await Permission.camera.status).name);

  // Left in the keychain on purpose: a new installation must not find it.
  final sessions = SessionStore();
  _report('keychain.before', await sessions.readToken());
  await sessions.writeToken('probe-token');

  final security = SecurityContext()
    ..useCertificateChain('$_folder/cert.pem')
    ..usePrivateKey('$_folder/key.pem');
  final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, _port, security);
  server.listen(_answer);

  final connectivity = ConnectivityService();
  await connectivity.start();
  _report('online', connectivity.isOnline);
  runApp(MaterialApp(
    locale: const Locale('fa'),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: WebShellScreen(
        tenant: tenant,
        target: PortalTarget(baseUri: Uri.parse('$_site/'), academyCode: tenant.academyCode!),
        sessionStore: sessions,
        connectivity: connectivity,
        pushService: PushService(messaging: const NoPushMessaging()),
        paymentLinks: links,
        appVersion: 'probe',
      ),
    ),
  ));
}

Future<void> _answer(HttpRequest request) async {
  final path = request.uri.path;
  final response = request.response;
  if (path == '/log') {
    final entry = jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
    _report(entry['name'] as String, entry['value']);
    if (entry['name'] == 'bridge') _stepsRan = true;
    // Not in a later start: the links would disturb ui_test.swift.
    if (entry['name'] == 'finished' && _stepsRan) unawaited(_openPaymentLinks());
  } else if (path == '/saved') {
    // The page waits for this answer before it goes on.
    await _reportSavedFile();
  } else if (path == '/file.zip') {
    response.headers
      ..contentType = ContentType('application', 'zip')
      ..add('Content-Disposition', 'attachment; filename="file.zip"');
    response.write('zip');
  } else {
    _report('page', path);
    response.headers.contentType = ContentType.html;
    response.write(_page);
  }
  await response.close();
}

Future<void> _reportSavedFile() async {
  // Dart has no environment variables on iOS; the temporary folder is next to it.
  final documents = Directory('${Directory.systemTemp.parent.path}/Documents');
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final names = documents.existsSync()
        ? documents.listSync().map((entry) => entry.path.split('/').last).where((name) => name.startsWith('probe'))
        : const <String>[];
    if (names.isNotEmpty) return _report('blob.saved', names.first);
  }
  _report('blob.saved', 'nothing in ${documents.path} (exists: ${documents.existsSync()})');
}

/// From the app itself: for a link from outside (`simctl openurl`) iOS first asks
/// "Open in ...?", and nobody is there to answer.
Future<void> _openPaymentLinks() async {
  for (final link in ['$_appId://payment?status=success&tracking=PROBE-1', 'lims://$_appId/payment?status=failed&tracking=PROBE-2']) {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!await launchUrl(Uri.parse(link))) _report('payment', 'iOS refused $link');
  }
}

/// Every step reports one line. `/` runs the steps; the other pages are targets.
const _page = r"""
<!doctype html><html lang="fa" dir="rtl"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<body style="font-family: sans-serif; padding: 24px"><h2>صفحهٔ آزمایش</h2><a href="/form">form</a><pre id="out" dir="ltr"></pre>
<script>
const out = document.getElementById('out');
const log = (name, value) => {
  out.textContent += name + '=' + value + '\n';
  return fetch('/log', { method: 'POST', body: JSON.stringify({ name, value }) });
};
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const bridge = (...args) => window.flutter_inappwebview.callHandler(...args);
const cookie = (name) => document.cookie.split('; ').includes(name + '=1');
const loginCookies = () => document.cookie.split('; ').filter((one) => /^(access|refresh)_token=/.test(one)).sort().join(',');

window.addEventListener('nativepaymentresult', (event) =>
  log('payment', event.detail.status + ':' + event.detail.tracking));

async function first() {
  const shell = window.NativeShell || {};
  await log('shell', shell.platform + ':' + shell.applicationId);
  await log('token.injected', localStorage.getItem('access_token'));
  await log('cookie.persistent', cookie('persistent'));
  await log('cookie.session', cookie('session'));
  await log('cookie.login', loginCookies());
  // The steps ran before: this is the page after the logout or after a new start.
  if (cookie('persistent')) return log('finished', true);

  document.cookie = 'persistent=1; max-age=604800; path=/; Secure; SameSite=Strict';
  document.cookie = 'session=1; path=/; Secure; SameSite=Strict';
  // Like the portal's authStorage: no expiry date. The app adds one, and the page must still be able to
  // replace the cookie (next renewal) and to delete it (logout).
  document.cookie = 'refresh_token=old; path=/; Secure; SameSite=Strict';
  document.cookie = 'access_token=old; path=/; Secure; SameSite=Strict';
  await wait(1500);
  document.cookie = 'refresh_token=new; path=/; Secure; SameSite=Strict';
  document.cookie = 'access_token=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/; Secure; SameSite=Strict';
  await wait(1500);
  await log('cookie.login.changed', loginCookies());
  await log('bridge', (await bridge('app.getInfo'))?.version);

  const link = document.createElement('a');
  link.href = URL.createObjectURL(new Blob(['probe'], { type: 'text/plain' }));
  link.download = 'probe.txt';
  document.body.append(link);
  await log('blob.clicked', true);
  link.click();
  await fetch('/saved');

  try {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
    await log('microphone', stream.getAudioTracks().length);
    stream.getTracks().forEach((track) => track.stop());
  } catch (error) {
    await log('microphone', error.name);
  }

  // Nothing opens this on a simulator; the page must stay.
  window.open('probe-unknown://x', '_blank');
  await wait(1500);
  location.href = 'probe-unknown://y';
  await wait(1500);
  await log('unknown.links', 'page stayed');
  window.open('/second', '_blank');
}

async function second() {
  await log('second.history', history.length);
  await wait(500);
  location.replace('/third');
}

async function third() {
  await log('third.history', history.length);
  await bridge('auth.clearToken');
  location.href = '/login';
}

// For ui_test.swift. Laid out like the portal's chat: as high as the screen, the field at the bottom.
function form() {
  document.body.style.cssText = 'margin: 0; height: 100dvh; display: flex; flex-direction: column; font-family: sans-serif';
  document.body.innerHTML = '<h2>header</h2><button aria-label="picture" style="padding: 12px">picture</button>' +
    '<input id="file" type="file" accept="image/*" hidden><div style="flex: 1; background: #E6F5F7"></div>' +
    '<input id="text" type="text" aria-label="message" autocapitalize="off" autocorrect="off" style="font-size: 16px; padding: 12px">';
  const send = (name, value) => fetch('/log', { method: 'POST', body: JSON.stringify({ name, value }) });
  const text = document.getElementById('text');
  document.querySelector('button').onclick = () => document.getElementById('file').click();
  text.oninput = () => send('form.text', text.value);
  text.onfocus = () => setTimeout(() => send('form.viewport',
    [innerHeight, visualViewport.height, visualViewport.offsetTop, scrollY].map(Math.round).join('/')), 1500);
}

const steps = { '/form': form, '/second': second, '/third': third, '/login': () => log('login', 'loaded') };
addEventListener('load', () => {
  // The root page opens again in a new WebView after the logout.
  const step = steps[location.pathname];
  if (step) return step();
  log('root.history', history.length).then(first);
});
</script></body></html>
""";
