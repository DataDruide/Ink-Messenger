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
