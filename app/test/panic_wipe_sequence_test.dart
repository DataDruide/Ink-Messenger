import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/panic_wipe_sequence.dart';

Future<void> _runSequence(
  List<String> events, {
  String? failAt,
}) {
  Future<void> step(String name) async {
    events.add(name);
    if (failAt == name) {
      throw StateError('$name failed');
    }
  }

  return runPanicWipeSequence(
    invalidateSessions: () => step('invalidate'),
    cryptoShred: () => step('shred'),
    removeVaultFile: () => step('remove'),
    deleteIdentitySeed: () => step('identity'),
    deleteScreenSaverVerifier: () => step('screensaver'),
    deleteBackendSecureStorage: () => step('backend'),
    deleteProfileAlias: () => step('alias'),
  );
}

void main() {
  group('runPanicWipeSequence', () {
    test('führt alle Schritte in der vorgesehenen Reihenfolge aus', () async {
      final events = <String>[];

      await _runSequence(events);

      expect(events, <String>[
        'invalidate',
        'shred',
        'remove',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('überspringt Shred und Remove bei fehlgeschlagener Invalidierung',
        () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'invalidate'),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>[
        'invalidate',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('überspringt Remove bei fehlgeschlagenem Crypto-Shred', () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'shred'),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>[
        'invalidate',
        'shred',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('versucht alle Begleitlöschungen trotz eines Fehlers', () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'identity'),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>[
        'invalidate',
        'shred',
        'remove',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('führt Begleitlöschungen auch nach fehlgeschlagenem Remove aus',
        () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'remove'),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>[
        'invalidate',
        'shred',
        'remove',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });
  });
}
