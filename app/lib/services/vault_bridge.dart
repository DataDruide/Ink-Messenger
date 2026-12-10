import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

class VaultBridge implements VaultController {
  final String? customVaultDir;
  DynamicLibrary? _lib;
  late final _VaultInitDart _initVault;
  late final _VaultUnlockDart _unlockVault;
  late final _VaultExistsDart _vaultExists;
  late final _VaultEnforceInactivityDart _enforceInactivity;

  VaultBridge({this.customVaultDir});

  DynamicLibrary _openLibrary() {
    if (_lib != null) return _lib!;

    final candidates = <String>[
      p.normalize(p.join(Directory.current.path, 'target/debug/libshadowspeak_core.dylib')),
      p.normalize(p.join(Directory.current.path, '../target/debug/libshadowspeak_core.dylib')),
      '/Users/marcelzimmermann/shadowspeak/target/debug/libshadowspeak_core.dylib',
    ];

    for (final path in candidates) {
      if (File(path).existsSync()) {
        final lib = DynamicLibrary.open(path);
        _initVault = lib.lookupFunction<_VaultInitNative, _VaultInitDart>('shadowspeak_vault_init');
        _unlockVault =
            lib.lookupFunction<_VaultUnlockNative, _VaultUnlockDart>('shadowspeak_vault_unlock');
        _vaultExists =
            lib.lookupFunction<_VaultExistsNative, _VaultExistsDart>('shadowspeak_vault_exists');
        _enforceInactivity = lib.lookupFunction<_VaultEnforceInactivityNative,
            _VaultEnforceInactivityDart>('shadowspeak_vault_enforce_inactivity');
        _lib = lib;
        return lib;
      }
    }

    throw StateError(
      'libshadowspeak_core.dylib nicht gefunden. Bitte zuerst `cargo build -p shadowspeak-core` ausführen.',
    );
  }

  Future<String> _vaultDir() async {
    if (customVaultDir != null) {
      final dir = Directory(customVaultDir!);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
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
      return _initVault(dirPtr, realPtr, fakePtr) == 1;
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
}
