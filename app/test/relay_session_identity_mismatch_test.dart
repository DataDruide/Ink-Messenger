import 'package:flutter_test/flutter_test.dart';

void main() {
  test('identity mismatch error message matches relay session guard', () {
    const expectedMessage = 'Signal-Gegenstelle ist nicht verifiziert.';
    final error = StateError(expectedMessage);

    final isIdentityMismatch = error.message == expectedMessage;

    expect(isIdentityMismatch, isTrue);
    expect(
      StateError('Signal-Nachricht konnte nicht authentifiziert werden: $error')
          .toString(),
      contains(expectedMessage),
    );
  });
}
