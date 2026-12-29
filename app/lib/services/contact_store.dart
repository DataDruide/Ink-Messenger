import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shadowspeak_app/services/relay_client.dart';
import 'package:flutter/foundation.dart';
import 'ffi_zeroize.dart';

// ---------------------------------------------------------------------------
// Native Bindings
// ---------------------------------------------------------------------------

typedef _ContactEncryptNative = Int32 Function(
  Pointer<Utf8> pin,
  Pointer<Uint8> vaultSalt,
  Uint32 vaultSaltLen,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  Uint32 plaintextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _ContactEncryptDart = int Function(
  Pointer<Utf8> pin,
  Pointer<Uint8> vaultSalt,
  int vaultSaltLen,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  int plaintextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _ContactDecryptNative = Int32 Function(
  Pointer<Utf8> pin,
  Pointer<Uint8> vaultSalt,
  Uint32 vaultSaltLen,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  Uint32 ciphertextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _ContactDecryptDart = int Function(
  Pointer<Utf8> pin,
  Pointer<Uint8> vaultSalt,
  int vaultSaltLen,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  int ciphertextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _VaultGetSaltNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Uint8> output,
  Pointer<Uint32> outputLen,
);
typedef _VaultGetSaltDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Uint8> output,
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

// ---------------------------------------------------------------------------
// Native crypto façade
// ---------------------------------------------------------------------------

class VaultCrypto {
  static const int _publicKeyLen = 32;
  static const int _signatureLen = 64;
  static const int _maxPlaintextLen = 1 << 20; // 1 MiB hard ceiling
  static const int _encryptOverhead = 28; // nonce + tag
  static const String contactStoreAad = 'shadowspeak-contact-store-v1';
  static const String groupStoreAad = 'shadowspeak-group-store-v1';

  static DynamicLibrary? _library;
  static _ContactEncryptDart? _encrypt;
  static _ContactDecryptDart? _decrypt;
  static _VaultGetSaltDart? _vaultGetSalt;
  static Uint8List? _cachedVaultSalt;
  static String? _cachedVaultBaseDir;
  static const bool _allowTestVaultSaltFallback =
      bool.fromEnvironment('ALLOW_TEST_VAULT_SALT', defaultValue: false);

  static _IdentityPublicDart? _identityPublic;
  static _IdentitySignDart? _identitySign;
  static _IdentityVerifyDart? _identityVerify;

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
      final overrideLib = Platform.environment['EPOKA_FFI_LIB'];
      final candidates = <String>[
        if (overrideLib != null && overrideLib.trim().isNotEmpty)
          overrideLib.trim(),
        p.normalize(p.join(Directory.current.path,
            '../target/debug/deps/libshadowspeak_core.dylib')),
        p.normalize(p.join(Directory.current.path,
            '../target/debug/libshadowspeak_core.dylib')),
        p.normalize(p.join(Directory.current.path,
            '../target/release/deps/libshadowspeak_core.dylib')),
        p.normalize(p.join(Directory.current.path,
            '../target/release/libshadowspeak_core.dylib')),
        p.normalize(p.join(Directory.current.path,
            'target/debug/deps/libshadowspeak_core.dylib')),
        p.normalize(p.join(
            Directory.current.path, 'target/debug/libshadowspeak_core.dylib')),
        p.normalize(p.join(Directory.current.path,
            'target/release/libshadowspeak_core.dylib')),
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
        'Native Verschlüsselungsbibliothek für Epoka nicht gefunden.',
      );
    }

    _encrypt =
        loaded.lookupFunction<_ContactEncryptNative, _ContactEncryptDart>(
      'shadowspeak_contacts_encrypt',
    );
    _decrypt =
        loaded.lookupFunction<_ContactDecryptNative, _ContactDecryptDart>(
      'shadowspeak_contacts_decrypt',
    );
    _vaultGetSalt =
        loaded.lookupFunction<_VaultGetSaltNative, _VaultGetSaltDart>(
      'shadowspeak_vault_get_salt',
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

  /// Cached den 16-Byte-Vault-Salt für die Argon2id-Ableitung.
  ///
  /// Muss einmalig nach dem Entsperren des Vaults aufgerufen werden,
  /// bevor `encrypt`/`decrypt` genutzt werden.
  static void clearCachedVaultSalt() {
    final cached = _cachedVaultSalt;
    if (cached != null) {
      cached.fillRange(0, cached.length, 0);
    }
    _cachedVaultSalt = null;
    _cachedVaultBaseDir = null;
  }

  static Future<void> cacheVaultSalt(String baseDir) async {
    if (_cachedVaultSalt != null && _cachedVaultBaseDir == baseDir) {
      return;
    }

    // Ein Wechsel des Vault-Verzeichnisses darf keinen alten Salt behalten.
    clearCachedVaultSalt();
    _open();
    final saltPtr = calloc<Uint8>(16);
    final saltLenPtr = calloc<Uint32>();
    final baseDirPtr = baseDir.toNativeUtf8(allocator: calloc);
    try {
      final ok = _vaultGetSalt!(baseDirPtr, saltPtr, saltLenPtr);
      if (ok == 1 && saltLenPtr.value == 16) {
        _cachedVaultSalt = Uint8List.fromList(saltPtr.asTypedList(16));
        _cachedVaultBaseDir = baseDir;
      } else {
        if (!kDebugMode && !_allowTestVaultSaltFallback) {
          throw StateError(
            'Vault-Salt konnte nicht gelesen werden (Vault nicht initialisiert).',
          );
        }
        // Nur für Debug-/Test-Läufe ohne initialisierten Vault:
        // deterministischer Fallback-Salt aus baseDir.
        final hash = baseDir.codeUnits.fold<int>(
          0x9e3779b9,
          (acc, c) => ((acc * 31) + c) & 0xffffffff,
        );
        final fallback = Uint8List(16);
        for (var i = 0; i < 16; i++) {
          fallback[i] = (hash >> ((i % 4) * 8)) & 0xff;
        }
        _cachedVaultSalt = fallback;
        _cachedVaultBaseDir = baseDir;
      }
    } finally {
      zeroAndFreeNativeBytes(saltPtr, 16);
      zeroAndFreeNativeUint32(saltLenPtr);
      zeroAndFreeNativeUtf8(baseDirPtr, utf8.encode(baseDir).length + 1);
    }
  }

  static Uint8List encrypt({
    required String pin,
    required String context,
    String aad = contactStoreAad,
    required Uint8List plaintext,
  }) {
    _validatePin(pin);
    if (plaintext.length > _maxPlaintextLen) {
      throw ArgumentError('Klartext überschreitet das zulässige Maximum.');
    }
    _open();
    return _transform(
      encrypt: true,
      pin: pin,
      context: context,
      aad: aad,
      input: plaintext,
    );
  }

  static Uint8List decrypt({
    required String pin,
    required String context,
    String aad = contactStoreAad,
    required Uint8List ciphertext,
  }) {
    _validatePin(pin);
    if (ciphertext.length > _maxPlaintextLen + _encryptOverhead) {
      throw ArgumentError('Chiffrat überschreitet das zulässige Maximum.');
    }
    _open();
    return _transform(
      encrypt: false,
      pin: pin,
      context: context,
      aad: aad,
      input: ciphertext,
    );
  }

  static Uint8List publicKey({
    required String pin,
    required String context,
  }) {
    _validatePin(pin);
    _open();
    final identityPublic = _identityPublic!;
    final pinUtf8Length = utf8.encode(pin).length + 1;
    final pinPtr = pin.toNativeUtf8(allocator: calloc);
    final contextPtr = context.toNativeUtf8(allocator: calloc);
    final outputPtr = calloc<Uint8>(_publicKeyLen);
    try {
      final ok = identityPublic(
        pinPtr,
        contextPtr,
        outputPtr,
        _publicKeyLen,
      );
      if (ok != 1) {
        throw StateError('Kontaktidentität konnte nicht erstellt werden.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(_publicKeyLen));
    } finally {
      zeroAndFreeNativeUtf8(pinPtr, pinUtf8Length);
      zeroAndFreeNativeUtf8(contextPtr, utf8.encode(context).length + 1);
      zeroAndFreeNativeBytes(outputPtr, _publicKeyLen);
    }
  }

  static Uint8List sign({
    required String pin,
    required String context,
    required Uint8List message,
  }) {
    _validatePin(pin);
    if (message.isEmpty) {
      throw ArgumentError('Zu signierende Nachricht darf nicht leer sein.');
    }
    _open();
    final identitySign = _identitySign!;
    final pinUtf8Length = utf8.encode(pin).length + 1;
    final pinPtr = pin.toNativeUtf8(allocator: calloc);
    final contextPtr = context.toNativeUtf8(allocator: calloc);
    final messagePtr = calloc<Uint8>(message.length);
    final outputPtr = calloc<Uint8>(_signatureLen);
    try {
      messagePtr.asTypedList(message.length).setAll(0, message);
      final ok = identitySign(
        pinPtr,
        contextPtr,
        messagePtr,
        message.length,
        outputPtr,
        _signatureLen,
      );
      if (ok != 1) {
        throw StateError('Kontakt-Einladung konnte nicht signiert werden.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(_signatureLen));
    } finally {
      zeroAndFreeNativeUtf8(pinPtr, pinUtf8Length);
      zeroAndFreeNativeUtf8(contextPtr, utf8.encode(context).length + 1);
      zeroAndFreeNativeBytes(messagePtr, message.length);
      zeroAndFreeNativeBytes(outputPtr, _signatureLen);
    }
  }

  static bool verify({
    required Uint8List publicKey,
    required Uint8List signature,
    required Uint8List message,
  }) {
    if (publicKey.length != _publicKeyLen ||
        signature.length != _signatureLen ||
        message.isEmpty) {
      return false;
    }
    _open();
    final identityVerify = _identityVerify!;
    final publicPtr = calloc<Uint8>(_publicKeyLen);
    final signaturePtr = calloc<Uint8>(_signatureLen);
    final messagePtr = calloc<Uint8>(message.length);
    try {
      publicPtr.asTypedList(_publicKeyLen).setAll(0, publicKey);
      signaturePtr.asTypedList(_signatureLen).setAll(0, signature);
      messagePtr.asTypedList(message.length).setAll(0, message);
      return identityVerify(
            publicPtr,
            _publicKeyLen,
            signaturePtr,
            _signatureLen,
            messagePtr,
            message.length,
          ) ==
          1;
    } finally {
      zeroAndFreeNativeBytes(publicPtr, _publicKeyLen);
      zeroAndFreeNativeBytes(signaturePtr, _signatureLen);
      zeroAndFreeNativeBytes(messagePtr, message.length);
    }
  }

  static Uint8List _transform({
    required bool encrypt,
    required String pin,
    required String context,
    required String aad,
    required Uint8List input,
  }) {
    final transform = encrypt ? _encrypt! : _decrypt!;
    final pinUtf8Length = utf8.encode(pin).length + 1;
    final secretPtr = pin.toNativeUtf8(allocator: calloc);
    final aadPtr = aad.toNativeUtf8(allocator: calloc);
    final inputPtr =
        input.isEmpty ? calloc<Uint8>(1) : calloc<Uint8>(input.length);
    final outputCapacity =
        encrypt ? input.length + _encryptOverhead : input.length;
    final outputPtr = calloc<Uint8>(outputCapacity == 0 ? 1 : outputCapacity);
    final outputLenPtr = calloc<Uint32>();
    final saltPtr = calloc<Uint8>(16);
    final saltLenPtr = calloc<Uint32>();
    try {
      // Vault-Salt aus dem Cache nutzen (gesetzt von ContactStore.unlockForRealMode)
      final cachedSalt = _cachedVaultSalt;
      if (cachedSalt == null || cachedSalt.length != 16) {
        throw StateError(
            'Vault-Salt nicht gecacht – cacheVaultSalt zuerst aufrufen.');
      }
      saltPtr.asTypedList(16).setAll(0, cachedSalt);

      if (input.isNotEmpty) {
        inputPtr.asTypedList(input.length).setAll(0, input);
      }
      final ok = transform(
        secretPtr,
        saltPtr,
        16,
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
      final produced = outputLenPtr.value;
      if (produced > outputCapacity) {
        throw StateError('Native Krypto lieferte ungültige Ausgabelänge.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(produced));
    } finally {
      secretPtr
          .cast<Uint8>()
          .asTypedList(pinUtf8Length)
          .fillRange(0, pinUtf8Length, 0);
      inputPtr.asTypedList(input.isEmpty ? 1 : input.length).fillRange(
            0,
            input.isEmpty ? 1 : input.length,
            0,
          );
      outputPtr.asTypedList(outputCapacity == 0 ? 1 : outputCapacity).fillRange(
            0,
            outputCapacity == 0 ? 1 : outputCapacity,
            0,
          );
      zeroAndFreeNativeUtf8(secretPtr, utf8.encode(pin).length + 1);
      zeroAndFreeNativeUtf8(aadPtr, utf8.encode(aad).length + 1);
      zeroAndFreeNativeBytes(inputPtr, input.isEmpty ? 1 : input.length);
      zeroAndFreeNativeBytes(
        outputPtr,
        outputCapacity == 0 ? 1 : outputCapacity,
      );
      zeroAndFreeNativeUint32(outputLenPtr);
      zeroAndFreeNativeBytes(saltPtr, 16);
      zeroAndFreeNativeUint32(saltLenPtr);
    }
  }

  static void _validatePin(String pin) {
    if (pin.trim().isEmpty) {
      throw ArgumentError('Sicherheits-PIN darf nicht leer sein.');
    }
  }
}

// ---------------------------------------------------------------------------
// Contact invite
// ---------------------------------------------------------------------------

class ContactInvite {
  static const int _version = 2;
  static const String _type = 'shadowspeak_contact_invite';

  final String contactId;
  final String alias;
  final String fingerprint;
  final String? channelInvitePayload;
  final String? identityPublicKey;
  final String? identitySignature;
  final String? signalIdentityKey;

  const ContactInvite({
    required this.contactId,
    required this.alias,
    required this.fingerprint,
    this.channelInvitePayload,
    this.identityPublicKey,
    this.identitySignature,
    this.signalIdentityKey,
  });

  String encodeJson() {
    return jsonEncode(_canonicalMap(includeCrypto: true));
  }

  /// Das kanonische Nachrichtenformat, das signiert und verifiziert wird.
  /// Enthält **keine** Signatur- und Public-Key-Felder, damit Signatur und
  /// Nachricht nicht zirkulär voneinander abhängen.
  Map<String, dynamic> _canonicalMap({required bool includeCrypto}) {
    return {
      'v': _version,
      'type': _type,
      'contact_id': contactId,
      'alias': alias,
      'fingerprint': fingerprint,
      if (signalIdentityKey != null && signalIdentityKey!.isNotEmpty)
        'signal_identity_key': signalIdentityKey,
      if (channelInvitePayload != null && channelInvitePayload!.isNotEmpty)
        'channel_invite': channelInvitePayload,
      if (includeCrypto &&
          identityPublicKey != null &&
          identityPublicKey!.isNotEmpty)
        'identity_public_key': identityPublicKey,
      if (includeCrypto &&
          identitySignature != null &&
          identitySignature!.isNotEmpty)
        'identity_signature': identitySignature,
    };
  }

  static ContactInvite decodeJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Kontakt-Invite darf nicht leer sein.');
    }

    final dynamic decodedValue;
    try {
      decodedValue = jsonDecode(trimmed);
    } on FormatException {
      throw const FormatException('Ungültiges Kontakt-Invite-Format.');
    }

    if (decodedValue is! Map) {
      throw const FormatException('Ungültiges Kontakt-Invite-Format.');
    }

    if (decodedValue['v'] != _version || decodedValue['type'] != _type) {
      throw const FormatException(
        'Unbekannte oder ungültige Kontakt-Invite-Version.',
      );
    }

    final contactId = _trimOrEmpty(decodedValue['contact_id']);
    final alias = _trimOrEmpty(decodedValue['alias']);
    final fingerprint = _trimOrEmpty(decodedValue['fingerprint']).toUpperCase();
    final channelInvite = _trimNullable(decodedValue['channel_invite']);
    final identityPublicKey =
        _trimNullable(decodedValue['identity_public_key'])?.toUpperCase();
    final identitySignature =
        _trimNullable(decodedValue['identity_signature'])?.toUpperCase();
    final signalIdentityKey =
        _trimNullable(decodedValue['signal_identity_key'])?.toUpperCase();

    if (contactId.isEmpty || alias.isEmpty || fingerprint.isEmpty) {
      throw const FormatException(
        'Kontakt-Invite benötigt contact_id, alias und fingerprint.',
      );
    }
    if (!_isHex(fingerprint, minLen: 16, maxLen: 64)) {
      throw const FormatException(
        'Fingerprint muss 16 bis 64 hexadezimale Zeichen enthalten.',
      );
    }
    if (identityPublicKey == null ||
        !_isHex(identityPublicKey, minLen: 64, maxLen: 64) ||
        identitySignature == null ||
        !_isHex(identitySignature, minLen: 128, maxLen: 128) ||
        signalIdentityKey == null ||
        !_isHex(signalIdentityKey, minLen: 66, maxLen: 66)) {
      throw const FormatException(
        'Kontakt-Invite benötigt eine gültige kryptografische Identität.',
      );
    }

    if (fingerprint.length != 64 || fingerprint != identityPublicKey) {
      throw const FormatException(
        'Fingerprint stimmt nicht mit dem signierenden öffentlichen Schlüssel überein.',
      );
    }

    final message = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'v': _version,
          'type': _type,
          'contact_id': contactId,
          'alias': alias,
          'fingerprint': fingerprint,
          'signal_identity_key': signalIdentityKey,
          if (channelInvite != null && channelInvite.isNotEmpty)
            'channel_invite': channelInvite,
        }),
      ),
    );

    final valid = VaultCrypto.verify(
      publicKey: Uint8List.fromList(_hexToBytes(identityPublicKey)),
      signature: Uint8List.fromList(_hexToBytes(identitySignature)),
      message: message,
    );
    if (!valid) {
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
      signalIdentityKey: signalIdentityKey,
    );
  }

  static String _trimOrEmpty(Object? value) =>
      value is String ? value.trim() : '';

  static String? _trimNullable(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static bool _isHex(String value, {required int minLen, required int maxLen}) {
    if (value.length < minLen || value.length > maxLen) return false;
    if (value.length.isOdd) return false;
    return RegExp(r'^[A-Fa-f0-9]+$').hasMatch(value);
  }
}

// ---------------------------------------------------------------------------
// Hex helpers
// ---------------------------------------------------------------------------

List<int> _hexToBytes(String hex) {
  if (hex.isEmpty || hex.length.isOdd) {
    throw ArgumentError('Ungültige Hexadezimalzeichenkette.');
  }
  final result = List<int>.filled(hex.length ~/ 2, 0);
  for (var i = 0; i < result.length; i++) {
    result[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return result;
}

String _bytesToHex(List<int> bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write((byte & 0xff).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString().toUpperCase();
}

// ---------------------------------------------------------------------------
// Vault contact
// ---------------------------------------------------------------------------

class VaultContact {
  final String id;
  final String alias;
  final String fingerprint;
  final String signalIdentityKey;
  final bool verified;
  final String? lastChannelInvite;
  final int updatedAtUnixSecs;

  const VaultContact({
    required this.id,
    required this.alias,
    required this.fingerprint,
    this.signalIdentityKey = '',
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
    String? signalIdentityKey,
    bool? verified,
    String? lastChannelInvite,
    bool clearChannelInvite = false,
    int? updatedAtUnixSecs,
  }) {
    return VaultContact(
      id: id,
      alias: alias ?? this.alias,
      fingerprint: fingerprint ?? this.fingerprint,
      signalIdentityKey: signalIdentityKey ?? this.signalIdentityKey,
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
        'signal_identity_key': signalIdentityKey,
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
      signalIdentityKey:
          ((map['signal_identity_key'] as String?) ?? '').toUpperCase(),
      verified: (map['verified'] as bool?) ?? false,
      lastChannelInvite: map['last_channel_invite'] as String?,
      updatedAtUnixSecs: (map['updated_at_unix_secs'] as num?)?.toInt() ?? now,
    );
  }
}

// ---------------------------------------------------------------------------
// Contact store
// ---------------------------------------------------------------------------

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
    final buffer = StringBuffer();
    for (var i = 0; i < bytesLen; i++) {
      buffer.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString().toUpperCase();
  }

  String get _cryptoContext => customDir ?? 'shadowspeak-default-vault';

  Future<Directory> _realDir() async {
    final baseDir = customDir ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          'shadowspeak_vault',
        );
    final dir = Directory(p.join(baseDir, 'real_mode'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _plainContactsFile() async =>
      File(p.join((await _realDir()).path, 'contacts.json'));

  Future<File> _encryptedContactsFile() async =>
      File(p.join((await _realDir()).path, 'contacts.enc'));

  void setIdentitySeed(String? seed) {
    if (!_realModeUnlocked) return;
    final trimmed = seed?.trim();
    identitySeed = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  Future<void> unlockForRealMode() async {
    if (_realModeUnlocked) return;

    _contacts = [];
    _localFingerprint = '';

    final baseDir = customDir ?? (await getApplicationSupportDirectory()).path;
    await VaultCrypto.cacheVaultSalt(baseDir);

    if (vaultPin != null && vaultPin!.isNotEmpty) {
      final file = await _encryptedContactsFile();
      if (file.existsSync()) {
        try {
          final encrypted = await file.readAsBytes();
          final plain = VaultCrypto.decrypt(
            pin: vaultPin!,
            context: _cryptoContext,
            ciphertext: Uint8List.fromList(encrypted),
          );
          _hydrateFromPayload(utf8.decode(plain));
        } catch (_) {
          throw StateError(
            'Kontaktliste konnte mit diesem Real-Vault-PIN nicht geöffnet werden.',
          );
        }
      }
    } else {
      final file = await _plainContactsFile();
      if (file.existsSync()) {
        try {
          _hydrateFromPayload(await file.readAsString());
        } catch (_) {
          _contacts = [];
          _localFingerprint = '';
        }
      }
    }

    _realModeUnlocked = true;

    if (_localFingerprint.isEmpty) {
      _localFingerprint = _randomHex(16);
      await _persistIfUnlocked();
    }
  }

  void _hydrateFromPayload(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return;
    _localFingerprint =
        ((decoded['local_fingerprint'] as String?) ?? '').trim().toUpperCase();
    final list = decoded['contacts'];
    if (list is List) {
      _contacts = list
          .whereType<Map<String, dynamic>>()
          .map(VaultContact.fromJson)
          .where((c) => c.id.isNotEmpty)
          .toList();
    }
  }

  void lock() {
    _realModeUnlocked = false;
    _contacts = [];
    _localFingerprint = '';
    identitySeed = null;
  }

  Future<void> _persistIfUnlocked() async {
    if (!_realModeUnlocked) return;

    final payload = jsonEncode({
      'v': 1,
      'local_fingerprint': _localFingerprint,
      'contacts': _contacts.map((c) => c.toJson()).toList(),
    });

    if (vaultPin != null && vaultPin!.isNotEmpty) {
      final encrypted = VaultCrypto.encrypt(
        pin: vaultPin!,
        context: _cryptoContext,
        plaintext: Uint8List.fromList(utf8.encode(payload)),
      );
      final target = await _encryptedContactsFile();
      await _atomicWrite(target, encrypted);
      final plain = await _plainContactsFile();
      if (plain.existsSync()) {
        await plain.delete();
      }
    } else {
      final target = await _plainContactsFile();
      await _atomicWrite(target, utf8.encode(payload));
    }
  }

  Future<void> _atomicWrite(File target, List<int> bytes) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (Platform.isLinux || Platform.isMacOS) {
      try {
        await Process.run('chmod', ['600', tmp.path]);
      } catch (_) {}
    }
    if (target.existsSync()) {
      await target.delete();
    }
    await tmp.rename(target.path);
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
    final identityPin = identitySeed?.trim();
    if (identityPin == null || identityPin.isEmpty) {
      throw StateError('Die sichere Geräteidentität ist nicht verfügbar.');
    }

    final cleanAlias = alias.trim().isEmpty ? 'ShadowPeer' : alias.trim();

    final publicKey = VaultCrypto.publicKey(
      pin: identityPin,
      context: _cryptoContext,
    );
    final fingerprint = _bytesToHex(publicKey);
    final signalIdentityKey =
        _bytesToHex(SignalProtocol.identityPublic(identityPin));

    _localFingerprint = fingerprint;

    final contactId = 'peer-${_randomHex(6).toLowerCase()}';

    final corePayload = jsonEncode({
      'v': 2,
      'type': 'shadowspeak_contact_invite',
      'contact_id': contactId,
      'alias': cleanAlias,
      'fingerprint': fingerprint,
      'signal_identity_key': signalIdentityKey,
      if (activeChannelInvite != null && activeChannelInvite.isNotEmpty)
        'channel_invite': activeChannelInvite,
    });

    final signature = VaultCrypto.sign(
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
      signalIdentityKey: signalIdentityKey,
    );
  }

  Future<VaultContact> addOrUpdateFromInvite(
    ContactInvite invite, {
    String? customAlias,
    bool markVerified = false,
  }) async {
    if (!_realModeUnlocked) {
      throw StateError(
        'Kontakte sind im gesperrten oder Decoy-Zustand nicht verfügbar.',
      );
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
      final sameIdentity = current.fingerprint.toUpperCase() ==
              invite.fingerprint.toUpperCase() &&
          current.signalIdentityKey.toUpperCase() ==
              (invite.signalIdentityKey ?? '').toUpperCase();

      saved = current.copyWith(
        alias: effectiveAlias,
        fingerprint: invite.fingerprint,
        signalIdentityKey:
            invite.signalIdentityKey ?? current.signalIdentityKey,
        verified: markVerified || (sameIdentity && current.verified),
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
        signalIdentityKey: invite.signalIdentityKey ?? '',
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
    String contactId,
    String? invitePayload,
  ) async {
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

  Future<void> addManualContact(VaultContact contact) async {
    if (!_realModeUnlocked) {
      throw StateError('Kontakte sind im gesperrten Zustand nicht verfügbar.');
    }
    final safeContact = contact.copyWith(
      signalIdentityKey: '',
      verified: false,
    );
    final existingIdx = _contacts.indexWhere(
      (c) => c.id == safeContact.id || c.fingerprint == safeContact.fingerprint,
    );
    if (existingIdx >= 0) {
      _contacts[existingIdx] = safeContact;
    } else {
      _contacts.insert(0, safeContact);
    }
    await _persistIfUnlocked();
  }

  Future<void> removeContact(String contactId) async {
    if (!_realModeUnlocked) return;
    _contacts.removeWhere((c) => c.id == contactId);
    await _persistIfUnlocked();
  }
}
