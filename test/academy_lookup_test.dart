import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_shell/core/academy/academy_lookup_service.dart';
import 'package:student_shell/core/config/app_environment.dart';

void main() {
  late http.Request request;

  Future<Object> lookup(Object? body, {int status = 200}) async {
    final service = HttpAcademyLookupService(
      apiBaseUri: Uri.parse('https://api.unit.test/student'),
      client: MockClient((r) async {
        request = r;
        return http.Response(body is String ? body : jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    try {
      return await service.lookup('0012345679');
    } on AcademyLookupException catch (e) {
      return e.message;
    }
  }

  Map<String, Object?> ok(Object? data) => {'data': data, 'isSuccess': true, 'message': null};
  const one = {'customerId': 1327, 'name': 'آفاق', 'portalUrl': 'https://my.academy.com'};

  test('sends the code in the body, never in the address', () async {
    await lookup(ok(const []));
    expect(request.method, 'POST');
    expect('${request.url}', 'https://api.unit.test/student/api/v1/mobile-application/academies-by-national-code');
    expect(jsonDecode(request.body), {'nationalCode': '0012345679'});
  });

  test('academies of the server are verified, also on their own domain', () async {
    final academies = await lookup(ok([one])) as List;
    final academy = academies.single;
    expect((academy.id, academy.name, academy.isVerified), ('1327', 'آفاق', true));
    expect(academy.baseUri, Uri.parse('https://my.academy.com/'));
  });

  test('an unknown student is an empty list, not an error', () async {
    expect(await lookup(ok(const [])), isEmpty);
  });

  test('an unusable entry does not hide the others', () async {
    final academies = await lookup(ok([
      {...one, 'portalUrl': 'http://plain.test'},
      {...one, 'customerId': 0},
      {...one, 'portalUrl': null},
      'text',
      {...one, 'customerId': 7, 'name': ' '},
    ])) as List;
    expect(academies.map((a) => (a.id, a.name)), [('7', 'my.academy.com')]);
  });

  test('too many requests shows the text of the server', () async {
    expect(await lookup({'message': 'بعداً دوباره تلاش کنید', 'isSuccess': false}, status: 429), 'بعداً دوباره تلاش کنید');
  });

  test('any other failure is an error, never "not found"', () async {
    for (final answer in [
      lookup({'message': 'boom', 'isSuccess': false}, status: 500),
      lookup({'message': 'invalid', 'isSuccess': false}, status: 400),
      lookup({'data': [one], 'isSuccess': false}),
      lookup(ok(null)),
      lookup('<html>gateway</html>', status: 502),
      lookup('<html>ok</html>'),
      lookup('no text of the server', status: 429),
    ]) {
      expect(await answer, contains('خطای سرور'));
    }
  });

  test('no answer in time', () async {
    final service = HttpAcademyLookupService(
      apiBaseUri: Uri.parse('https://api.unit.test'),
      client: MockClient((_) => Completer<http.Response>().future),
      timeout: const Duration(milliseconds: 20),
    );
    await expectLater(service.lookup('0012345679'), throwsA(isA<AcademyLookupException>()));
  });

  test('a build without a server address says to scan the code', () async {
    final service = AcademyLookupService.forEnvironment(const AppEnvironment());
    await expectLater(
      service.lookup('0012345679'),
      throwsA(isA<AcademyLookupException>().having((e) => e.message, 'message', contains('کیوآر'))),
    );
  });
}
