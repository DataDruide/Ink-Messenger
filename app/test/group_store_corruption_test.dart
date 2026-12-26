import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/models/conversation_models.dart';
import 'package:shadowspeak_app/services/group_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GroupStore – beschädigte Daten', () {
    late Directory temporaryDirectory;

    setUp(() async {
      temporaryDirectory = await Directory.systemTemp.createTemp(
        'shadowspeak_group_corruption_',
      );
    });

    tearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });

    test('verweigert manipulierte Gruppendaten und bleibt gesperrt', () async {
      const pin = '123456';

      final originalStore = GroupStore(
        customDir: temporaryDirectory.path,
        vaultPin: pin,
      );

      await originalStore.unlockForRealMode();

      await originalStore.addOrUpdate(
        GroupConversation(
          id: 'group-corruption-test',
          name: 'Testgruppe',
          memberContactIds: ['contact-a', 'contact-b'],
          createdAtUnixSecs: 100,
          updatedAtUnixSecs: 100,
        ),
      );

      originalStore.lock();

      final encryptedFile = File(
        '${temporaryDirectory.path}/real_mode/groups.enc',
      );

      expect(await encryptedFile.exists(), isTrue);

      final originalBytes = await encryptedFile.readAsBytes();
      expect(originalBytes.length, greaterThan(1));

      // Ein Byte der verschlüsselten Datei gezielt verändern.
      final manipulatedBytes = List<int>.from(originalBytes);
      manipulatedBytes[manipulatedBytes.length ~/ 2] ^= 0x01;
      await encryptedFile.writeAsBytes(manipulatedBytes, flush: true);

      final corruptedBytes = await encryptedFile.readAsBytes();

      final restoredStore = GroupStore(
        customDir: temporaryDirectory.path,
        vaultPin: pin,
      );

      await expectLater(
        restoredStore.unlockForRealMode(),
        throwsA(isA<StateError>()),
      );

      expect(restoredStore.isUnlocked, isFalse);
      expect(restoredStore.groups, isEmpty);

      // Ein fehlgeschlagener Ladevorgang darf die Datei
      // nicht stillschweigend überschreiben oder löschen.
      expect(await encryptedFile.exists(), isTrue);
      expect(await encryptedFile.readAsBytes(), corruptedBytes);
    });
  });
}
