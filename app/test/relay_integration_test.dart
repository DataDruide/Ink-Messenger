import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
      final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body) as Object;
      final ttl = decoded is Map && decoded['ttl_seconds'] is num
          ? (decoded['ttl_seconds'] as num).toInt().clamp(5, 3600)
          : 30;
      final channelId = 'chan-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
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
              peer.add(event);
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

  Future<void> close() async {
    await _requests.cancel();
    for (final peer in _peers.toList()) {
      await peer.close();
    }
    await _server.close(force: true);
  }
}

void main() {
  test('Two relay clients confirm the PQXDH handshake before chat', () async {
    final relay = await _LoopbackRelay.start();
    EncryptedRelaySession? host;
    EncryptedRelaySession? guest;
    SignalEndpoint? hostEndpoint;
    SignalEndpoint? guestEndpoint;
    EphemeralChannelSession? hostSession;
    EphemeralChannelSession? guestSession;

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
      hostSession = await hostRelay.createChannel(
        ttlSeconds: 45,
        identitySeed: base64Encode(List<int>.generate(32, (i) => (i + 0x11) & 0xFF)),
        expectedPeerIdentity: guestEndpoint.identity,
      );

      final guestRelay = RelayClient(baseUrl: 'http://127.0.0.1:${relay.port}');
      guestSession = guestRelay.joinFromInvite(
        hostSession.encodeInvitePayload(),
        identitySeed: base64Encode(List<int>.generate(32, (i) => (i + 0x22) & 0xFF)),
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

      final hostReceive = host.incomingFrames
          .where((frame) => frame.payloadAsText == 'guest message')
          .first
          .timeout(const Duration(seconds: 5));
      await guest.sendEncryptedFrame(Uint8List.fromList(utf8.encode('guest message')));
      expect((await hostReceive).payloadAsText, 'guest message');

      final guestReceive = guest.incomingFrames
          .where((frame) => frame.payloadAsText == 'host reply')
          .first
          .timeout(const Duration(seconds: 5));
      await host.sendEncryptedFrame(Uint8List.fromList(utf8.encode('host reply')));
      expect((await guestReceive).payloadAsText, 'host reply');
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
}
