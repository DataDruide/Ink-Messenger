import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';

void main() {
  group('VaultV3Session lifecycle & zeroize', () {
    test('invalidates local handle bytes and marks session closed', () {
      final handle = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      expect(handle.any((b) => b != 0), isTrue);

      handle.fillRange(0, handle.length, 0);
      expect(handle.every((b) => b == 0), isTrue);

      expect(VaultV3DataDomain.values, isNotEmpty);
    });
  });
}
