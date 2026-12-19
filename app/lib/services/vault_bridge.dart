import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'privacy_bridge.dart';
import 'package:flutter/foundation.dart';

const screenSaverNumericVerifierPrefix = 'numeric-v1:';

enum PinMode {
  real,
  decoy,
  invalid,
}

abstract class VaultController {
  Future<bool> vaultExists();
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

class VaultBridge implements VaultController {
  final String? customVaultDir;
  DynamicLibrary? _lib;
  late final _VaultInitDart _initVault;
  late final _VaultUnlockDart _unlockVault;
  late final _VaultExistsDart _vaultExists;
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
      await PrivacyBridge.excludeFromBackup(dir.path);
      await PrivacyBridge.excludeFromBackup(dir.path);
      return dir.path;
    }
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'shadowspeak_vault'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir.path;
  }

  @override
  Future<bool> vaultExists() async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8();
    try {
      return _vaultExists(dirPtr) == 1;
    } finally {
      calloc.free(dirPtr);
    }
  }

  @override
  Future<bool> initVault({
    required String realPin,
    required String fakePin,
  }) async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8();
    final realPtr = realPin.toNativeUtf8();
    final fakePtr = fakePin.toNativeUtf8();
    try {
      final initialized = _initVault(dirPtr, realPtr, fakePtr) == 1;
      if (initialized) {
        await PrivacyBridge.deleteScreenSaverVerifier();
      }
      return initialized;
    } finally {
      calloc.free(dirPtr);
      calloc.free(realPtr);
      calloc.free(fakePtr);
    }
  }

  @override
  Future<PinMode> verifyPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) {
      return PinMode.invalid;
    }

    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8();
    final pinPtr = trimmed.toNativeUtf8();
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
    final dirPtr = (await _vaultDir()).toNativeUtf8();
    try {
      return _enforceInactivity(dirPtr, lastActivityUnixSecs, nowUnixSecs) == 1;
    } finally {
      calloc.free(dirPtr);
    }
  }

  @override
  Future<String> hashScreenSaverPassword(String password) async {
    _openLibrary();
    print('[VaultBridge] hashScreenSaverPassword: password="$password" (len=${password.length}, bytes=${utf8.encode(password)})');
    final passwordPtr = password.toNativeUtf8();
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
    final passwordPtr = password.toNativeUtf8();
    final encodedVerifier =
        verifier.startsWith(screenSaverNumericVerifierPrefix)
            ? verifier.substring(screenSaverNumericVerifierPrefix.length)
            : verifier;
    final verifierPtr = encodedVerifier.toNativeUtf8();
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
    try {
      await PrivacyBridge.deleteScreenSaverVerifier();
    } catch (_) {}

    try {
      final dirPath = await _vaultDir();
      final dir = Directory(dirPath);
      if (dir.existsSync()) {
        for (final entity in dir.listSync(recursive: true)) {
          if (entity is File) {
            try {
              final len = entity.lengthSync();
              if (len > 0) {
                entity.writeAsBytesSync(List<int>.filled(len, 0), flush: true);
              }
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }
}
