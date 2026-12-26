import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/relay_client.dart';

class _LoopbackRelay {
  final HttpServer _server;
  final Set<WebSocket> _peers = {};
  late final StreamSubscription<HttpRequest> _requests;

  _LoopbackRelay._(this._server) {
    _requests = _server.listen((request) {
      unawaited(_accept(request));
    });
  }

  int get port => _server.port;

  static Future<_LoopbackRelay> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _LoopbackRelay._(server);
  }

  Future<void> _accept(HttpRequest request) async {
    if (request.method == 'POST' && request.uri.path == '/channels') {
      final body = await utf8.decoder.bind(request).join();
      final decoded =
          body.isEmpty ? <String, dynamic>{} : jsonDecode(body) as Object;
      final ttl = decoded is Map && decoded['ttl_seconds'] is num
          ? (decoded['ttl_seconds'] as num).toInt().clamp(5, 3600)
          : 30;
      final channelId =
          'chan-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
      request.response
        ..statusCode = 201
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'channel_id': channelId,
          'join_secret': 'join-secret-for-loopback-relay-1234',
          'ttl_seconds': ttl,
        }));
      await request.response.close();
      return;
    }
    if (request.method == 'POST' && request.uri.path.endsWith('/close')) {
      request.response.statusCode = 204;
      await request.response.close();
      return;
    }
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(request);
      _peers.add(socket);
      socket.listen(
        (event) {
          for (final peer in _peers.toList()) {
            if (!identical(peer, socket) && peer.readyState == WebSocket.open) {
              try {
                peer.add(event);
              } on StateError {
                // Peer kann zwischen readyState-Prüfung und add() schließen.
              }
            }
          }
        },
        onDone: () => _peers.remove(socket),
      );
      return;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<void> closeConnections() async {
    final peers = _peers.toList();
    await Future.wait(peers.map((peer) => peer.close()));
  }

  Future<void> close() async {
    await _requests.cancel();
    for (final peer in _peers.toList()) {
      await peer.close();
    }
    await _server.close(force: true);
  }
}

// Edge-Case-Verträge (Disconnect, Timeout-Reset, Replay/Rekey)
void main() {
  test('Two relay clients confirm the PQXDH handshake before chat', () async {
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
        base64Encode(List<int>.generate(32, (i) => (i + 0x11) & 0xFF)),
      );
      guestEndpoint = SignalProtocol.create(
        base64Encode(List<int>.generate(32, (i) => (i + 0x22) & 0xFF)),
      );
      hostEndpoint.pinPeerIdentity(guestEndpoint.identity);
      guestEndpoint.pinPeerIdentity(hostEndpoint.identity);

      final hostRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      final guestIdentityBefore = Uint8List.fromList(guestEndpoint.identity);

      hostSession = await hostRelay.createChannel(
        ttlSeconds: 45,
        identitySeed:
            base64Encode(List<int>.generate(32, (i) => (i + 0x11) & 0xFF)),
        expectedPeerIdentity: guestEndpoint.identity,
      );

      expect(
        guestEndpoint.identity,
        orderedEquals(guestIdentityBefore),
        reason:
            'createChannel darf den fremden Identitätspuffer nicht übernehmen.',
      );
      guestIdentityBefore.fillRange(0, guestIdentityBefore.length, 0);

      final guestRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      guestSession = guestRelay.joinFromInvite(
        hostSession.encodeInvitePayload(),
        identitySeed:
            base64Encode(List<int>.generate(32, (i) => (i + 0x22) & 0xFF)),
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
      expect(hostSession.canShareInvite, isFalse);

      final hostFrames = StreamQueue<DecodedRelayFrame>(host.incomingFrames);
      final guestFrames = StreamQueue<DecodedRelayFrame>(guest.incomingFrames);

      for (final message in const [
        'guest message 1',
        'guest message 2',
        'guest message 3',
        'guest message 4',
      ]) {
        await guest.sendEncryptedFrame(
          Uint8List.fromList(utf8.encode(message)),
        );

        final frame = await hostFrames.next.timeout(
          const Duration(seconds: 5),
        );
        hostReceivedFrames.add(frame);
        expect(frame.payloadAsText, message);
      }

      for (final message in const [
        'host reply 1',
        'host reply 2',
        'host reply 3',
        'host reply 4',
      ]) {
        await host.sendEncryptedFrame(
          Uint8List.fromList(utf8.encode(message)),
        );

        final frame = await guestFrames.next.timeout(
          const Duration(seconds: 5),
        );
        guestReceivedFrames.add(frame);
        expect(frame.payloadAsText, message);
      }

      expect(hostReceivedFrames, hasLength(4));
      expect(guestReceivedFrames, hasLength(4));
    } finally {
      await host?.close();
      await guest?.close();

      for (final frame in hostReceivedFrames) {
        expect(
          frame.payload.every((byte) => byte == 0),
          isTrue,
          reason: 'Jeder Host-Frame muss beim Session-Ende gelöscht werden.',
        );
      }

      for (final frame in guestReceivedFrames) {
        expect(
          frame.payload.every((byte) => byte == 0),
          isTrue,
          reason: 'Jeder Guest-Frame muss beim Session-Ende gelöscht werden.',
        );
      }

      hostSession?.dispose();
      guestSession?.dispose();
      hostEndpoint?.dispose();
      guestEndpoint?.dispose();
      await relay.close();
    }
  });

  test('Handshake fails immediately when relay disconnects both peers',
      () async {
    final relay = await _LoopbackRelay.start();
    EncryptedRelaySession? host;
    EncryptedRelaySession? guest;
    SignalEndpoint? hostEndpoint;
    SignalEndpoint? guestEndpoint;
    EphemeralChannelSession? hostSession;
    EphemeralChannelSession? guestSession;

    try {
      hostEndpoint = SignalProtocol.create(
        base64Encode(List<int>.generate(32, (i) => (i + 0x31) & 0xFF)),
      );
      guestEndpoint = SignalProtocol.create(
        base64Encode(List<int>.generate(32, (i) => (i + 0x42) & 0xFF)),
      );

      hostEndpoint.pinPeerIdentity(guestEndpoint.identity);
      guestEndpoint.pinPeerIdentity(hostEndpoint.identity);

      final hostRelay = RelayClient(
        baseUrl: 'http://127.0.0.1:${relay.port}',
      );
      final guestIdentityBefore = Uint8List.fromList(guestEndpoint.identity);
      hostSession = await hostRelay.createChannel(
        ttlSeconds: 45,
        identitySeed: base64Encode(
          List<int>.generate(32, (i) => (i + 0x31) & 0xFF),
        ),
        expectedPeerIdentity: guestEndpoint.identity,
      );

      expect(
        guestEndpoint.identity,
        orderedEquals(guestIdentityBefore),
        reason:
            'createChannel darf den fremden Identitätspuffer nicht verändern.',
      );
      guestIdentityBefore.fillRange(0, guestIdentityBefore.length, 0);

      final guestRelay = RelayClient(
        baseUrl: 'http://127.0.0.1:${relay.port}',
      );
      guestSession = guestRelay.joinFromInvite(
        hostSession.encodeInvitePayload(),
        identitySeed: base64Encode(
          List<int>.generate(32, (i) => (i + 0x42) & 0xFF),
        ),
        expectedPeerIdentity: hostEndpoint.identity,
      );

      host = await hostRelay.openEncryptedSession(hostSession);
      guest = await guestRelay.openEncryptedSession(guestSession);

      final stopwatch = Stopwatch()..start();

      final hostHandshake = host.establishHandshake(
        timeout: const Duration(seconds: 5),
      );
      final guestHandshake = guest.establishHandshake(
        timeout: const Duration(seconds: 5),
      );

      // Direkt nach dem Start schließen: Der Handshake darf noch nicht
      // durch die Relay-Gegenstelle bestätigt worden sein.
      await relay.closeConnections();

      await expectLater(
        Future.wait([hostHandshake, guestHandshake])
            .timeout(const Duration(seconds: 3)),
        throwsA(isA<StateError>()),
      );

      stopwatch.stop();
      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 2)),
        reason:
            'Der Handshake darf nicht erst bis zum 5-Sekunden-Timeout warten.',
      );
    } finally {
      await host?.close();
      await guest?.close();
      hostSession?.dispose();
      guestSession?.dispose();
      hostEndpoint?.dispose();
      guestEndpoint?.dispose();
      await relay.close();
    }
  });

  test('Invalid control frame closes an established session', () async {
    final relay = await _LoopbackRelay.start();
    EncryptedRelaySession? host;
    EncryptedRelaySession? guest;
    SignalEndpoint? hostEndpoint;
    SignalEndpoint? guestEndpoint;
    EphemeralChannelSession? hostSession;
    EphemeralChannelSession? guestSession;

    try {
      final hostSeed =
          base64Encode(List<int>.generate(32, (i) => (i + 0x51) & 0xFF));
      final guestSeed =
          base64Encode(List<int>.generate(32, (i) => (i + 0x62) & 0xFF));

      hostEndpoint = SignalProtocol.create(hostSeed);
      guestEndpoint = SignalProtocol.create(guestSeed);

      hostEndpoint.pinPeerIdentity(guestEndpoint.identity);
      guestEndpoint.pinPeerIdentity(hostEndpoint.identity);

      final hostRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      final guestIdentityBefore = Uint8List.fromList(guestEndpoint.identity);
      hostSession = await hostRelay.createChannel(
        ttlSeconds: 45,
        identitySeed: hostSeed,
        expectedPeerIdentity: guestEndpoint.identity,
      );

      expect(
        guestEndpoint.identity,
        orderedEquals(guestIdentityBefore),
        reason:
            'createChannel darf den fremden Identitätspuffer nicht verändern.',
      );
      guestIdentityBefore.fillRange(0, guestIdentityBefore.length, 0);

      final guestRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      guestSession = guestRelay.joinFromInvite(
        hostSession.encodeInvitePayload(),
        identitySeed: guestSeed,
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

      final hostClosed = Completer<void>();
      final subscription = host.incomingFrames.listen(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {},
        onDone: () {
          if (!hostClosed.isCompleted) hostClosed.complete();
        },
      );

      guest.ws!.add(Uint8List.fromList([
        0x53,
        0x53,
        0x48,
        0x4B,
        0x02,
        0x05,
        ...List<int>.filled(16, 0),
      ]));

      await hostClosed.future.timeout(const Duration(seconds: 3));

      expect(host.isReady, isFalse);
      expect(host.isSocketOpen, isFalse);

      await subscription.cancel();
    } finally {
      await host?.close();
      await guest?.close();
      hostSession?.dispose();
      guestSession?.dispose();
      hostEndpoint?.dispose();
      guestEndpoint?.dispose();
      await relay.close();
    }
  });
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

}
