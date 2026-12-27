import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shadowspeak_app/services/relay_client.dart';

EphemeralChannelSession _makeSession(String channelId, Uint8List key) {
  return EphemeralChannelSession(
    channelId: channelId,
    joinSecret: 'join-secret-$channelId',
    ttlSeconds: 60,
    wsUri: Uri.parse('wss://relay.example.org/ws'),
    relayOrigin: 'https://relay.example.org',
    sessionKey: key,
  );
}

void main() {
  group('RelayClient session lifecycle', () {
    test('forgetSession ist bei unbekannter channelId no-op', () {
      final client = RelayClient(baseUrl: 'https://relay.example.org');
      expect(() => client.forgetSession('missing-id'), returnsNormally);
    });

    test('forgetSession entfernt und zeroizt registrierte Session', () {
      final client = RelayClient(baseUrl: 'https://relay.example.org');
      final key = Uint8List.fromList([1, 2, 3, 4]);
      final session = _makeSession('ch-forget', key);
      client.registerSessionForTesting(session);

      client.forgetSession('ch-forget');

      expect(session.isZeroized, isTrue);
      expect(key, everyElement(0));
      expect(() => client.closeChannel('ch-forget'), throwsStateError);
    });

    test('closeChannel ohne Session wirft StateError', () async {
      final client = RelayClient(baseUrl: 'https://relay.example.org');
      expect(
        () => client.closeChannel('ch-unknown'),
        throwsStateError,
      );
    });

    test('closeChannel bei 204 und 404 zeroizt und entfernt Session', () async {
      final seenChannels = <String>[];
      final mockClient = MockClient((request) async {
        seenChannels.add(request.url.path);
        expect(request.method, 'POST');
        expect(request.headers['Content-Type'], 'application/json');
        if (request.url.path.endsWith('/ch-204/close')) {
          expect(request.headers['x-shadow-secret'], 'join-secret-ch-204');
          return http.Response('', 204);
        }
        if (request.url.path.endsWith('/ch-404/close')) {
          expect(request.headers['x-shadow-secret'], 'join-secret-ch-404');
          return http.Response('', 404);
        }
        return http.Response('', 500);
      });

      final relay = RelayClient(
        baseUrl: 'https://relay.example.org',
        httpClient: mockClient,
      );

      final key204 = Uint8List.fromList([9, 8, 7, 6]);
      final session204 = _makeSession('ch-204', key204);
      relay.registerSessionForTesting(session204);
      await relay.closeChannel('ch-204');
      expect(session204.isZeroized, isTrue);
      expect(key204, everyElement(0));
      expect(() => relay.closeChannel('ch-204'), throwsStateError);

      final key404 = Uint8List.fromList([5, 4, 3, 2]);
      final session404 = _makeSession('ch-404', key404);
      relay.registerSessionForTesting(session404);
      await relay.closeChannel('ch-404');
      expect(session404.isZeroized, isTrue);
      expect(key404, everyElement(0));
      expect(seenChannels, [
        '/channels/ch-204/close',
        '/channels/ch-404/close',
      ]);
    });

    test('closeChannel bei 500 wirft Exception und behält Session', () async {
      final mockClient = MockClient((_) async => http.Response('', 500));
      final relay = RelayClient(
        baseUrl: 'https://relay.example.org',
        httpClient: mockClient,
      );

      final key500 = Uint8List.fromList([11, 22, 33, 44]);
      final session500 = _makeSession('ch-500', key500);
      relay.registerSessionForTesting(session500);

      await expectLater(
        relay.closeChannel('ch-500'),
        throwsException,
      );
      expect(session500.isZeroized, isFalse);
      expect(key500, equals([11, 22, 33, 44]));
    });
  });
}
