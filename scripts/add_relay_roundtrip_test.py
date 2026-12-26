#!/usr/bin/env python3
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

TEST_SNIPPET = """
  test('Encrypted roundtrip and ratchet rotation after PQXDH handshake',
      () async {
    final relay = await _LoopbackRelay.start();
    EncryptedRelaySession? host;
    EncryptedRelaySession? guest;
    SignalEndpoint? hostEndpoint;
    SignalEndpoint? guestEndpoint;
    EphemeralChannelSession? hostSession;
    EphemeralChannelSession? guestSession;
    final hostReceivedFrames = <DecodedRelayFrame>[];
    final guestReceivedFrames = <DecodedRelayFrame>[];

    try {
      hostEndpoint = SignalProtocol.create(
        base64Encode(List<int>.generate(32, (i) => (i + 0x31) & 0xFF)),
      );
      guestEndpoint = SignalProtocol.create(
        base64Encode(List<int>.generate(32, (i) => (i + 0x42) & 0xFF)),
      );
      hostEndpoint.pinPeerIdentity(guestEndpoint.identity);
      guestEndpoint.pinPeerIdentity(hostEndpoint.identity);

      final hostRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      hostSession = await hostRelay.createChannel(
        ttlSeconds: 45,
        identitySeed:
            base64Encode(List<int>.generate(32, (i) => (i + 0x31) & 0xFF)),
        expectedPeerIdentity: guestEndpoint.identity,
      );

      final guestRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      guestSession = guestRelay.joinFromInvite(
        hostSession.encodeInvitePayload(),
        identitySeed:
            base64Encode(List<int>.generate(32, (i) => (i + 0x42) & 0xFF)),
        expectedPeerIdentity: hostEndpoint.identity,
      );

      host = await hostRelay.openEncryptedSession(hostSession);
      guest = await guestRelay.openEncryptedSession(guestSession);

      await Future.wait([
        host.establishHandshake(timeout: const Duration(seconds: 5)),
        guest.establishHandshake(timeout: const Duration(seconds: 5)),
      ]);
      expect(host.isReady, isTrue);
      expect(guest.isReady, isTrue);

      final hostFrames = StreamQueue<DecodedRelayFrame>(host.incomingFrames);
      final guestFrames = StreamQueue<DecodedRelayFrame>(guest.incomingFrames);

      const samplePlaintext = 'ratchet-check-payload';
      final framedNoRotate = host.buildFramedPayload(
        Uint8List.fromList(utf8.encode(samplePlaintext)),
        rotate: false,
      );
      final framedRotate = host.buildFramedPayload(
        Uint8List.fromList(utf8.encode(samplePlaintext)),
        rotate: true,
      );
      expect(framedNoRotate, isNotEmpty);
      expect(framedRotate, isNotEmpty);
      expect(framedRotate, isNot(equals(framedNoRotate)));

      await host.sendEncryptedFrame(
        Uint8List.fromList(utf8.encode('host-before-rotate')),
        rotate: false,
      );
      final guestFrame1 = await guestFrames.next.timeout(
        const Duration(seconds: 5),
      );
      guestReceivedFrames.add(guestFrame1);
      expect(guestFrame1.payloadAsText, 'host-before-rotate');

      await host.sendEncryptedFrame(
        Uint8List.fromList(utf8.encode('host-after-rotate')),
        rotate: true,
      );
      final guestFrame2 = await guestFrames.next.timeout(
        const Duration(seconds: 5),
      );
      guestReceivedFrames.add(guestFrame2);
      expect(guestFrame2.payloadAsText, 'host-after-rotate');

      await guest.sendEncryptedFrame(
        Uint8List.fromList(utf8.encode('guest-reply-rotated')),
        rotate: true,
      );
      final hostFrame1 = await hostFrames.next.timeout(
        const Duration(seconds: 5),
      );
      hostReceivedFrames.add(hostFrame1);
      expect(hostFrame1.payloadAsText, 'guest-reply-rotated');

      await hostFrames.cancel(immediate: true);
      await guestFrames.cancel(immediate: true);
    } finally {
      await host?.close();
      await guest?.close();

      for (final frame in hostReceivedFrames) {
        expect(frame.payload.every((byte) => byte == 0), isTrue);
      }
      for (final frame in guestReceivedFrames) {
        expect(frame.payload.every((byte) => byte == 0), isTrue);
      }

      hostSession?.dispose();
      guestSession?.dispose();
      hostEndpoint?.dispose();
      guestEndpoint?.dispose();
      await relay.close();
    }
  });
"""


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Ergänzt einen E2E-Roundtrip- und Ratchet-Rotationstest in relay_integration_test.dart."
    )
    parser.add_argument(
        "target",
        nargs="?",
        default="app/test/relay_integration_test.dart",
    )
    args = parser.parse_args()

    path = Path(args.target)
    if not path.is_file():
        print(f"Fehler: Datei nicht gefunden: {path}", file=sys.stderr)
        return 1

    source = path.read_text(encoding="utf-8")
    test_name = "Encrypted roundtrip and ratchet rotation after PQXDH handshake"
    if test_name in source:
        print("Test existiert bereits – nichts geändert.")
        return 0

    anchor = re.search(
        r"test\('Invalid control frame closes an established session'[\s\S]*?\n  \}\);\s*\n\}",
        source,
    )
    if not anchor:
        print("Anker-Test nicht gefunden; bitte manuell einfügen.", file=sys.stderr)
        return 1

    insert_at = anchor.end() - 2
    updated = source[:insert_at] + TEST_SNIPPET + source[insert_at:]
    path.write_text(updated, encoding="utf-8")
    print(f"OK: Test in {path} ergänzt.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
