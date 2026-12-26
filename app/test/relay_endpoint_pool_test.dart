import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/relay_endpoint_pool.dart';

void main() {
  group('RelayEndpointPool', () {
    test('normalizes and deduplicates origins preserving order', () {
      final pool = RelayEndpointPool(
        origins: [
          'https://relay-a.example.org/',
          'https://relay-a.example.org',
          'https://relay-b.example.org',
        ],
      );
      final now = DateTime.utc(2026, 12, 22, 16, 0);
      expect(
        pool.orderedCandidates(now),
        ['https://relay-a.example.org', 'https://relay-b.example.org'],
      );
    });

    test('rejects non-origin URLs or credentials', () {
      expect(
        () => RelayEndpointPool(origins: ['https://relay.example.org/ws']),
        throwsArgumentError,
      );
      expect(
        () =>
            RelayEndpointPool(origins: ['https://user:pass@relay.example.org']),
        throwsArgumentError,
      );
    });

    test('moves failed origin to cooldown and falls back to earliest expiry',
        () {
      final pool = RelayEndpointPool(
        origins: [
          'https://relay-a.example.org',
          'https://relay-b.example.org',
        ],
        baseCooldown: const Duration(seconds: 15),
        maxCooldown: const Duration(minutes: 5),
      );
      final t0 = DateTime.utc(2026, 12, 22, 16, 0);

      pool.recordFailure('https://relay-a.example.org', t0);
      expect(
        pool.orderedCandidates(t0.add(const Duration(seconds: 1))),
        ['https://relay-b.example.org', 'https://relay-a.example.org'],
      );

      pool.recordFailure(
          'https://relay-b.example.org', t0.add(const Duration(seconds: 2)));
      expect(
        pool.orderedCandidates(t0.add(const Duration(seconds: 3))),
        ['https://relay-a.example.org', 'https://relay-b.example.org'],
      );

      pool.recordSuccess('https://relay-a.example.org');
      expect(
        pool.orderedCandidates(t0.add(const Duration(seconds: 3))),
        ['https://relay-a.example.org', 'https://relay-b.example.org'],
      );
    });
  });
}
