import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';
import 'package:shadowspeak_app/services/vault_v3_data_store.dart';

/// Test-only crypto fake; keine produktive Kryptografie.
class FakeV3Crypto implements VaultV3DataAccess {
  int encryptCalls = 0;
  int activeEncryptions = 0;
  int maxConcurrentEncryptions = 0;

  Completer<void>? encryptStarted;
  Completer<void>? encryptGate;
  Completer<void>? decryptStarted;
  Completer<void>? decryptGate;

  Uint8List? lastEncryptedOutput;
  Uint8List? lastDecryptInput;
  Uint8List? lastDecryptedPlaintext;

  @override
  Future<Uint8List> encryptV3Data(
    VaultV3Session session,
    VaultV3DataDomain domain,
    Uint8List plaintext,
  ) async {
    encryptCalls++;
    activeEncryptions++;

    if (activeEncryptions > maxConcurrentEncryptions) {
      maxConcurrentEncryptions = activeEncryptions;
    }

    if (encryptStarted != null && !encryptStarted!.isCompleted) {
      encryptStarted!.complete();
    }

    if (encryptGate != null) {
      await encryptGate!.future;
    }

    activeEncryptions--;

    final output = Uint8List(plaintext.length + 28);
    output[0] = 0xE3;
    output[1] = domain.ffiValue;

    for (var i = 2; i < 12; i++) {
      output[i] = 0x5A;
    }

    for (var i = 0; i < plaintext.length; i++) {
      output[12 + i] = plaintext[i] ^ 0xA5;
    }

    for (var i = output.length - 16; i < output.length; i++) {
      output[i] = 0x7B;
    }

    lastEncryptedOutput = output;
    return output;
  }

  @override
  Future<Uint8List> decryptV3Data(
    VaultV3Session session,
    VaultV3DataDomain domain,
    Uint8List encrypted,
  ) async {
    lastDecryptInput = encrypted;

    if (decryptStarted != null && !decryptStarted!.isCompleted) {
      decryptStarted!.complete();
    }

    if (decryptGate != null) {
      await decryptGate!.future;
    }

    if (encrypted.length < 28 ||
        encrypted[0] != 0xE3 ||
        encrypted[1] != domain.ffiValue) {
      throw StateError('Ungültiger Test-Ciphertext oder falsche Domäne.');
    }

    for (var i = encrypted.length - 16; i < encrypted.length; i++) {
      if (encrypted[i] != 0x7B) {
        throw StateError('Ungültiger Test-Tag.');
      }
    }

    final plaintext = Uint8List(encrypted.length - 28);

    for (var i = 0; i < plaintext.length; i++) {
      plaintext[i] = encrypted[12 + i] ^ 0xA5;
    }

    lastDecryptedPlaintext = plaintext;
    return plaintext;
  }
}

/// In-Memory-Fake für den nativen Rust-Speicheradapter.
class FakeV3Storage implements VaultV3StorageAccess {
  final Map<VaultV3DataDomain, Uint8List> records = {};

  int writeCalls = 0;
  int deleteCalls = 0;
  String? lastBaseDirectory;

  @override
  Future<Uint8List?> readV3StoredData({
    required String baseDirectory,
    required VaultV3Session session,
    required VaultV3DataDomain domain,
  }) async {
    lastBaseDirectory = baseDirectory;
    final value = records[domain];
    return value == null ? null : Uint8List.fromList(value);
  }

  @override
  Future<void> writeV3StoredData({
    required String baseDirectory,
    required VaultV3Session session,
    required VaultV3DataDomain domain,
    required Uint8List encrypted,
  }) async {
    lastBaseDirectory = baseDirectory;
    writeCalls++;
    records[domain] = Uint8List.fromList(encrypted);
  }

  @override
  Future<void> deleteV3StoredData({
    required String baseDirectory,
    required VaultV3Session session,
    required VaultV3DataDomain domain,
  }) async {
    lastBaseDirectory = baseDirectory;
    deleteCalls++;
    records.remove(domain);
  }
}

void main() {
  late FakeV3Crypto crypto;
  late FakeV3Storage storage;
  late VaultV3Session session;
  late VaultV3DataStore store;

  setUp(() {
    crypto = FakeV3Crypto();
    storage = FakeV3Storage();

    session = VaultV3Session.forTesting(
      Uint8List.fromList(List<int>.generate(16, (i) => i + 1)),
    );

    store = VaultV3DataStore(
      vaultDirectory: '/test/epoka-v3',
      crypto: crypto,
      storage: storage,
    );

    store.unlock(session);
  });

  tearDown(() {
    store.lock();
  });

  group('VaultV3DataStore', () {
    test('write and read roundtrip stores only ciphertext', () async {
      final contacts = Uint8List.fromList('private contacts'.codeUnits);
      final groups = Uint8List.fromList('private groups'.codeUnits);

      await store.write(VaultV3DataDomain.contacts, contacts);
      await store.write(VaultV3DataDomain.groups, groups);

      final rawContacts = storage.records[VaultV3DataDomain.contacts]!;
      final rawGroups = storage.records[VaultV3DataDomain.groups]!;

      expect(
        String.fromCharCodes(rawContacts).contains('private contacts'),
        isFalse,
      );
      expect(
        String.fromCharCodes(rawGroups).contains('private groups'),
        isFalse,
      );

      final restoredContacts = await store.read(VaultV3DataDomain.contacts);
      final restoredGroups = await store.read(VaultV3DataDomain.groups);

      expect(restoredContacts, orderedEquals(contacts));
      expect(restoredGroups, orderedEquals(groups));

      restoredContacts!.fillRange(0, restoredContacts.length, 0);
      restoredGroups!.fillRange(0, restoredGroups.length, 0);

      expect(
        crypto.lastEncryptedOutput!.every((byte) => byte == 0),
        isTrue,
      );
      expect(
        crypto.lastDecryptInput!.every((byte) => byte == 0),
        isTrue,
      );
      expect(storage.lastBaseDirectory, '/test/epoka-v3');
    });

    test('missing record returns null', () async {
      expect(await store.read(VaultV3DataDomain.contacts), isNull);
    });

    test('delete removes only the selected domain', () async {
      final contacts = Uint8List.fromList([1, 2, 3]);
      final groups = Uint8List.fromList([4, 5, 6]);

      await store.write(VaultV3DataDomain.contacts, contacts);
      await store.write(VaultV3DataDomain.groups, groups);

      await store.delete(VaultV3DataDomain.contacts);

      expect(await store.read(VaultV3DataDomain.contacts), isNull);

      final remaining = await store.read(VaultV3DataDomain.groups);
      expect(remaining, orderedEquals(groups));
      remaining!.fillRange(0, remaining.length, 0);

      expect(storage.deleteCalls, 1);
    });

    test('locked store rejects read, write and delete', () async {
      store.lock();

      await expectLater(
        store.read(VaultV3DataDomain.contacts),
        throwsA(isA<StateError>()),
      );

      await expectLater(
        store.write(
          VaultV3DataDomain.contacts,
          Uint8List.fromList([1]),
        ),
        throwsA(isA<StateError>()),
      );

      await expectLater(
        store.delete(VaultV3DataDomain.contacts),
        throwsA(isA<StateError>()),
      );
    });

    test('write aborts when session is locked during encryption', () async {
      crypto.encryptStarted = Completer<void>();
      crypto.encryptGate = Completer<void>();

      final writesBefore = storage.writeCalls;

      final writeFuture = store.write(
        VaultV3DataDomain.contacts,
        Uint8List.fromList([10, 20, 30]),
      );

      await crypto.encryptStarted!.future;

      store.lock();
      crypto.encryptGate!.complete();

      await expectLater(
        writeFuture,
        throwsA(isA<StateError>()),
      );

      expect(
        crypto.lastEncryptedOutput!.every((byte) => byte == 0),
        isTrue,
      );
      expect(storage.writeCalls, writesBefore);
    });

    test('read aborts and zeroes plaintext when session is locked', () async {
      await store.write(
        VaultV3DataDomain.contacts,
        Uint8List.fromList([11, 22, 33]),
      );

      crypto.decryptStarted = Completer<void>();
      crypto.decryptGate = Completer<void>();

      final readFuture = store.read(VaultV3DataDomain.contacts);

      await crypto.decryptStarted!.future;

      store.lock();
      crypto.decryptGate!.complete();

      await expectLater(
        readFuture,
        throwsA(isA<StateError>()),
      );

      expect(crypto.lastDecryptedPlaintext, isNotNull);
      expect(
        crypto.lastDecryptedPlaintext!.every((byte) => byte == 0),
        isTrue,
      );
      expect(
        crypto.lastDecryptInput!.every((byte) => byte == 0),
        isTrue,
      );
    });

    test('rejects plaintext larger than 16 MiB before encryption', () async {
      final callsBefore = crypto.encryptCalls;
      final oversized = Uint8List(16 * 1024 * 1024 + 1);

      await expectLater(
        store.write(VaultV3DataDomain.contacts, oversized),
        throwsA(isA<ArgumentError>()),
      );

      expect(crypto.encryptCalls, callsBefore);
    });

    test('rejects truncated records returned by native storage', () async {
      storage.records[VaultV3DataDomain.contacts] =
          Uint8List.fromList([1, 2, 3]);

      await expectLater(
        store.read(VaultV3DataDomain.contacts),
        throwsA(isA<StateError>()),
      );
    });

    test('serializes concurrent writes to the same domain', () async {
      crypto.encryptStarted = Completer<void>();
      crypto.encryptGate = Completer<void>();

      final first = store.write(
        VaultV3DataDomain.contacts,
        Uint8List.fromList([1, 2, 3]),
      );

      await crypto.encryptStarted!.future;

      final second = store.write(
        VaultV3DataDomain.contacts,
        Uint8List.fromList([7, 8, 9]),
      );

      await Future<void>.delayed(Duration.zero);

      expect(crypto.encryptCalls, 1);
      expect(crypto.maxConcurrentEncryptions, 1);

      crypto.encryptGate!.complete();

      await Future.wait([first, second]);

      expect(crypto.encryptCalls, 2);
      expect(crypto.maxConcurrentEncryptions, 1);

      final result = await store.read(VaultV3DataDomain.contacts);
      expect(result, orderedEquals([7, 8, 9]));
      result!.fillRange(0, result.length, 0);
    });

    test('replacement writes publish the complete new record', () async {
      await store.write(
        VaultV3DataDomain.contacts,
        Uint8List.fromList([1, 2, 3]),
      );

      await store.write(
        VaultV3DataDomain.contacts,
        Uint8List.fromList([7, 8, 9]),
      );

      final result = await store.read(VaultV3DataDomain.contacts);
      expect(result, orderedEquals([7, 8, 9]));
      result!.fillRange(0, result.length, 0);
    });
  });
}
