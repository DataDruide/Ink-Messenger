import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';

void main() {
  group('VaultV3Session lifecycle', () {
    test('test factory copies the handle', () {
      final source = Uint8List.fromList(
        List<int>.generate(16, (i) => i + 1),
      );

      final session = VaultV3Session.forTesting(source);
      source.fillRange(0, source.length, 0);

      expect(session.isClosed, isFalse);
    });

    test('invalidated session is marked closed', () {
      final session = VaultV3Session.forTesting(
        Uint8List.fromList(List<int>.generate(16, (i) => i + 1)),
      );

      expect(session.isClosed, isFalse);

      session.invalidateForTesting();

      expect(session.isClosed, isTrue);
    });

    test('V3 data domains are distinct', () {
      expect(
        VaultV3DataDomain.contacts,
        isNot(VaultV3DataDomain.groups),
      );
      expect(VaultV3DataDomain.contacts.ffiValue, 1);
      expect(VaultV3DataDomain.groups.ffiValue, 2);
    });
  });
}
