import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/contact_store.dart';

void main() {
  group('ContactStore & Safety-Code', () {
    late Directory tempDir;

    setUp(() async {
      tempDir =
          await Directory.systemTemp.createTemp('shadowspeak_contacts_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
        'Kontakte bleiben bis unlockForRealMode gesperrt und werden bei lock geleert',
        () async {
      final store = ContactStore(
        customDir: tempDir.path,
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      expect(store.isRealModeUnlocked, isFalse);
      expect(store.contacts, isEmpty);

      await store.unlockForRealMode();
      expect(store.isRealModeUnlocked, isTrue);
      final sampleInvite = ContactInvite.decodeJson(
        store.buildLocalInvite(alias: 'Alice').encodeJson(),
      );

      final saved = await store.addOrUpdateFromInvite(
        sampleInvite,
        markVerified: true,
      );
      expect(saved.alias, 'Alice');
      expect(saved.verified, isTrue);
      expect(saved.safetyCode, isNot('0000-0000-0000'));
      expect(store.contacts.length, 1);

      store.lock();
      expect(store.isRealModeUnlocked, isFalse);
      expect(store.contacts, isEmpty);
    });

    test('Kontakt-Invite transportiert optionalen Kanal-Invite sauber',
        () async {
      final store = ContactStore(
        customDir: tempDir.path,
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      await store.unlockForRealMode();

      const channelPayload =
          '{"v":1,"channel_id":"chan-1","join_secret":"sec-1","ttl_seconds":30}';
      final localInvite = store.buildLocalInvite(
        alias: 'Bob',
        activeChannelInvite: channelPayload,
      );
      final roundTrip = ContactInvite.decodeJson(localInvite.encodeJson());
      expect(roundTrip.alias, 'Bob');
      expect(roundTrip.channelInvitePayload, channelPayload);

      final contact = await store.addOrUpdateFromInvite(roundTrip);
      expect(contact.lastChannelInvite, channelPayload);
    });

    test('Lock löscht den Real-Fingerprint und sperrt neue Einladungen',
        () async {
      final store = ContactStore(
        customDir: tempDir.path,
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      await store.unlockForRealMode();
      expect(store.localFingerprint, isNotEmpty);

      store.lock();
      expect(store.localFingerprint, isEmpty);
      expect(
        () => store.buildLocalInvite(alias: 'Bob'),
        throwsA(isA<StateError>()),
      );

      await store.unlockForRealMode();
      expect(store.localFingerprint, isNotEmpty);
    });

    test('Ungültige Invite-Version wird abgelehnt', () async {
      expect(
        () => ContactInvite.decodeJson(
          '{"v":2,"type":"shadowspeak_contact_invite","contact_id":"peer-1","alias":"Alice","fingerprint":"AABB"}',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('Manipulierter Fingerprint im Invite wird abgelehnt', () async {
      final store = ContactStore(
        customDir: tempDir.path,
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      await store.unlockForRealMode();

      final invite = store.buildLocalInvite(alias: 'Alice');
      final payload = jsonDecode(invite.encodeJson()) as Map<String, dynamic>;
      payload['fingerprint'] = List.filled(64, 'A').join();

      expect(
        () => ContactInvite.decodeJson(jsonEncode(payload)),
        throwsA(isA<FormatException>()),
      );
    });

    test('Schlüsselwechsel setzt eine bestehende Verifizierung zurück',
        () async {
      final store = ContactStore(
        customDir: tempDir.path,
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      await store.unlockForRealMode();

      final original = ContactInvite.decodeJson(
        store.buildLocalInvite(alias: 'Alice').encodeJson(),
      );

      final first = await store.addOrUpdateFromInvite(
        original,
        markVerified: true,
      );
      expect(first.verified, isTrue);

      final changedIdentity = ContactInvite(
        contactId: original.contactId,
        alias: original.alias,
        fingerprint: List.filled(64, 'A').join(),
        signalIdentityKey: List.filled(66, 'B').join(),
        identityPublicKey: original.identityPublicKey,
        identitySignature: original.identitySignature,
      );

      final updated = await store.addOrUpdateFromInvite(changedIdentity);

      expect(updated.verified, isFalse);
      expect(updated.fingerprint, changedIdentity.fingerprint);
      expect(updated.signalIdentityKey, changedIdentity.signalIdentityKey);
      expect(store.contacts, hasLength(1));
    });

    test('Manuelle Kontakte werden niemals als verifiziert gespeichert',
        () async {
      final store = ContactStore(
        customDir: tempDir.path,
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      await store.unlockForRealMode();

      final manual = VaultContact(
        id: 'manual-test-1',
        alias: 'Manueller Kontakt',
        fingerprint: '123456789ABC',
        signalIdentityKey: List.filled(66, 'A').join(),
        verified: true,
        updatedAtUnixSecs: 1,
      );

      await store.addManualContact(manual);

      final saved = store.contacts.single;
      expect(saved.verified, isFalse);
      expect(saved.signalIdentityKey, isEmpty);
    });

    test('Vault-PIN verschlüsselt Kontaktdatei und unterbindet Klartext',
        () async {
      final store = ContactStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
        identitySeed: base64Encode(List<int>.generate(32, (i) => i + 1)),
      );
      await store.unlockForRealMode();
      final secureInvite = ContactInvite.decodeJson(
        store.buildLocalInvite(alias: 'Secure Alice').encodeJson(),
      );
      await store.addOrUpdateFromInvite(secureInvite);

      final realModeDir = Directory('${tempDir.path}/real_mode');
      final encrypted = File('${realModeDir.path}/contacts.enc');
      final plain = File('${realModeDir.path}/contacts.json');
      expect(encrypted.existsSync(), isTrue);
      expect(plain.existsSync(), isFalse);
      expect(
        String.fromCharCodes(await encrypted.readAsBytes()),
        isNot(contains('Secure Alice')),
      );

      final reopened = ContactStore(
        customDir: tempDir.path,
        vaultPin: '12345678',
      );
      await reopened.unlockForRealMode();
      expect(reopened.contacts.single.alias, 'Secure Alice');

      final wrongPin = ContactStore(
        customDir: tempDir.path,
        vaultPin: '87654321',
      );
      await expectLater(
        () => wrongPin.unlockForRealMode(),
        throwsA(isA<StateError>()),
      );
    });
  });
}
