import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/models/conversation_models.dart';
import 'package:shadowspeak_app/services/contact_store.dart';
import 'package:shadowspeak_app/services/group_store.dart';

void main() {
  group('GroupStore', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('shadowspeak_groups_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    GroupConversation sampleGroup() => GroupConversation(
          id: 'group-1',
          name: 'Testgruppe',
          memberContactIds: const ['contact-a', 'contact-b'],
          createdAtUnixSecs: 100,
          updatedAtUnixSecs: 120,
          mlsEpoch: 3,
          lifecycle: GroupLifecycle.awaitingMls,
        );

    test('bleibt gesperrt und lehnt Operationen vor dem Unlock ab', () async {
      final store = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );

      expect(store.isUnlocked, isFalse);
      expect(store.groups, isEmpty);
      expect(
        () => store.addOrUpdate(sampleGroup()),
        throwsA(isA<StateError>()),
      );
    });

    test('verweigert Unlock ohne PIN und erzeugt keine Klartextdatei',
        () async {
      final store = GroupStore(customDir: tempDir.path);

      await expectLater(
        store.unlockForRealMode(),
        throwsA(isA<StateError>()),
      );

      expect(
        File('${tempDir.path}/real_mode/groups.json').existsSync(),
        isFalse,
      );
      expect(
        File('${tempDir.path}/real_mode/groups.enc').existsSync(),
        isFalse,
      );
    });

    test('speichert verschlüsselt und stellt Gruppen wieder her', () async {
      final store = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await store.unlockForRealMode();
      await store.addOrUpdate(sampleGroup());

      final encrypted = File('${tempDir.path}/real_mode/groups.enc');
      final plaintext = File('${tempDir.path}/real_mode/groups.json');

      expect(await encrypted.exists(), isTrue);
      expect(await plaintext.exists(), isFalse);
      expect(
        String.fromCharCodes(await encrypted.readAsBytes()),
        isNot(contains('Testgruppe')),
      );

      final reopened = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await reopened.unlockForRealMode();

      expect(reopened.groups, hasLength(1));
      expect(reopened.groups.single.name, 'Testgruppe');
      expect(reopened.groups.single.memberContactIds, [
        'contact-a',
        'contact-b',
      ]);
      expect(reopened.groups.single.mlsEpoch, 3);
      expect(reopened.groups.single.lifecycle, GroupLifecycle.awaitingMls);
    });

    test('falscher PIN wird abgelehnt', () async {
      final store = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await store.unlockForRealMode();
      await store.addOrUpdate(sampleGroup());

      final wrongPin = GroupStore(
        customDir: tempDir.path,
        vaultPin: '87654321',
      );

      await expectLater(
        wrongPin.unlockForRealMode(),
        throwsA(isA<StateError>()),
      );
      expect(wrongPin.isUnlocked, isFalse);
      expect(wrongPin.groups, isEmpty);
    });

    test('Gruppen-AAD ist von Kontakt-AAD getrennt', () async {
      final store = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await store.unlockForRealMode();
      await store.addOrUpdate(sampleGroup());

      final bytes = await File(
        '${tempDir.path}/real_mode/groups.enc',
      ).readAsBytes();

      expect(
        () => VaultCrypto.decrypt(
          pin: '12345678',
          context: tempDir.path,
          aad: VaultCrypto.contactStoreAad,
          ciphertext: bytes,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('Lock entfernt Gruppen aus dem Arbeitsspeicher', () async {
      final store = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await store.unlockForRealMode();
      await store.addOrUpdate(sampleGroup());

      store.lock();

      expect(store.isUnlocked, isFalse);
      expect(store.groups, isEmpty);
      expect(
        () => store.findById('group-1'),
        throwsA(isA<StateError>()),
      );
    });

    test('aktualisiert und entfernt Gruppen anhand ihrer ID', () async {
      final store = GroupStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await store.unlockForRealMode();
      await store.addOrUpdate(sampleGroup());

      await store.addOrUpdate(
        sampleGroup().copyWith(name: 'Aktualisierte Gruppe'),
      );
      expect(store.groups, hasLength(1));
      expect(store.findById('group-1')?.name, 'Aktualisierte Gruppe');

      await store.remove('group-1');
      expect(store.groups, isEmpty);
    });
  });
}
