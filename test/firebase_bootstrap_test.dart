import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/firebase/firebase_bootstrap.dart';

void main() {
  const values = {
    'FIREBASE_API_KEY': 'test-client-api-key',
    'FIREBASE_APP_ID': '1:123456:android:abcdef',
    'FIREBASE_MESSAGING_SENDER_ID': '123456',
    'FIREBASE_PROJECT_ID': 'test-project',
    'FIREBASE_STORAGE_BUCKET': 'test-project.appspot.com',
  };

  test('explicit options preserve all five supplied client values', () {
    final options = FirebaseBootstrap.optionsFromValues(values);
    expect(options.apiKey, values['FIREBASE_API_KEY']);
    expect(options.appId, values['FIREBASE_APP_ID']);
    expect(options.messagingSenderId, values['FIREBASE_MESSAGING_SENDER_ID']);
    expect(options.projectId, values['FIREBASE_PROJECT_ID']);
    expect(options.storageBucket, values['FIREBASE_STORAGE_BUCKET']);
  });

  for (final key in values.keys) {
    test(
      'rejects missing, blank or placeholder $key without leaking values',
      () {
        for (final invalid in [null, '', '  ', '<PLACEHOLDER>']) {
          final input = {...values};
          if (invalid == null) {
            input.remove(key);
          } else {
            input[key] = invalid;
          }
          expect(
            () => FirebaseBootstrap.optionsFromValues(input),
            throwsA(
              isA<StateError>().having(
                (error) => error.message,
                'message',
                contains(key),
              ),
            ),
          );
        }
      },
    );
  }

  test('SDK app ID is not an Android package name or an iOS SDK ID', () {
    for (final invalid in ['org.example.school', '1:123456:ios:abcdef']) {
      expect(
        () => FirebaseBootstrap.optionsFromValues({
          ...values,
          'FIREBASE_APP_ID': invalid,
        }),
        throwsStateError,
      );
    }
  });

  test('sender ID must be a project number', () {
    expect(
      () => FirebaseBootstrap.optionsFromValues({
        ...values,
        'FIREBASE_MESSAGING_SENDER_ID': 'test-project',
      }),
      throwsStateError,
    );
  });
}
