import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef _ContactEncryptNative = Int32 Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  Uint32 plaintextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _ContactEncryptDart = int Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  int plaintextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _ContactDecryptNative = Int32 Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  Uint32 ciphertextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _ContactDecryptDart = int Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  int ciphertextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _IdentityPublicNative = Int32 Function(
  Pointer<Utf8> pin,
  Pointer<Utf8> context,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
);
typedef _IdentityPublicDart = int Function(
  Pointer<Utf8> pin,
  Pointer<Utf8> context,
  Pointer<Uint8> output,
  int outputCapacity,
);

typedef _IdentitySignNative = Int32 Function(
  Pointer<Utf8> pin,
  Pointer<Utf8> context,
  Pointer<Uint8> message,
  Uint32 messageLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
);
typedef _IdentitySignDart = int Function(
  Pointer<Utf8> pin,
  Pointer<Utf8> context,
  Pointer<Uint8> message,
  int messageLen,
  Pointer<Uint8> output,
  int outputCapacity,
);

typedef _IdentityVerifyNative = Int32 Function(
  Pointer<Uint8> publicKey,
  Uint32 publicKeyLen,
  Pointer<Uint8> signature,
  Uint32 signatureLen,
  Pointer<Uint8> message,
  Uint32 messageLen,
);
typedef _IdentityVerifyDart = int Function(
  Pointer<Uint8> publicKey,
  int publicKeyLen,
  Pointer<Uint8> signature,
  int signatureLen,
  Pointer<Uint8> message,
  int messageLen,
);

class _ContactCrypto {
  static DynamicLibrary? _library;
  static late final _ContactEncryptDart _encrypt;
  static late final _ContactDecryptDart _decrypt;
  static late final _IdentityPublicDart _identityPublic;
  static late final _IdentitySignDart _identitySign;
  static late final _IdentityVerifyDart _identityVerify;

  static void _open() {
    if (_library != null) return;
    DynamicLibrary? loaded;
    if (Platform.isAndroid) {
      for (final name in const [
        'libshadowspeak_core.so',
        'shadowspeak_core.so',
      ]) {
        try {
          loaded = DynamicLibrary.open(name);
          break;
        } catch (_) {}
      }
    } else if (Platform.isIOS) {
      for (final loader in <DynamicLibrary Function()>[
        () => DynamicLibrary.open('Runner.debug.dylib'),
        () => DynamicLibrary.executable(),
        () => DynamicLibrary.process(),
        () => DynamicLibrary.open('libshadowspeak_core.dylib'),
      ]) {
        try {
          final candidate = loader();
          candidate.lookupFunction<_ContactEncryptNative, _ContactEncryptDart>(
            'shadowspeak_relay_encrypt',
          );
          loaded = candidate;
          break;
        } catch (_) {}
      }
    } else {
      final candidates = <String>[
        p.normalize(p.join(
          Directory.current.path,
          '../target/debug/libshadowspeak_core.dylib',
        )),
        p.normalize(p.join(
          Directory.current.path,
          'target/debug/libshadowspeak_core.dylib',
        )),
        '/Users/marcelzimmermann/shadowspeak/target/debug/libshadowspeak_core.dylib',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          loaded = DynamicLibrary.open(path);
          break;
        }
      }
    }
    if (loaded == null) {
      throw StateError(
        'Native Verschlüsselungsbibliothek für ShadowSpeak nicht gefunden.',
      );
    }
    _encrypt =
        loaded.lookupFunction<_ContactEncryptNative, _ContactEncryptDart>(
      'shadowspeak_relay_encrypt',
    );
    _decrypt =
        loaded.lookupFunction<_ContactDecryptNative, _ContactDecryptDart>(
      'shadowspeak_relay_decrypt',
    );
    _identityPublic =
        loaded.lookupFunction<_IdentityPublicNative, _IdentityPublicDart>(
      'shadowspeak_identity_public',
    );
    _identitySign =
        loaded.lookupFunction<_IdentitySignNative, _IdentitySignDart>(
      'shadowspeak_identity_sign',
    );
    _identityVerify =
        loaded.lookupFunction<_IdentityVerifyNative, _IdentityVerifyDart>(
      'shadowspeak_identity_verify',
    );
    _library = loaded;
  }

  static Uint8List encrypt({
    required String pin,
    required String context,
    required Uint8List plaintext,
  }) {
    _open();
    return _transform(
      encrypt: true,
      pin: pin,
      context: context,
      input: plaintext,
    );
  }

  static Uint8List decrypt({
    required String pin,
    required String context,
    required Uint8List ciphertext,
  }) {
    _open();
    return _transform(
      encrypt: false,
      pin: pin,
      context: context,
      input: ciphertext,
    );
  }

  static Uint8List publicKey({
    required String pin,
    required String context,
  }) {
    _open();
    final pinPtr = pin.toNativeUtf8();
    final contextPtr = context.toNativeUtf8();
    final outputPtr = calloc<Uint8>(32);
    try {
      final ok = _identityPublic(
        pinPtr,
        contextPtr,
        outputPtr,
        32,
      );
      if (ok != 1) {
        throw StateError('Kontaktidentität konnte nicht erstellt werden.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(32));
    } finally {
      calloc.free(pinPtr);
      calloc.free(contextPtr);
      calloc.free(outputPtr);
    }
  }

  static Uint8List sign({
    required String pin,
    required String context,
    required Uint8List message,
  }) {
    _open();
    final pinPtr = pin.toNativeUtf8();
    final contextPtr = context.toNativeUtf8();
    final messagePtr = calloc<Uint8>(message.length);
    final outputPtr = calloc<Uint8>(64);
    try {
      for (var i = 0; i < message.length; i++) {
        messagePtr[i] = message[i];
      }
      final ok = _identitySign(
        pinPtr,
        contextPtr,
        messagePtr,
        message.length,
        outputPtr,
        64,
      );
      if (ok != 1) {
        throw StateError('Kontakt-Einladung konnte nicht signiert werden.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(64));
    } finally {
      calloc.free(pinPtr);
      calloc.free(contextPtr);
      calloc.free(messagePtr);
      calloc.free(outputPtr);
    }
  }

  static bool verify({
    required Uint8List publicKey,
    required Uint8List signature,
    required Uint8List message,
  }) {
    _open();
    if (publicKey.length != 32 || signature.length != 64) return false;
    final publicPtr = calloc<Uint8>(32);
    final signaturePtr = calloc<Uint8>(64);
    final messagePtr = calloc<Uint8>(message.length);
    try {
      for (var i = 0; i < 32; i++) {
        publicPtr[i] = publicKey[i];
      }
      for (var i = 0; i < 64; i++) {
        signaturePtr[i] = signature[i];
      }
      for (var i = 0; i < message.length; i++) {
        messagePtr[i] = message[i];
      }
      return _identityVerify(
            publicPtr,
            32,
            signaturePtr,
            64,
            messagePtr,
            message.length,
          ) ==
          1;
    } finally {
      calloc.free(publicPtr);
      calloc.free(signaturePtr);
      calloc.free(messagePtr);
    }
  }

  static Uint8List _transform({
    required bool encrypt,
    required String pin,
    required String context,
    required Uint8List input,
  }) {
    final secretPtr = pin.toNativeUtf8();
    final contextPtr = context.toNativeUtf8();
    const aad = 'shadowspeak-contact-store-v1';
    final aadPtr = aad.toNativeUtf8();
    final inputPtr = calloc<Uint8>(input.length);
    final outputCapacity = encrypt ? input.length + 28 : input.length;
    final outputPtr = calloc<Uint8>(outputCapacity);
    final outputLenPtr = calloc<Uint32>();
    try {
      for (var i = 0; i < input.length; i++) {
        inputPtr[i] = input[i];
      }
      final ok = encrypt
          ? _encrypt(
              secretPtr,
              contextPtr,
              aadPtr,
              inputPtr,
              input.length,
              outputPtr,
              outputCapacity,
              outputLenPtr,
            )
          : _decrypt(
              secretPtr,
              contextPtr,
              aadPtr,
              inputPtr,
              input.length,
              outputPtr,
              outputCapacity,
              outputLenPtr,
            );
      if (ok != 1) {
        throw StateError(
          encrypt
              ? 'Kontaktliste konnte nicht verschlüsselt werden.'
              : 'Kontaktliste konnte nicht authentifiziert werden.',
        );
      }
      return Uint8List.fromList(
        outputPtr.asTypedList(outputLenPtr.value),
      );
    } finally {
      calloc.free(secretPtr);
      calloc.free(contextPtr);
      calloc.free(aadPtr);
      calloc.free(inputPtr);
      calloc.free(outputPtr);
      calloc.free(outputLenPtr);
    }
  }
}

class ContactInvite {
  final String contactId;
  final String alias;
  final String fingerprint;
  final String? channelInvitePayload;
  final String? identityPublicKey;
  final String? identitySignature;

  const ContactInvite({
    required this.contactId,
    required this.alias,
    required this.fingerprint,
    this.channelInvitePayload,
    this.identityPublicKey,
    this.identitySignature,
  });

  String encodeJson() {
    return jsonEncode({
      'v': 1,
      'type': 'shadowspeak_contact_invite',
      'contact_id': contactId,
      'alias': alias,
      'fingerprint': fingerprint,
      if (channelInvitePayload != null && channelInvitePayload!.isNotEmpty)
        'channel_invite': channelInvitePayload,
      if (identityPublicKey != null && identityPublicKey!.isNotEmpty)
        'identity_public_key': identityPublicKey,
      if (identitySignature != null && identitySignature!.isNotEmpty)
        'identity_signature': identitySignature,
    });
  }

  static ContactInvite decodeJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Kontakt-Invite darf nicht leer sein.');
    }
    final dynamic decodedValue = jsonDecode(trimmed);
    final decoded = decodedValue;
    if (decoded is! Map) {
      throw const FormatException('Ungültiges Kontakt-Invite-Format.');
    }
    if (decoded['v'] != 1 || decoded['type'] != 'shadowspeak_contact_invite') {
      throw const FormatException(
        'Unbekannte oder ungültige Kontakt-Invite-Version.',
      );
    }
    final contactId = (decoded['contact_id'] is String
        ? (decoded['contact_id'] as String).trim()
        : '');
    final alias =
        (decoded['alias'] is String ? (decoded['alias'] as String).trim() : '');
    final fingerprint = (decoded['fingerprint'] is String
        ? (decoded['fingerprint'] as String).trim().toUpperCase()
        : '');
    final channelInvite = decoded['channel_invite'] is String
        ? (decoded['channel_invite'] as String).trim()
        : null;
    final identityPublicKey = decoded['identity_public_key'] is String
        ? (decoded['identity_public_key'] as String).trim().toUpperCase()
        : null;
    final identitySignature = decoded['identity_signature'] is String
        ? (decoded['identity_signature'] as String).trim().toUpperCase()
        : null;

    if (contactId.isEmpty || alias.isEmpty || fingerprint.isEmpty) {
      throw const FormatException(
        'Kontakt-Invite benötigt contact_id, alias und fingerprint.',
      );
    }
    if (!RegExp(r'^[A-Fa-f0-9]{16,64}$').hasMatch(fingerprint)) {
      throw const FormatException(
        'Fingerprint muss 16 bis 64 hexadezimale Zeichen enthalten.',
      );
    }
    if (identityPublicKey == null ||
        !RegExp(r'^[A-Fa-f0-9]{64}$').hasMatch(identityPublicKey) ||
        identitySignature == null ||
        !RegExp(r'^[A-Fa-f0-9]{128}$').hasMatch(identitySignature)) {
      throw const FormatException(
        'Kontakt-Invite benötigt eine gültige kryptografische Identität.',
      );
    }

    final publicKeyBytes = _hexToBytes(identityPublicKey);
    final signatureBytes = _hexToBytes(identitySignature);
    final message = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'v': 1,
          'type': 'shadowspeak_contact_invite',
          'contact_id': contactId,
          'alias': alias,
          'fingerprint': fingerprint,
          if (channelInvite != null && channelInvite.isNotEmpty)
            'channel_invite': channelInvite,
        }),
      ),
    );
    if (!_ContactCrypto.verify(
      publicKey: Uint8List.fromList(publicKeyBytes),
      signature: Uint8List.fromList(signatureBytes),
      message: message,
    )) {
      throw const FormatException(
        'Kryptografische Einladungssignatur ist ungültig.',
      );
    }

    return ContactInvite(
      contactId: contactId,
      alias: alias,
      fingerprint: fingerprint,
      channelInvitePayload: (channelInvite != null && channelInvite.isNotEmpty)
          ? channelInvite
          : null,
      identityPublicKey: identityPublicKey,
      identitySignature: identitySignature,
    );
  }
}

List<int> _hexToBytes(String hex) {
  final result = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    result.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return result;
}

String _bytesToHex(Uint8List bytes) {
  return bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
}

class VaultContact {
  final String id;
  final String alias;
  final String fingerprint;
  final bool verified;
  final String? lastChannelInvite;
  final int updatedAtUnixSecs;

  const VaultContact({
    required this.id,
    required this.alias,
    required this.fingerprint,
    required this.verified,
    this.lastChannelInvite,
    required this.updatedAtUnixSecs,
  });

  String get safetyCode {
    final clean =
        fingerprint.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (clean.isEmpty) return '0000-0000-0000';
    final padded = clean.padRight(12, '0').substring(0, 12);
    return '${padded.substring(0, 4)}-${padded.substring(4, 8)}-${padded.substring(8, 12)}';
  }

  VaultContact copyWith({
    String? alias,
    String? fingerprint,
    bool? verified,
    String? lastChannelInvite,
    bool clearChannelInvite = false,
    int? updatedAtUnixSecs,
  }) {
    return VaultContact(
      id: id,
      alias: alias ?? this.alias,
      fingerprint: fingerprint ?? this.fingerprint,
      verified: verified ?? this.verified,
      lastChannelInvite: clearChannelInvite
          ? null
          : (lastChannelInvite ?? this.lastChannelInvite),
      updatedAtUnixSecs: updatedAtUnixSecs ?? this.updatedAtUnixSecs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'alias': alias,
        'fingerprint': fingerprint,
        'verified': verified,
        'last_channel_invite': lastChannelInvite,
        'updated_at_unix_secs': updatedAtUnixSecs,
      };

  static VaultContact fromJson(Map<String, dynamic> map) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return VaultContact(
      id: (map['id'] as String?) ?? '',
      alias: (map['alias'] as String?) ?? 'Unbenannt',
      fingerprint: ((map['fingerprint'] as String?) ?? '').toUpperCase(),
      verified: (map['verified'] as bool?) ?? false,
      lastChannelInvite: map['last_channel_invite'] as String?,
      updatedAtUnixSecs: (map['updated_at_unix_secs'] as num?)?.toInt() ?? now,
    );
  }
}

/// Verwaltet Kontakte ausschließlich für den entsperrten Real-Vault.
/// Bleibt gesperrt, solange `unlockForRealMode()` nicht aufgerufen wurde,
/// sodass im Decoy-Modus keinerlei Real-Kontakte geladen oder angezeigt werden.
class ContactStore {
  final String? customDir;
  final String? vaultPin;
  String? identitySeed;
  bool _realModeUnlocked = false;
  String _localFingerprint = '';
  List<VaultContact> _contacts = [];

  ContactStore({this.customDir, this.vaultPin, this.identitySeed});

  bool get isRealModeUnlocked => _realModeUnlocked;
  String get localFingerprint => _localFingerprint;
  List<VaultContact> get contacts =>
      _realModeUnlocked ? List.unmodifiable(_contacts) : const [];

  static String _randomHex(int bytesLen) {
    final rng = Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < bytesLen; i++) {
      buf.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString().toUpperCase();
  }

  Future<File> _realContactsFile() async {
    final baseDir = customDir ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          'shadowspeak_vault',
        );
    final realDir = Directory(p.join(baseDir, 'real_mode'));
    if (!realDir.existsSync()) {
      realDir.createSync(recursive: true);
    }
    return File(p.join(realDir.path, 'contacts.json'));
  }

  Future<File> _encryptedContactsFile() async {
    final plainFile = await _realContactsFile();
    return File(p.join(plainFile.parent.path, 'contacts.enc'));
  }

  String get _cryptoContext {
    return customDir ?? 'shadowspeak-default-vault';
  }

  void setIdentitySeed(String? seed) {
    if (!_realModeUnlocked) return;
    identitySeed = seed?.trim().isNotEmpty == true ? seed : null;
  }

  Future<void> unlockForRealMode() async {
    if (vaultPin != null) {
      final file = await _encryptedContactsFile();
      if (file.existsSync()) {
        try {
          final encrypted = await file.readAsBytes();
          final plain = _ContactCrypto.decrypt(
            pin: vaultPin!,
            context: _cryptoContext,
            ciphertext: Uint8List.fromList(encrypted),
          );
          final decoded = jsonDecode(utf8.decode(plain));
          if (decoded is Map<String, dynamic>) {
            _localFingerprint =
                ((decoded['local_fingerprint'] as String?) ?? '')
                    .trim()
                    .toUpperCase();
            final list = decoded['contacts'];
            if (list is List) {
              _contacts = list
                  .whereType<Map<String, dynamic>>()
                  .map(VaultContact.fromJson)
                  .where((c) => c.id.isNotEmpty)
                  .toList();
            }
          }
        } catch (_) {
          throw StateError(
            'Kontaktliste konnte mit diesem Real-Vault-PIN nicht geöffnet werden.',
          );
        }
      }
    } else {
      final file = await _realContactsFile();
      if (file.existsSync()) {
        try {
          final raw = await file.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            _localFingerprint =
                ((decoded['local_fingerprint'] as String?) ?? '')
                    .trim()
                    .toUpperCase();
            final list = decoded['contacts'];
            if (list is List) {
              _contacts = list
                  .whereType<Map<String, dynamic>>()
                  .map(VaultContact.fromJson)
                  .where((c) => c.id.isNotEmpty)
                  .toList();
            }
          }
        } catch (_) {
          _contacts = [];
        }
      }
    }

    if (_localFingerprint.isEmpty) {
      _localFingerprint = _randomHex(16);
      await _persistIfUnlocked();
    }
    _realModeUnlocked = true;
  }

  void lock() {
    _realModeUnlocked = false;
    _contacts = [];
    _localFingerprint = '';
  }

  Future<void> _persistIfUnlocked() async {
    final payload = jsonEncode({
      'v': 1,
      'local_fingerprint': _localFingerprint,
      'contacts': _contacts.map((c) => c.toJson()).toList(),
    });
    if (vaultPin != null) {
      final encrypted = _ContactCrypto.encrypt(
        pin: vaultPin!,
        context: _cryptoContext,
        plaintext: Uint8List.fromList(utf8.encode(payload)),
      );
      final file = await _encryptedContactsFile();
      await file.writeAsBytes(encrypted, flush: true);
      final plainFile = await _realContactsFile();
      if (plainFile.existsSync()) {
        await plainFile.delete();
      }
    } else {
      final file = await _realContactsFile();
      await file.writeAsString(payload, flush: true);
    }
  }

  ContactInvite buildLocalInvite({
    required String alias,
    String? activeChannelInvite,
  }) {
    if (!_realModeUnlocked) {
      throw StateError(
        'Kontakte sind im gesperrten oder Decoy-Zustand nicht verfügbar.',
      );
    }
    final cleanAlias = alias.trim().isEmpty ? 'ShadowPeer' : alias.trim();
    final fp = _localFingerprint.isEmpty ? _randomHex(16) : _localFingerprint;
    final identityPin = identitySeed ?? vaultPin ?? fp;
    final publicKey = _ContactCrypto.publicKey(
      pin: identityPin,
      context: _cryptoContext,
    );
    final fingerprint = _bytesToHex(publicKey);
    _localFingerprint = fingerprint;
    final contactId = 'peer-${_randomHex(6).toLowerCase()}';
    final corePayload = jsonEncode({
      'v': 1,
      'type': 'shadowspeak_contact_invite',
      'contact_id': contactId,
      'alias': cleanAlias,
      'fingerprint': fingerprint,
      if (activeChannelInvite != null && activeChannelInvite.isNotEmpty)
        'channel_invite': activeChannelInvite,
    });
    final signature = _ContactCrypto.sign(
      pin: identityPin,
      context: _cryptoContext,
      message: Uint8List.fromList(utf8.encode(corePayload)),
    );
    return ContactInvite(
      contactId: contactId,
      alias: cleanAlias,
      fingerprint: fingerprint,
      channelInvitePayload: activeChannelInvite,
      identityPublicKey: fingerprint,
      identitySignature: _bytesToHex(signature),
    );
  }

  Future<VaultContact> addOrUpdateFromInvite(
    ContactInvite invite, {
    String? customAlias,
    bool markVerified = false,
  }) async {
    if (!_realModeUnlocked) {
      throw StateError(
          'Kontakte sind im gesperrten oder Decoy-Zustand nicht verfügbar.');
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final effectiveAlias =
        (customAlias != null && customAlias.trim().isNotEmpty)
            ? customAlias.trim()
            : invite.alias;

    final existingIdx = _contacts.indexWhere(
      (c) => c.id == invite.contactId || c.fingerprint == invite.fingerprint,
    );

    late VaultContact saved;
    if (existingIdx >= 0) {
      final current = _contacts[existingIdx];
      saved = current.copyWith(
        alias: effectiveAlias,
        fingerprint: invite.fingerprint,
        verified: current.verified || markVerified,
        lastChannelInvite:
            invite.channelInvitePayload ?? current.lastChannelInvite,
        updatedAtUnixSecs: now,
      );
      _contacts[existingIdx] = saved;
    } else {
      saved = VaultContact(
        id: invite.contactId,
        alias: effectiveAlias,
        fingerprint: invite.fingerprint,
        verified: markVerified,
        lastChannelInvite: invite.channelInvitePayload,
        updatedAtUnixSecs: now,
      );
      _contacts.insert(0, saved);
    }

    await _persistIfUnlocked();
    return saved;
  }

  Future<void> setVerified(String contactId, bool verified) async {
    if (!_realModeUnlocked) return;
    final idx = _contacts.indexWhere((c) => c.id == contactId);
    if (idx < 0) return;
    _contacts[idx] = _contacts[idx].copyWith(
      verified: verified,
      updatedAtUnixSecs: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    await _persistIfUnlocked();
  }

  Future<void> attachChannelInvite(
      String contactId, String? invitePayload) async {
    if (!_realModeUnlocked) return;
    final idx = _contacts.indexWhere((c) => c.id == contactId);
    if (idx < 0) return;
    _contacts[idx] = _contacts[idx].copyWith(
      lastChannelInvite: invitePayload,
      clearChannelInvite: invitePayload == null || invitePayload.isEmpty,
      updatedAtUnixSecs: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    await _persistIfUnlocked();
  }

  Future<void> removeContact(String contactId) async {
    if (!_realModeUnlocked) return;
    _contacts.removeWhere((c) => c.id == contactId);
    await _persistIfUnlocked();
  }
}
