import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/relay_client.dart';

void main() {
  group('RelayClient.inviteRelayOrigin', () {
    String inviteV4(String origin) => '{"v":4,"relay_origin":"$origin"}';

    test('akzeptiert HTTPS-Relay und normalisiert den Ursprung', () {
      expect(
        RelayClient.inviteRelayOrigin(
          inviteV4('https://relay.example.org/'),
          baseUrl: 'https://fallback.example.org',
        ),
        'https://relay.example.org',
      );
    });

    test('verwendet bei Invite v3 die konfigurierte Relay-URL', () {
      expect(
        RelayClient.inviteRelayOrigin(
          '{"v":3}',
          baseUrl: 'https://relay.example.org/',
        ),
        'https://relay.example.org',
      );
    });

    test('weist externe HTTP-Relays auch im Debug-Modus zurück', () {
      expect(
        () => RelayClient.inviteRelayOrigin(
          inviteV4('http://relay.example.org'),
          baseUrl: 'https://fallback.example.org',
        ),
        throwsFormatException,
      );
    });

    test('akzeptiert lokales HTTP im Debug-Modus', () {
      expect(
        RelayClient.inviteRelayOrigin(
          inviteV4('http://127.0.0.1:8080'),
          baseUrl: 'https://fallback.example.org',
        ),
        'http://127.0.0.1:8080',
      );
    });

    test('weist URLs mit Zugangsdaten, Pfad oder Query zurück', () {
      for (final origin in [
        'https://user:pass@relay.example.org',
        'https://relay.example.org/path',
        'https://relay.example.org?next=other',
        'https://relay.example.org#fragment',
      ]) {
        expect(
          () => RelayClient.inviteRelayOrigin(
            inviteV4(origin),
            baseUrl: 'https://fallback.example.org',
          ),
          throwsFormatException,
          reason: origin,
        );
      }
    });

    test('weist unbekannte Invite-Versionen zurück', () {
      expect(
        () => RelayClient.inviteRelayOrigin(
          '{"v":99}',
          baseUrl: 'https://relay.example.org',
        ),
        throwsFormatException,
      );
    });
  });
}
