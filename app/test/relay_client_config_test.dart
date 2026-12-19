import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/relay_client.dart';

void main() {
  test('normalizes an explicitly configured relay origin', () {
    final client = RelayClient(baseUrl: 'https://relay.example.org/');

    expect(client.baseUrl, 'https://relay.example.org');
  });

  test('rejects relay URLs with credentials, paths, or unsupported schemes',
      () {
    for (final url in [
      'https://user:password@relay.example.org',
      'https://relay.example.org/relay',
      'https://relay.example.org?token=value',
      'ws://relay.example.org',
    ]) {
      expect(() => RelayClient(baseUrl: url), throwsArgumentError);
    }
  });
}
