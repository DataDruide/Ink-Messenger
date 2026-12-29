import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/panic_wipe_sequence.dart';

Future<void> _runSequence(
  List<String> events, {
  String? failAt,
  bool includeGuard = false,
}) {
  Future<void> step(String name) async {
    events.add(name);
    if (failAt == name) {
      throw StateError('$name failed');
    }
  }

  return runPanicWipeSequence(
    activatePanicGuard: includeGuard ? () => step('guard') : null,
    wipeVault: () => step('wipe'),
    deleteIdentitySeed: () => step('identity'),
    deleteScreenSaverVerifier: () => step('screensaver'),
    deleteBackendSecureStorage: () => step('backend'),
    deleteProfileAlias: () => step('alias'),
  );
}

void main() {
  group('runPanicWipeSequence', () {
    test('führt den nativen Wipe vor allen Begleitlöschungen aus', () async {
      final events = <String>[];

      await _runSequence(events);

      expect(events, <String>[
        'wipe',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('aktiviert zuerst den persistenten Panic-Guard', () async {
      final events = <String>[];

      await _runSequence(events, includeGuard: true);

      expect(events, <String>[
        'guard',
        'wipe',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('bricht bei fehlgeschlagenem Panic-Guard vor jeder Löschung ab',
        () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'guard', includeGuard: true),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>['guard']);
    });

    test('versucht alle Begleitlöschungen trotz fehlgeschlagenem Vault-Wipe',
        () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'wipe'),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>[
        'wipe',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });

    test('versucht alle Begleitlöschungen trotz eines Begleitfehlers',
        () async {
      final events = <String>[];

      await expectLater(
        _runSequence(events, failAt: 'identity'),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>[
        'wipe',
        'identity',
        'screensaver',
        'backend',
        'alias',
      ]);
    });
  });
}
