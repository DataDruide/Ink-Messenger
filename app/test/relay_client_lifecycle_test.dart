import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shadowspeak_app/services/relay_client.dart';

void main() {
  group('RelayClient session lifecycle', () {
    test('forgetSession ist bei unbekannter channelId no-op', () {
      final client = RelayClient(baseUrl: 'https://relay.example.org');
      expect(() => client.forgetSession('missing-id'), returnsNormally);
    });

    test('closeChannel ohne Session wirft StateError', () async {
      final client = RelayClient(baseUrl: 'https://relay.example.org');
      expect(
        () => client.closeChannel('ch-unknown'),
        throwsStateError,
      );
    });

    test('closeChannel bei fehlender Session wirft auch mit MockClient StateError', () async {
      final failingClient = MockClient((_) async => http.Response('', 500));
      final failingRelay = RelayClient(
        baseUrl: 'https://relay.example.org',
        httpClient: failingClient,
      );
      expect(
        () => failingRelay.closeChannel('ch-err'),
        throwsStateError,
      );
    });
  });
}
