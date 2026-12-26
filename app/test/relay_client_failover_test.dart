import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shadowspeak_app/services/relay_client.dart';
import 'package:shadowspeak_app/services/relay_endpoint_pool.dart';

Uint8List _dummyIdentity() => Uint8List.fromList(
    [0x02, ...List<int>.generate(32, (i) => (i + 1) & 0xff)]);

void main() {
  group('RelayClient.createChannel failover', () {
    test('fails over from 503 on primary to 201 on fallback', () async {
      final seenHosts = <String>[];
      final mockClient = MockClient((request) async {
        seenHosts.add(request.url.host);
        if (request.url.host == 'relay-a.example.org') {
          return http.Response('unavailable', 503);
        }
        return http.Response(
          jsonEncode({
            'channel_id': 'chan-test-1',
            'join_secret': 'secret_token_123456',
            'ttl_seconds': 900,
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final pool = RelayEndpointPool(
        origins: [
          'https://relay-a.example.org',
          'https://relay-b.example.org',
        ],
      );
      final client = RelayClient(
        baseUrl: 'https://relay-a.example.org',
        endpointPool: pool,
        httpClient: mockClient,
      );

      try {
        final session = await client.createChannel(
          identitySeed: 'seed-a',
          expectedPeerIdentity: _dummyIdentity(),
        );
        expect(session.channelId, 'chan-test-1');
        expect(session.relayOrigin, 'https://relay-b.example.org');
        expect(session.wsUri.scheme, 'wss');
        expect(session.wsUri.host, 'relay-b.example.org');

        final invite = jsonDecode(session.encodeInvitePayload());
        expect(invite['v'], 4);
        expect(invite['relay_origin'], 'https://relay-b.example.org');

        expect(seenHosts, ['relay-a.example.org', 'relay-b.example.org']);
      } on Object catch (e) {
        // Auf Hosts ohne natives FFI-Symbol schlägt SignalProtocol.create vor HTTP ab;
        // falls das passiert, zumindest den MockClient-Pfad nicht falsch annehmen.
        if (e.toString().contains('SignalProtocol') ||
            e.toString().contains('Failed to lookup symbol') ||
            e
                .toString()
                .contains('Signal-Sitzung konnte nicht initialisiert werden')) {
          markTestSkipped('Native FFI library not loaded in VM unit test');
        } else {
          rethrow;
        }
      } finally {
        mockClient.close();
      }
    });

    test('fails over on TimeoutException to secondary endpoint', () async {
      final seenHosts = <String>[];
      final mockClient = MockClient((request) async {
        seenHosts.add(request.url.host);
        if (request.url.host == 'relay-a.example.org') {
          throw TimeoutException('timed out');
        }
        return http.Response(
          jsonEncode({
            'channel_id': 'chan-test-2',
            'join_secret': 'secret_token_123456',
            'ttl_seconds': 900,
          }),
          201,
        );
      });

      final pool = RelayEndpointPool(
        origins: [
          'https://relay-a.example.org',
          'https://relay-b.example.org',
        ],
      );
      final client = RelayClient(
        baseUrl: 'https://relay-a.example.org',
        endpointPool: pool,
        httpClient: mockClient,
      );

      try {
        final session = await client.createChannel(
          identitySeed: 'seed-b',
          expectedPeerIdentity: _dummyIdentity(),
        );
        expect(session.channelId, 'chan-test-2');
        expect(session.relayOrigin, 'https://relay-b.example.org');
        expect(session.wsUri.scheme, 'wss');
        expect(session.wsUri.host, 'relay-b.example.org');

        final invite = jsonDecode(session.encodeInvitePayload());
        expect(invite['v'], 4);
        expect(invite['relay_origin'], 'https://relay-b.example.org');

        expect(seenHosts, ['relay-a.example.org', 'relay-b.example.org']);
      } on Object catch (e) {
        if (e.toString().contains('SignalProtocol') ||
            e.toString().contains('Failed to lookup symbol') ||
            e
                .toString()
                .contains('Signal-Sitzung konnte nicht initialisiert werden')) {
          markTestSkipped('Native FFI library not loaded in VM unit test');
        } else {
          rethrow;
        }
      } finally {
        mockClient.close();
      }
    });

    test('does not fail over on 401 client error', () async {
      final seenHosts = <String>[];
      final mockClient = MockClient((request) async {
        seenHosts.add(request.url.host);
        return http.Response('unauthorized', 401);
      });

      final pool = RelayEndpointPool(
        origins: [
          'https://relay-a.example.org',
          'https://relay-b.example.org',
        ],
      );
      final client = RelayClient(
        baseUrl: 'https://relay-a.example.org',
        endpointPool: pool,
        httpClient: mockClient,
      );

      try {
        await expectLater(
          () => client.createChannel(
            identitySeed: 'seed-c',
            expectedPeerIdentity: _dummyIdentity(),
          ),
          throwsException,
        );
        expect(seenHosts, ['relay-a.example.org']);
      } on Object catch (e) {
        if (e.toString().contains('SignalProtocol') ||
            e.toString().contains('Failed to lookup symbol') ||
            e
                .toString()
                .contains('Signal-Sitzung konnte nicht initialisiert werden')) {
          markTestSkipped('Native FFI library not loaded in VM unit test');
        } else {
          rethrow;
        }
      } finally {
        mockClient.close();
      }
    });
  });
}
