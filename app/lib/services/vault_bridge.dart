import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'privacy_bridge.dart';

void _vaultLog(String message, {Object? error, StackTrace? stackTrace}) {
  if (kDebugMode) {
    developer.log(
      message,
      name: 'ShadowSpeak.Vault',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

const screenSaverNumericVerifierPrefix = 'numeric-v1:';

enum PinMode {
  real,
  decoy,
  invalid,
}

enum VaultFormat {
  none,
  legacy,
  v2,
  corrupt,
}

enum VaultInitOutcome { ok, alreadyExists, failed }

abstract class VaultController {
  Future<bool> vaultExists();

  // Kompatibler Standard für bestehende Controller und Test-Doubles.
  Future<VaultFormat> vaultStatus() async =>
      await vaultExists() ? VaultFormat.v2 : VaultFormat.none;

  Future<bool> migrateVault({
    required String realPin,
    required String fakePin,
  }) async =>
      false;

  Future<bool> initVault({
    required String realPin,
    required String fakePin,
  });
  Future<PinMode> verifyPin(String pin);
  Future<bool> enforceInactivity({
    required int lastActivityUnixSecs,
    required int nowUnixSecs,
  }) async =>
      false;
  Future<String> hashScreenSaverPassword(String password) async =>
      throw UnsupportedError('Screen saver password hashing is unavailable.');
  Future<bool> verifyScreenSaverPassword(
    String password,
    String verifier,
  ) async =>
      throw UnsupportedError(
          'Screen saver password verification is unavailable.');
  Future<String?> loadScreenSaverVerifier() async =>
      throw UnsupportedError('Screen saver secure storage is unavailable.');
  Future<void> storeScreenSaverVerifier(String verifier) async =>
      throw UnsupportedError('Screen saver secure storage is unavailable.');
  Future<void> deleteScreenSaverVerifier() async =>
      throw UnsupportedError('Screen saver secure storage is unavailable.');
  Future<void> triggerPanicWipe() async {}

  Future<String?> exportEncryptedBackup({
    required String passphrase,
  }) async =>
      null;

  Future<bool> rekeyVault({
    required String currentRealPin,
    required String newRealPin,
    String decoyPin = '',
  }) async =>
      false;
}

typedef _VaultInitNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> realPin,
  Pointer<Utf8> fakePin,
);
typedef _VaultInitDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> realPin,
  Pointer<Utf8> fakePin,
);

typedef _VaultUnlockNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> pin,
);
typedef _VaultUnlockDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> pin,
);

typedef _VaultExistsNative = Int32 Function(Pointer<Utf8> baseDir);
typedef _VaultExistsDart = int Function(Pointer<Utf8> baseDir);

typedef _VaultStatusNative = Int32 Function(Pointer<Utf8> baseDir);
typedef _VaultStatusDart = int Function(Pointer<Utf8> baseDir);

typedef _VaultMigrateNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> realPin,
  Pointer<Utf8> fakePin,
);
typedef _VaultMigrateDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> realPin,
  Pointer<Utf8> fakePin,
);

typedef _VaultEnforceInactivityNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Uint64 lastActivityUnixSecs,
  Uint64 nowUnixSecs,
);
typedef _VaultEnforceInactivityDart = int Function(
  Pointer<Utf8> baseDir,
  int lastActivityUnixSecs,
  int nowUnixSecs,
);

typedef _ScreenSaverPasswordHashNative = Int32 Function(
  Pointer<Utf8> password,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _ScreenSaverPasswordHashDart = int Function(
  Pointer<Utf8> password,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _ScreenSaverPasswordVerifyNative = Int32 Function(
  Pointer<Utf8> password,
  Pointer<Utf8> verifier,
);
typedef _ScreenSaverPasswordVerifyDart = int Function(
  Pointer<Utf8> password,
  Pointer<Utf8> verifier,
);

typedef _VaultRekeyNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> currentPin,
  Pointer<Utf8> newPin,
  Pointer<Utf8> fakePin,
);
typedef _VaultRekeyDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> currentPin,
  Pointer<Utf8> newPin,
  Pointer<Utf8> fakePin,
);

typedef _VaultCryptoShredNative = Int32 Function(Pointer<Utf8> baseDir);
typedef _VaultCryptoShredDart = int Function(Pointer<Utf8> baseDir);

class VaultBridge implements VaultController {
  @override
  Future<String?> exportEncryptedBackup({
    required String passphrase,
  }) async =>
      null;

  _VaultRekeyDart? _tryLookupRekey() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_VaultRekeyNative, _VaultRekeyDart>(
        'shadowspeak_vault_rekey',
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> rekeyVault({
    required String currentRealPin,
    required String newRealPin,
    String decoyPin = '',
  }) async {
    if (decoyPin.isEmpty) return false;

    // Sicherstellen, dass _lib geladen ist, bevor lookupFunction aufgerufen wird.
    _openLibrary();
    final rekeyFn = _tryLookupRekey();
    if (rekeyFn == null) return false;

    final vaultDir = customVaultDir ?? await _vaultDir();
    final dirPtr = vaultDir.toNativeUtf8(allocator: calloc);
    final curPtr = currentRealPin.toNativeUtf8(allocator: calloc);
    final newPtr = newRealPin.toNativeUtf8(allocator: calloc);
    final fakePtr = decoyPin.toNativeUtf8(allocator: calloc);

    try {
      return rekeyFn(dirPtr, curPtr, newPtr, fakePtr) == 1;
    } finally {
      curPtr
          .cast<Uint8>()
          .asTypedList(utf8.encode(currentRealPin).length + 1)
          .fillRange(0, utf8.encode(currentRealPin).length + 1, 0);
      newPtr
          .cast<Uint8>()
          .asTypedList(utf8.encode(newRealPin).length + 1)
          .fillRange(0, utf8.encode(newRealPin).length + 1, 0);
      fakePtr
          .cast<Uint8>()
          .asTypedList(utf8.encode(decoyPin).length + 1)
          .fillRange(0, utf8.encode(decoyPin).length + 1, 0);

      calloc.free(dirPtr);
      calloc.free(curPtr);
      calloc.free(newPtr);
      calloc.free(fakePtr);
    }
  }

  final String? customVaultDir;
  DynamicLibrary? _lib;
  late final _VaultInitDart _initVault;
  late final _VaultUnlockDart _unlockVault;
  late final _VaultExistsDart _vaultExists;
  late final _VaultStatusDart _vaultStatus;
  late final _VaultMigrateDart _migrateVault;
  late final _VaultEnforceInactivityDart _enforceInactivity;
  late final _ScreenSaverPasswordHashDart _hashScreenSaverPassword;
  late final _ScreenSaverPasswordVerifyDart _verifyScreenSaverPassword;

  VaultBridge({this.customVaultDir});

  DynamicLibrary _openLibrary() {
    if (_lib != null) return _lib!;

    DynamicLibrary? loaded;

    if (Platform.isAndroid) {
      for (final name in <String>[
        'libshadowspeak_core.so',
        'shadowspeak_core.so'
      ]) {
        try {
          loaded = DynamicLibrary.open(name);
          break;
        } catch (_) {}
      }
    } else if (Platform.isIOS) {
      final candidates = <DynamicLibrary Function()>[
        () => DynamicLibrary.open('Runner.debug.dylib'),
        () => DynamicLibrary.executable(),
        () => DynamicLibrary.process(),
        () => DynamicLibrary.open('libshadowspeak_core.dylib'),
        () =>
            DynamicLibrary.open('shadowspeak_core.framework/shadowspeak_core'),
      ];
      for (final loader in candidates) {
        try {
          final lib = loader();
          lib.lookupFunction<_VaultUnlockNative, _VaultUnlockDart>(
              'shadowspeak_vault_unlock');
          loaded = lib;
          break;
        } catch (_) {}
      }
    } else {
      final candidates = <String>[
        p.normalize(p.join(
            Directory.current.path, 'target/debug/libshadowspeak_core.dylib')),
        p.normalize(p.join(Directory.current.path,
            '../target/debug/libshadowspeak_core.dylib')),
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
        'Native Bibliothek für shadowspeak-core auf ${Platform.operatingSystem} nicht gefunden. '
        'Bitte shadowspeak-core für die Zielplattform bauen und einbinden.',
      );
    }

    _initVault = loaded.lookupFunction<_VaultInitNative, _VaultInitDart>(
        'shadowspeak_vault_init');
    _unlockVault = loaded.lookupFunction<_VaultUnlockNative, _VaultUnlockDart>(
        'shadowspeak_vault_unlock');
    _vaultExists = loaded.lookupFunction<_VaultExistsNative, _VaultExistsDart>(
        'shadowspeak_vault_exists');
    _vaultStatus = loaded.lookupFunction<_VaultStatusNative, _VaultStatusDart>(
        'shadowspeak_vault_status');
    _migrateVault =
        loaded.lookupFunction<_VaultMigrateNative, _VaultMigrateDart>(
            'shadowspeak_vault_migrate');
    _enforceInactivity = loaded.lookupFunction<_VaultEnforceInactivityNative,
        _VaultEnforceInactivityDart>('shadowspeak_vault_enforce_inactivity');
    _hashScreenSaverPassword = loaded.lookupFunction<
        _ScreenSaverPasswordHashNative,
        _ScreenSaverPasswordHashDart>('shadowspeak_screensaver_password_hash');
    _verifyScreenSaverPassword = loaded.lookupFunction<
        _ScreenSaverPasswordVerifyNative, _ScreenSaverPasswordVerifyDart>(
      'shadowspeak_screensaver_password_verify',
    );
    _lib = loaded;
    return loaded;
  }

  Future<String> _vaultDir() async {
    if (customVaultDir != null) {
      final dir = Directory(customVaultDir!);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      _vaultLog('[VAULT-02] Backup-Ausschluss gestartet.');
      await PrivacyBridge.excludeFromBackup(dir.path);
      _vaultLog('[VAULT-02] Backup-Ausschluss erfolgreich.');
      return dir.path;
    }
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'shadowspeak_vault'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    _vaultLog('[VAULT-02] Backup-Ausschluss gestartet.');
    await PrivacyBridge.excludeFromBackup(dir.path);
    _vaultLog('[VAULT-02] Backup-Ausschluss erfolgreich.');
    return dir.path;
  }

  @override
  Future<VaultFormat> vaultStatus() async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    try {
      switch (_vaultStatus(dirPtr)) {
        case 0:
          return VaultFormat.none;
        case 1:
          return VaultFormat.legacy;
        case 2:
          return VaultFormat.v2;
        default:
          return VaultFormat.corrupt;
      }
    } finally {
      calloc.free(dirPtr);
    }
  }

  @override
  Future<bool> migrateVault({
    required String realPin,
    required String fakePin,
  }) async {
    _openLibrary();

    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    final realPtr = realPin.toNativeUtf8(allocator: calloc);
    final fakePtr = fakePin.toNativeUtf8(allocator: calloc);
    final realPinLength = utf8.encode(realPin).length + 1;
    final fakePinLength = utf8.encode(fakePin).length + 1;

    try {
      return _migrateVault(dirPtr, realPtr, fakePtr) == 1;
    } finally {
      realPtr.cast<Uint8>().asTypedList(realPinLength).fillRange(
            0,
            realPinLength,
            0,
          );
      fakePtr.cast<Uint8>().asTypedList(fakePinLength).fillRange(
            0,
            fakePinLength,
            0,
          );
      calloc.free(dirPtr);
      calloc.free(realPtr);
      calloc.free(fakePtr);
    }
  }

  @override
  Future<bool> vaultExists() async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    try {
      return _vaultExists(dirPtr) == 1;
    } finally {
      calloc.free(dirPtr);
    }
  }

  Future<VaultInitOutcome> initVaultOutcome({
    required String realPin,
    required String fakePin,
  }) async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    final realPtr = realPin.toNativeUtf8(allocator: calloc);
    final fakePtr = fakePin.toNativeUtf8(allocator: calloc);
    final realPinLength = utf8.encode(realPin).length + 1;
    final fakePinLength = utf8.encode(fakePin).length + 1;
    try {
      final code = _initVault(dirPtr, realPtr, fakePtr);
      final outcome = switch (code) {
        1 => VaultInitOutcome.ok,
        2 => VaultInitOutcome.alreadyExists,
        _ => VaultInitOutcome.failed,
      };
      if (outcome == VaultInitOutcome.ok) {
        await PrivacyBridge.deleteScreenSaverVerifier();
      }
      return outcome;
    } finally {
      realPtr
          .cast<Uint8>()
          .asTypedList(realPinLength)
          .fillRange(0, realPinLength, 0);
      fakePtr
          .cast<Uint8>()
          .asTypedList(fakePinLength)
          .fillRange(0, fakePinLength, 0);
      calloc.free(dirPtr);
      calloc.free(realPtr);
      calloc.free(fakePtr);
    }
  }

  @override
  Future<bool> initVault({
    required String realPin,
    required String fakePin,
  }) async {
    _vaultLog('[VAULT-01] Tresorinitialisierung gestartet.');
    try {
      _vaultLog('[VAULT-03] Native Bibliothek wird geladen.');
      _openLibrary();
      _vaultLog('[VAULT-03] Native Bibliothek und FFI-Symbole geladen.');

      _vaultLog('[VAULT-02] Tresorverzeichnis wird vorbereitet.');
      final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
      final realPtr = realPin.toNativeUtf8(allocator: calloc);
      final fakePtr = fakePin.toNativeUtf8(allocator: calloc);
      final realPinLength = utf8.encode(realPin).length + 1;
      final fakePinLength = utf8.encode(fakePin).length + 1;

      try {
        _vaultLog('[VAULT-04] Rust vault_init wird aufgerufen.');
        final nativeResult = _initVault(dirPtr, realPtr, fakePtr);
        _vaultLog('[VAULT-04] Rust vault_init Rückgabecode: $nativeResult');

        final outcome = switch (nativeResult) {
          1 => VaultInitOutcome.ok,
          2 => VaultInitOutcome.alreadyExists,
          _ => VaultInitOutcome.failed,
        };
        if (outcome == VaultInitOutcome.ok) {
          _vaultLog('[VAULT-05] Screensaver-Verifier wird gelöscht.');
          await PrivacyBridge.deleteScreenSaverVerifier();
          _vaultLog('[VAULT-05] Screensaver-Verifier erfolgreich gelöscht.');
        }

        _vaultLog('[VAULT-06] Initialisierung abgeschlossen: $outcome');
        return outcome == VaultInitOutcome.ok;
      } finally {
        realPtr.cast<Uint8>().asTypedList(realPinLength).fillRange(
              0,
              realPinLength,
              0,
            );
        fakePtr.cast<Uint8>().asTypedList(fakePinLength).fillRange(
              0,
              fakePinLength,
              0,
            );
        calloc.free(dirPtr);
        calloc.free(realPtr);
        calloc.free(fakePtr);
      }
    } catch (error, stackTrace) {
      _vaultLog(
        '[VAULT-ERROR] Fehler während der Tresorinitialisierung.',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  @override
  Future<PinMode> verifyPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) {
      return PinMode.invalid;
    }

    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    final pinPtr = trimmed.toNativeUtf8(allocator: calloc);
    final pinLength = utf8.encode(trimmed).length + 1;
    try {
      final code = _unlockVault(dirPtr, pinPtr);
      switch (code) {
        case 1:
          return PinMode.real;
        case 2:
          return PinMode.decoy;
        default:
          return PinMode.invalid;
      }
    } finally {
      pinPtr.cast<Uint8>().asTypedList(pinLength).fillRange(
            0,
            pinLength,
            0,
          );
      calloc.free(dirPtr);
      calloc.free(pinPtr);
    }
  }

  @override
  Future<bool> enforceInactivity({
    required int lastActivityUnixSecs,
    required int nowUnixSecs,
  }) async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    try {
      return _enforceInactivity(dirPtr, lastActivityUnixSecs, nowUnixSecs) == 1;
    } finally {
      calloc.free(dirPtr);
    }
  }

  @override
  Future<String> hashScreenSaverPassword(String password) async {
    _openLibrary();
    final passwordPtr = password.toNativeUtf8(allocator: calloc);
    final outputPtr = calloc<Uint8>(512);
    final outputLenPtr = calloc<Uint32>();
    try {
      final result = _hashScreenSaverPassword(
        passwordPtr,
        outputPtr,
        512,
        outputLenPtr,
      );
      final length = outputLenPtr.value;
      if (result == -1) {
        throw ArgumentError(
            'Screen saver code must contain 6-12 ASCII digits.');
      }
      if (result != 1 || length == 0 || length > 512) {
        throw StateError(
            'Rust core could not create screen saver password verifier (code $result).');
      }
      final encodedHash = utf8.decode(outputPtr.asTypedList(length));
      return '$screenSaverNumericVerifierPrefix$encodedHash';
    } finally {
      final passwordByteLength = utf8.encode(password).length + 1;
      passwordPtr
          .cast<Uint8>()
          .asTypedList(passwordByteLength)
          .fillRange(0, passwordByteLength, 0);
      calloc.free(passwordPtr);
      calloc.free(outputPtr);
      calloc.free(outputLenPtr);
    }
  }

  @override
  Future<bool> verifyScreenSaverPassword(
    String password,
    String verifier,
  ) async {
    _openLibrary();
    final passwordPtr = password.toNativeUtf8(allocator: calloc);
    final encodedVerifier =
        verifier.startsWith(screenSaverNumericVerifierPrefix)
            ? verifier.substring(screenSaverNumericVerifierPrefix.length)
            : verifier;
    final verifierPtr = encodedVerifier.toNativeUtf8(allocator: calloc);
    try {
      return _verifyScreenSaverPassword(passwordPtr, verifierPtr) == 1;
    } finally {
      final passwordByteLength = utf8.encode(password).length + 1;
      passwordPtr
          .cast<Uint8>()
          .asTypedList(passwordByteLength)
          .fillRange(0, passwordByteLength, 0);
      calloc.free(passwordPtr);
      calloc.free(verifierPtr);
    }
  }

  @override
  Future<String?> loadScreenSaverVerifier() =>
      PrivacyBridge.loadScreenSaverVerifier();

  @override
  Future<void> storeScreenSaverVerifier(String verifier) =>
      PrivacyBridge.storeScreenSaverVerifier(verifier);

  @override
  Future<void> deleteScreenSaverVerifier() =>
      PrivacyBridge.deleteScreenSaverVerifier();

  @override
  Future<void> triggerPanicWipe() async {
    Object? firstError;

    // Der Rust-Core führt den eigentlichen Crypto-Shred aus.
    try {
      _openLibrary();
      final shredFn = _lib!
          .lookupFunction<_VaultCryptoShredNative, _VaultCryptoShredDart>(
              'shadowspeak_vault_crypto_shred');

      final dirPath = customVaultDir ?? await _vaultDir();
      final dirPtr = dirPath.toNativeUtf8(allocator: calloc);
      try {
        final result = shredFn(dirPtr);
        if (result != 1) {
          throw StateError('Rust-Crypto-Shred ist fehlgeschlagen.');
        }
      } finally {
        calloc.free(dirPtr);
      }
    } catch (error) {
      firstError ??= error;
    }

    // Diese Werte liegen außerhalb der Vault-Dateien im nativen sicheren Speicher.
    try {
      await PrivacyBridge.deleteIdentitySeed();
    } catch (error) {
      firstError ??= error;
    }

    try {
      await PrivacyBridge.deleteScreenSaverVerifier();
    } catch (error) {
      firstError ??= error;
    }

    if (firstError != null) {
      throw StateError('Panic-Wipe unvollständig: $firstError');
    }
  }
}
