import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:student_shell/bridge/web_media_permissions.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

final _target = PortalTarget(baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'), academyCode: '1327');

PermissionRequest _request(String origin, List<PermissionResourceType> resources) =>
    PermissionRequest(origin: WebUri(origin), resources: resources);

/// Records which runtime permissions were asked for and answers from [answers].
class _FakeSystem {
  _FakeSystem(this.answers);
  final Map<Permission, RuntimePermissionResult> answers;
  final asked = <Permission>[];

  Future<RuntimePermissionResult> call(Permission p) async {
    asked.add(p);
    return answers[p] ?? RuntimePermissionResult.denied;
  }
}

void main() {
  const portal = 'https://my.afaqdemo.nscom.ir';
  final mic = PermissionResourceType.MICROPHONE;
  final cam = PermissionResourceType.CAMERA;

  test('portal page asking for the microphone is granted after the runtime prompt', () async {
    final system = _FakeSystem({Permission.microphone: RuntimePermissionResult.granted});
    final perms = WebMediaPermissions(target: _target, requester: system.call);

    final response = await perms.handle(_request(portal, [mic]));

    expect(response.action, PermissionResponseAction.GRANT);
    expect(response.resources, [mic]);
    expect(system.asked, [Permission.microphone]);
  });

  test('user denies the runtime prompt -> WebView request denied', () async {
    final system = _FakeSystem({Permission.microphone: RuntimePermissionResult.denied});
    final perms = WebMediaPermissions(target: _target, requester: system.call);

    final response = await perms.handle(_request(portal, [mic]));
    expect(response.action, PermissionResponseAction.DENY);
  });

  test('foreign origin is denied without ever prompting the user', () async {
    final system = _FakeSystem({Permission.microphone: RuntimePermissionResult.granted});
    final perms = WebMediaPermissions(target: _target, requester: system.call);

    for (final origin in ['https://evil.example.com', 'http://my.afaqdemo.nscom.ir', 'https://nscom.ir']) {
      final response = await perms.handle(_request(origin, [mic]));
      expect(response.action, PermissionResponseAction.DENY, reason: origin);
    }
    expect(system.asked, isEmpty);
  });

  test('unsupported resources are never granted', () async {
    final system = _FakeSystem({});
    final perms = WebMediaPermissions(target: _target, requester: system.call);

    final response = await perms.handle(_request(portal, [PermissionResourceType.PROTECTED_MEDIA_ID]));
    expect(response.action, PermissionResponseAction.DENY);
    expect(system.asked, isEmpty);
  });

  test('audio+video with only the microphone allowed grants just the microphone', () async {
    final system = _FakeSystem({
      Permission.microphone: RuntimePermissionResult.granted,
      Permission.camera: RuntimePermissionResult.denied,
    });
    final perms = WebMediaPermissions(target: _target, requester: system.call);

    final response = await perms.handle(_request(portal, [mic, cam]));
    expect(response.action, PermissionResponseAction.GRANT);
    expect(response.resources, [mic]);
  });

  test('CAMERA_AND_MICROPHONE (iOS) expands to both runtime permissions', () async {
    final system = _FakeSystem({
      Permission.microphone: RuntimePermissionResult.granted,
      Permission.camera: RuntimePermissionResult.granted,
    });
    final perms = WebMediaPermissions(target: _target, requester: system.call);

    final response = await perms.handle(_request(portal, [PermissionResourceType.CAMERA_AND_MICROPHONE]));
    expect(response.resources, unorderedEquals([mic, cam]));
    expect(system.asked, unorderedEquals([Permission.microphone, Permission.camera]));
  });

  test('permanently denied reports to the UI so it can link to settings', () async {
    Set<Permission>? reported;
    final system = _FakeSystem({Permission.microphone: RuntimePermissionResult.permanentlyDenied});
    final perms = WebMediaPermissions(
      target: _target,
      requester: system.call,
      onPermanentlyDenied: (p) => reported = p,
    );

    final response = await perms.handle(_request(portal, [mic]));
    expect(response.action, PermissionResponseAction.DENY);
    expect(reported, {Permission.microphone});
  });

  test('concurrent requests are serialized (one system prompt at a time)', () async {
    var inFlight = 0;
    var maxInFlight = 0;
    Future<RuntimePermissionResult> slow(Permission p) async {
      maxInFlight = (++inFlight) > maxInFlight ? inFlight : maxInFlight;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      inFlight--;
      return RuntimePermissionResult.granted;
    }

    final perms = WebMediaPermissions(target: _target, requester: slow);
    await Future.wait([
      perms.handle(_request(portal, [mic])),
      perms.handle(_request(portal, [cam])),
    ]);
    expect(maxInFlight, 1);
  });
}
