import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/relay_client.dart';

void main() {
  group('EphemeralChannelSession.zeroize', () {
    test('überschreibt sensible Puffer mit Nullen und ist idempotent', () {
      final sessionKey = Uint8List.fromList([1, 2, 3, 4]);
      final hybridBundle = Uint8List.fromList([5, 6, 7, 8]);
      final inviteSecret = Uint8List.fromList([9, 10, 11, 12]);
      final signalBundle = Uint8List.fromList([13, 14, 15, 16]);
      final peerIdentity = Uint8List.fromList([17, 18, 19, 20]);

      final session = EphemeralChannelSession(
        channelId: 'ch-test',
        joinSecret: 'secret-value',
        ttlSeconds: 60,
        wsUri: Uri.parse('wss://relay.example.org/ws'),
        relayOrigin: 'https://relay.example.org',
        sessionKey: sessionKey,
        hybridPublicBundle: hybridBundle,
        inviteSecret: inviteSecret,
        signalBundle: signalBundle,
        expectedPeerIdentity: peerIdentity,
      );

      expect(session.isZeroized, isFalse);

      session.zeroize();
      expect(session.isZeroized, isTrue);
      expect(sessionKey, everyElement(0));
      expect(hybridBundle, everyElement(0));
      expect(inviteSecret, everyElement(0));
      expect(signalBundle, everyElement(0));
      expect(peerIdentity, everyElement(0));

      // Zweiter Aufruf darf nicht fehlschlagen.
      session.zeroize();
      expect(session.isZeroized, isTrue);
    });
  });
}
