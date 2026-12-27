import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'privacy_bridge.dart';
import 'panic_wipe_sequence.dart';
import 'ffi_zeroize.dart';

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

  Future<List<int>?> importEncryptedBackup({
    required String passphrase,
    required List<int> containerBytes,
  }) async =>
      null;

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

typedef _BackupExportAllocNative = Int32 Function(
  Pointer<Uint8> passphrasePtr,
  IntPtr passphraseLen,
  Pointer<Uint8> payloadPtr,
  IntPtr payloadLen,
  Pointer<Pointer<Uint8>> outPtr,
  Pointer<IntPtr> outLen,
);
typedef _BackupExportAllocDart = int Function(
  Pointer<Uint8> passphrasePtr,
  int passphraseLen,
  Pointer<Uint8> payloadPtr,
  int payloadLen,
  Pointer<Pointer<Uint8>> outPtr,
  Pointer<IntPtr> outLen,
);
typedef _BackupImportAllocNative = Int32 Function(
  Pointer<Uint8> passphrasePtr,
  IntPtr passphraseLen,
  Pointer<Uint8> containerPtr,
  IntPtr containerLen,
  Pointer<Pointer<Uint8>> outPtr,
  Pointer<IntPtr> outLen,
);
typedef _BackupImportAllocDart = int Function(
  Pointer<Uint8> passphrasePtr,
  int passphraseLen,
  Pointer<Uint8> containerPtr,
  int containerLen,
  Pointer<Pointer<Uint8>> outPtr,
  Pointer<IntPtr> outLen,
);
typedef _BackupFreeNative = Void Function(
  Pointer<Uint8> ptr,
  IntPtr len,
);
typedef _BackupFreeDart = void Function(
  Pointer<Uint8> ptr,
  int len,
);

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

enum VaultV3Status {
  absent,
  available,
  corruptOrUnreadable,
}

enum VaultV3DataDomain {
  contacts(1),
  groups(2);

  const VaultV3DataDomain(this.ffiValue);

  final int ffiValue;
}

enum VaultV3InitResult {
  created,
  alreadyExists,
}

enum VaultV3UnlockStatus {
  unlocked,
  decoyTriggered,
}

class VaultV3Session {
  final Uint8List _handle;
  bool _closed = false;

  VaultV3Session._(this._handle);

  bool get isClosed => _closed;

  void _invalidateLocalHandle() {
    _handle.fillRange(0, _handle.length, 0);
    _closed = true;
  }
}

class VaultV3UnlockResult {
  final VaultV3UnlockStatus status;
  final VaultV3Session? session;

  const VaultV3UnlockResult._(this.status, this.session);

  factory VaultV3UnlockResult.unlocked(VaultV3Session session) =>
      VaultV3UnlockResult._(VaultV3UnlockStatus.unlocked, session);

  const VaultV3UnlockResult.decoy()
      : this._(VaultV3UnlockStatus.decoyTriggered, null);
}

typedef _V3VaultInitNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> realPin,
  Pointer<Utf8> decoyPin,
  Pointer<Uint8> payload,
  Uint32 payloadLen,
);
typedef _V3VaultInitDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> realPin,
  Pointer<Utf8> decoyPin,
  Pointer<Uint8> payload,
  int payloadLen,
);

typedef _V3VaultUnlockNative = Int32 Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> pin,
  Pointer<Uint8> handleOutput,
  Uint32 handleCapacity,
);
typedef _V3VaultUnlockDart = int Function(
  Pointer<Utf8> baseDir,
  Pointer<Utf8> pin,
  Pointer<Uint8> handleOutput,
  int handleCapacity,
);

typedef _V3VaultStatusNative = Int32 Function(Pointer<Utf8> baseDir);
typedef _V3VaultStatusDart = int Function(Pointer<Utf8> baseDir);

typedef _V3SessionReadPayloadNative = Int32 Function(
  Pointer<Uint8> handle,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _V3SessionReadPayloadDart = int Function(
  Pointer<Uint8> handle,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _V3SessionEncryptNative = Int32 Function(
  Pointer<Uint8> handle,
  Uint32 domain,
  Pointer<Uint8> plaintext,
  Uint32 plaintextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _V3SessionEncryptDart = int Function(
  Pointer<Uint8> handle,
  int domain,
  Pointer<Uint8> plaintext,
  int plaintextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _V3SessionDecryptNative = Int32 Function(
  Pointer<Uint8> handle,
  Uint32 domain,
  Pointer<Uint8> encrypted,
  Uint32 encryptedLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _V3SessionDecryptDart = int Function(
  Pointer<Uint8> handle,
  int domain,
  Pointer<Uint8> encrypted,
  int encryptedLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _V3SessionCloseNative = Int32 Function(Pointer<Uint8> handle);
typedef _V3SessionCloseDart = int Function(Pointer<Uint8> handle);

typedef _V3InvalidateNative = Int32 Function();
typedef _V3InvalidateDart = int Function();
typedef _V3VaultRemoveNative = Int32 Function(Pointer<Utf8> baseDir);
typedef _V3VaultRemoveDart = int Function(Pointer<Utf8> baseDir);

abstract interface class VaultV3LifecycleController {
  Future<void> invalidateV3Sessions();
  Future<void> removeV3Vault();
}

class VaultBridge implements VaultController, VaultV3LifecycleController {
  @override
  Future<String?> exportEncryptedBackup({
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) return null;

    final lib = _openLibrary();
    final allocFn = lib.lookupFunction<_BackupExportAllocNative, _BackupExportAllocDart>(
      'shadowspeak_backup_export_alloc',
    );
    final freeFn = lib.lookupFunction<_BackupFreeNative, _BackupFreeDart>(
      'shadowspeak_backup_free',
    );

    final vaultDir = customVaultDir ?? await _vaultDir();
    final backupDir = Directory(p.join(vaultDir, 'backups'));
    await backupDir.create(recursive: true);
    await PrivacyBridge.excludeFromBackup(backupDir.path);

    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final outFile = File(p.join(backupDir.path, 'shadowspeak-backup-$stamp.epkb'));

    final payloadBytes = utf8.encode(jsonEncode({
      'format': 'shadowspeak-vault-backup-v1',
      'exportedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'vaultDir': vaultDir,
    }));
    final passBytes = utf8.encode(passphrase);

    final passPtr = calloc<Uint8>(passBytes.length);
    final payloadPtr = calloc<Uint8>(payloadBytes.length);
    final outPtr = calloc<Pointer<Uint8>>();
    final outLen = calloc<IntPtr>();

    var wroteFile = false;
    try {
      passPtr.asTypedList(passBytes.length).setAll(0, passBytes);
      payloadPtr.asTypedList(payloadBytes.length).setAll(0, payloadBytes);
      outPtr.value = nullptr;
      outLen.value = 0;

      final rc = allocFn(
        passPtr,
        passBytes.length,
        payloadPtr,
        payloadBytes.length,
        outPtr,
        outLen,
      );
      if (rc != 0 || outPtr.value == nullptr || outLen.value <= 0) {
        throw StateError('shadowspeak_backup_export_alloc fehlgeschlagen (rc=$rc)');
      }

      final sealedPtr = outPtr.value;
      final sealedLen = outLen.value;
      final sealedBytes = Uint8List.fromList(sealedPtr.asTypedList(sealedLen));
      freeFn(sealedPtr, sealedLen);
      outPtr.value = nullptr;
      outLen.value = 0;

      await outFile.writeAsBytes(sealedBytes, flush: true);
      wroteFile = true;
      await PrivacyBridge.excludeFromBackup(outFile.path);
      return outFile.path;
    } catch (_) {
      if (outPtr.value != nullptr && outLen.value > 0) {
        freeFn(outPtr.value, outLen.value);
        outPtr.value = nullptr;
        outLen.value = 0;
      }
      if (wroteFile && await outFile.exists()) {
        try {
          await outFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      passPtr.asTypedList(passBytes.length).fillRange(0, passBytes.length, 0);
      payloadPtr
          .asTypedList(payloadBytes.length)
          .fillRange(0, payloadBytes.length, 0);
      zeroAndFreeNativeBytes(passPtr, passBytes.length);
      zeroAndFreeNativeBytes(payloadPtr, payloadBytes.length);
      zeroAndFreeNativePointerPtr(outPtr);
      zeroAndFreeNativeIntPtr(outLen);
    }
  }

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
  Future<List<int>?> importEncryptedBackup({
    required String passphrase,
    required List<int> containerBytes,
  }) async {
    if (passphrase.isEmpty || containerBytes.isEmpty) return null;

    final lib = _openLibrary();
    final importFn = lib.lookupFunction<_BackupImportAllocNative, _BackupImportAllocDart>(
      'shadowspeak_backup_import_alloc',
    );
    final freeFn = lib.lookupFunction<_BackupFreeNative, _BackupFreeDart>(
      'shadowspeak_backup_free',
    );

    final passBytes = utf8.encode(passphrase);
    final passPtr = calloc<Uint8>(passBytes.length);
    final containerPtr = calloc<Uint8>(containerBytes.length);
    final outPtr = calloc<Pointer<Uint8>>();
    final outLen = calloc<IntPtr>();

    try {
      passPtr.asTypedList(passBytes.length).setAll(0, passBytes);
      containerPtr.asTypedList(containerBytes.length).setAll(0, containerBytes);
      outPtr.value = nullptr;
      outLen.value = 0;

      final rc = importFn(
        passPtr,
        passBytes.length,
        containerPtr,
        containerBytes.length,
        outPtr,
        outLen,
      );
      if (rc != 0 || outPtr.value == nullptr || outLen.value <= 0) {
        return null;
      }

      final plainPtr = outPtr.value;
      final plainLen = outLen.value;
      final plainBytes = Uint8List.fromList(plainPtr.asTypedList(plainLen));
      freeFn(plainPtr, plainLen);
      outPtr.value = nullptr;
      outLen.value = 0;
      return plainBytes;
    } catch (_) {
      if (outPtr.value != nullptr && outLen.value > 0) {
        freeFn(outPtr.value, outLen.value);
      }
      rethrow;
    } finally {
      passPtr.asTypedList(passBytes.length).fillRange(0, passBytes.length, 0);
      containerPtr.asTypedList(containerBytes.length).fillRange(0, containerBytes.length, 0);
      zeroAndFreeNativeBytes(passPtr, passBytes.length);
      zeroAndFreeNativeBytes(containerPtr, containerBytes.length);
      zeroAndFreeNativePointerPtr(outPtr);
      zeroAndFreeNativeIntPtr(outLen);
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

      zeroAndFreeNativeUtf8(dirPtr, 0);
      zeroAndFreeNativeUtf8(curPtr, 0);
      zeroAndFreeNativeUtf8(newPtr, 0);
      zeroAndFreeNativeUtf8(fakePtr, 0);
    }
  }

  final String? customVaultDir;
  static final Set<VaultV3Session> _activeV3Sessions = <VaultV3Session>{};
  static bool _v3LifecycleBlocked = false;
  static int _v3LifecycleGeneration = 0;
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

  void _ensureV3LifecycleOpen() {
    if (_v3LifecycleBlocked) {
      throw StateError('V3-Vault-Lifecycle ist dauerhaft gesperrt.');
    }
  }

  _V3VaultInitDart? _tryLookupV3VaultInit() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3VaultInitNative, _V3VaultInitDart>(
        'shadowspeak_v3_vault_init',
      );
    } catch (_) {
      return null;
    }
  }

  _V3VaultUnlockDart? _tryLookupV3VaultUnlock() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3VaultUnlockNative, _V3VaultUnlockDart>(
        'shadowspeak_v3_vault_unlock',
      );
    } catch (_) {
      return null;
    }
  }

  _V3VaultStatusDart? _tryLookupV3VaultStatus() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3VaultStatusNative, _V3VaultStatusDart>(
        'shadowspeak_v3_vault_status',
      );
    } catch (_) {
      return null;
    }
  }

  _V3SessionReadPayloadDart? _tryLookupV3ReadPayload() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3SessionReadPayloadNative,
          _V3SessionReadPayloadDart>(
        'shadowspeak_v3_session_read_payload',
      );
    } catch (_) {
      return null;
    }
  }

  _V3SessionEncryptDart? _tryLookupV3Encrypt() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3SessionEncryptNative, _V3SessionEncryptDart>(
        'shadowspeak_v3_session_encrypt',
      );
    } catch (_) {
      return null;
    }
  }

  _V3SessionDecryptDart? _tryLookupV3Decrypt() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3SessionDecryptNative, _V3SessionDecryptDart>(
        'shadowspeak_v3_session_decrypt',
      );
    } catch (_) {
      return null;
    }
  }

  _V3SessionCloseDart? _tryLookupV3SessionClose() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3SessionCloseNative, _V3SessionCloseDart>(
        'shadowspeak_v3_session_close',
      );
    } catch (_) {
      return null;
    }
  }

  _V3InvalidateDart? _tryLookupV3Invalidate() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3InvalidateNative, _V3InvalidateDart>(
        'shadowspeak_v3_sessions_invalidate_all',
      );
    } catch (_) {
      return null;
    }
  }

  _V3VaultRemoveDart? _tryLookupV3VaultRemove() {
    final lib = _lib;
    if (lib == null) return null;
    try {
      return lib.lookupFunction<_V3VaultRemoveNative, _V3VaultRemoveDart>(
        'shadowspeak_v3_vault_remove',
      );
    } catch (_) {
      return null;
    }
  }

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
      zeroAndFreeNativeUtf8(dirPtr, 0);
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
      zeroAndFreeNativeUtf8(dirPtr, 0);
      zeroAndFreeNativeUtf8(realPtr, 0);
      zeroAndFreeNativeUtf8(fakePtr, 0);
    }
  }

  @override
  Future<bool> vaultExists() async {
    _openLibrary();
    final dirPtr = (await _vaultDir()).toNativeUtf8(allocator: calloc);
    try {
      return _vaultExists(dirPtr) == 1;
    } finally {
      zeroAndFreeNativeUtf8(dirPtr, 0);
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
      zeroAndFreeNativeUtf8(dirPtr, 0);
      zeroAndFreeNativeUtf8(realPtr, 0);
      zeroAndFreeNativeUtf8(fakePtr, 0);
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
        zeroAndFreeNativeUtf8(dirPtr, 0);
        zeroAndFreeNativeUtf8(realPtr, 0);
        zeroAndFreeNativeUtf8(fakePtr, 0);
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
      zeroAndFreeNativeUtf8(dirPtr, 0);
      zeroAndFreeNativeUtf8(pinPtr, 0);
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
      zeroAndFreeNativeUtf8(dirPtr, 0);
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
      zeroAndFreeNativeUtf8(passwordPtr, passwordByteLength);
      zeroAndFreeNativeBytes(outputPtr, 512);
      zeroAndFreeNativeUint32(outputLenPtr);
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
      zeroAndFreeNativeUtf8(passwordPtr, passwordByteLength);
      zeroAndFreeNativeUtf8(verifierPtr, 0);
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

  Future<void> _deleteProfileAlias() async {
    final supportDir = await getApplicationSupportDirectory();
    final aliasFile = File(p.join(supportDir.path, 'profile_alias.txt'));

    if (await aliasFile.exists()) {
      await aliasFile.delete();
    }
  }

  static const int _maxV3DataBytes = 16 * 1024 * 1024;
  static const int _v3HandleBytes = 16;

  void _zeroNativePin(Pointer<Utf8> pointer, String pin) {
    final length = utf8.encode(pin).length + 1;
    pointer.cast<Uint8>().asTypedList(length).fillRange(0, length, 0);
  }

  Future<String> _v3BaseDir() async => customVaultDir ?? await _vaultDir();

  Future<VaultV3InitResult> initV3Vault({
    required String realPin,
    required String decoyPin,
    required Uint8List payload,
  }) async {
    if (realPin.isEmpty ||
        decoyPin.isEmpty ||
        realPin == decoyPin ||
        realPin.contains('\u0000') ||
        decoyPin.contains('\u0000')) {
      throw ArgumentError('Ungültige oder identische V3-PINs.');
    }
    if (payload.length > _maxV3DataBytes) {
      throw ArgumentError('V3-Payload überschreitet 16 MiB.');
    }

    _openLibrary();
    final init = _tryLookupV3VaultInit();
    if (init == null) {
      throw StateError('Native V3-Init-Funktion fehlt.');
    }

    final dir = await _v3BaseDir();
    final dirPtr = dir.toNativeUtf8(allocator: calloc);
    final realPtr = realPin.toNativeUtf8(allocator: calloc);
    final decoyPtr = decoyPin.toNativeUtf8(allocator: calloc);
    final payloadPtr = calloc<Uint8>(payload.isEmpty ? 1 : payload.length);

    try {
      if (payload.isNotEmpty) {
        payloadPtr.asTypedList(payload.length).setAll(0, payload);
      }

      final result = init(
        dirPtr,
        realPtr,
        decoyPtr,
        payloadPtr,
        payload.length,
      );

      if (result == 1) return VaultV3InitResult.created;
      if (result == 2) return VaultV3InitResult.alreadyExists;
      throw StateError('V3-Vault konnte nicht erstellt werden.');
    } finally {
      _zeroNativePin(realPtr, realPin);
      _zeroNativePin(decoyPtr, decoyPin);
      payloadPtr
          .asTypedList(payload.isEmpty ? 1 : payload.length)
          .fillRange(0, payload.isEmpty ? 1 : payload.length, 0);
      calloc
        ..free(dirPtr)
        ..free(realPtr)
        ..free(decoyPtr)
        ..free(payloadPtr);
    }
  }

  Future<VaultV3Status> v3VaultStatus() async {
    _openLibrary();
    final statusFn = _tryLookupV3VaultStatus();
    if (statusFn == null) {
      throw StateError('Native V3-Statusfunktion fehlt.');
    }

    final dir = await _v3BaseDir();
    final dirPtr = dir.toNativeUtf8(allocator: calloc);
    try {
      switch (statusFn(dirPtr)) {
        case 0:
          return VaultV3Status.absent;
        case 1:
          return VaultV3Status.available;
        default:
          return VaultV3Status.corruptOrUnreadable;
      }
    } finally {
      zeroAndFreeNativeUtf8(dirPtr, 0);
    }
  }

  Future<VaultV3UnlockResult> unlockV3Vault(String pin) async {
    _ensureV3LifecycleOpen();
    final lifecycleGeneration = _v3LifecycleGeneration;
    if (pin.isEmpty || pin.contains('\u0000')) {
      throw ArgumentError('Ungültige V3-PIN.');
    }

    _openLibrary();
    final unlock = _tryLookupV3VaultUnlock();
    if (unlock == null) {
      throw StateError('Native V3-Unlock-Funktion fehlt.');
    }

    final dir = await _v3BaseDir();
    if (_v3LifecycleBlocked || lifecycleGeneration != _v3LifecycleGeneration) {
      throw StateError('V3-Unlock durch Lifecycle-Änderung abgebrochen.');
    }
    final dirPtr = dir.toNativeUtf8(allocator: calloc);
    final pinPtr = pin.toNativeUtf8(allocator: calloc);
    final handlePtr = calloc<Uint8>(_v3HandleBytes);

    try {
      final result = unlock(
        dirPtr,
        pinPtr,
        handlePtr,
        _v3HandleBytes,
      );

      if (result == 1) {
        final handle = Uint8List.fromList(
          handlePtr.asTypedList(_v3HandleBytes),
        );
        if (handle.every((byte) => byte == 0)) {
          throw StateError('V3-Unlock lieferte einen ungültigen Handle.');
        }
        final session = VaultV3Session._(handle);
        _activeV3Sessions.add(session);
        return VaultV3UnlockResult.unlocked(session);
      }

      if (result == 2) {
        return const VaultV3UnlockResult.decoy();
      }

      throw StateError('V3-Unlock fehlgeschlagen.');
    } finally {
      _zeroNativePin(pinPtr, pin);
      handlePtr.asTypedList(_v3HandleBytes).fillRange(0, _v3HandleBytes, 0);
      calloc
        ..free(dirPtr)
        ..free(pinPtr)
        ..free(handlePtr);
    }
  }

  Pointer<Uint8> _copyV3SessionHandle(VaultV3Session session) {
    _ensureV3LifecycleOpen();
    if (session.isClosed || !_activeV3Sessions.contains(session)) {
      throw StateError('V3-Session ist geschlossen oder nicht aktiv.');
    }

    if (session._handle.length != _v3HandleBytes ||
        session._handle.every((byte) => byte == 0)) {
      throw StateError('V3-Session-Handle ist ungültig.');
    }

    final pointer = calloc<Uint8>(_v3HandleBytes);
    pointer.asTypedList(_v3HandleBytes).setAll(0, session._handle);
    return pointer;
  }

  void _zeroAndFreeBytes(Pointer<Uint8> pointer, int length) {
    zeroAndFreeNativeBytes(pointer, length);
  }

  Future<Uint8List> readV3Payload(VaultV3Session session) async {
    _openLibrary();
    final read = _tryLookupV3ReadPayload();
    if (read == null) {
      throw StateError('Native V3-Payload-Lesefunktion fehlt.');
    }

    final handlePtr = _copyV3SessionHandle(session);
    final output = calloc<Uint8>(_maxV3DataBytes);
    final outputLen = calloc<Uint32>();

    try {
      final result = read(
        handlePtr,
        output,
        _maxV3DataBytes,
        outputLen,
      );

      if (result == -1) {
        throw StateError('V3-Payload-Ausgabepuffer ist zu klein.');
      }
      if (result != 1) {
        throw StateError('V3-Payload konnte nicht gelesen werden.');
      }

      final length = outputLen.value;
      if (length > _maxV3DataBytes) {
        throw StateError('Native V3-Payload-Länge ist ungültig.');
      }

      return Uint8List.fromList(output.asTypedList(length));
    } finally {
      _zeroAndFreeBytes(handlePtr, _v3HandleBytes);
      _zeroAndFreeBytes(output, _maxV3DataBytes);
      outputLen.value = 0;
      zeroAndFreeNativeUint32(outputLen);
    }
  }

  Future<Uint8List> encryptV3Data(
    VaultV3Session session,
    VaultV3DataDomain domain,
    Uint8List plaintext,
  ) async {
    if (plaintext.length > _maxV3DataBytes) {
      throw ArgumentError('V3-Klartext überschreitet 16 MiB.');
    }

    _openLibrary();
    final encrypt = _tryLookupV3Encrypt();
    if (encrypt == null) {
      throw StateError('Native V3-Verschlüsselungsfunktion fehlt.');
    }

    final handlePtr = _copyV3SessionHandle(session);
    final inputLength = plaintext.isEmpty ? 1 : plaintext.length;
    final outputCapacity = plaintext.length + 28;
    final input = calloc<Uint8>(inputLength);
    final output = calloc<Uint8>(outputCapacity);
    final outputLen = calloc<Uint32>();

    try {
      if (plaintext.isNotEmpty) {
        input.asTypedList(plaintext.length).setAll(0, plaintext);
      }

      final result = encrypt(
        handlePtr,
        domain.ffiValue,
        input,
        plaintext.length,
        output,
        outputCapacity,
        outputLen,
      );

      if (result == -1) {
        throw StateError('V3-Verschlüsselungspuffer ist zu klein.');
      }
      if (result != 1) {
        throw StateError('V3-Daten konnten nicht verschlüsselt werden.');
      }

      final length = outputLen.value;
      if (length > outputCapacity) {
        throw StateError('Native V3-Ausgabelänge ist ungültig.');
      }

      return Uint8List.fromList(output.asTypedList(length));
    } finally {
      _zeroAndFreeBytes(handlePtr, _v3HandleBytes);
      _zeroAndFreeBytes(input, inputLength);
      _zeroAndFreeBytes(output, outputCapacity);
      outputLen.value = 0;
      zeroAndFreeNativeUint32(outputLen);
    }
  }

  Future<Uint8List> decryptV3Data(
    VaultV3Session session,
    VaultV3DataDomain domain,
    Uint8List encrypted,
  ) async {
    if (encrypted.length < 28 || encrypted.length > _maxV3DataBytes + 28) {
      throw ArgumentError('Ungültige V3-Chiffrat-Länge.');
    }

    _openLibrary();
    final decrypt = _tryLookupV3Decrypt();
    if (decrypt == null) {
      throw StateError('Native V3-Entschlüsselungsfunktion fehlt.');
    }

    final handlePtr = _copyV3SessionHandle(session);
    final outputCapacity = encrypted.length - 28;
    final input = calloc<Uint8>(encrypted.length);
    final output = calloc<Uint8>(
      outputCapacity == 0 ? 1 : outputCapacity,
    );
    final outputLen = calloc<Uint32>();

    try {
      input.asTypedList(encrypted.length).setAll(0, encrypted);

      final result = decrypt(
        handlePtr,
        domain.ffiValue,
        input,
        encrypted.length,
        output,
        outputCapacity,
        outputLen,
      );

      if (result == -1) {
        throw StateError('V3-Entschlüsselungspuffer ist zu klein.');
      }
      if (result != 1) {
        throw StateError(
          'V3-Daten konnten nicht entschlüsselt werden.',
        );
      }

      final length = outputLen.value;
      if (length > outputCapacity) {
        throw StateError('Native V3-Ausgabelänge ist ungültig.');
      }

      return Uint8List.fromList(output.asTypedList(length));
    } finally {
      _zeroAndFreeBytes(handlePtr, _v3HandleBytes);
      _zeroAndFreeBytes(input, encrypted.length);
      _zeroAndFreeBytes(
        output,
        outputCapacity == 0 ? 1 : outputCapacity,
      );
      outputLen.value = 0;
      zeroAndFreeNativeUint32(outputLen);
    }
  }

  Future<void> closeV3Session(VaultV3Session session) async {
    _openLibrary();
    final close = _tryLookupV3SessionClose();
    if (close == null) {
      throw StateError('Native V3-Session-Close-Funktion fehlt.');
    }

    final handlePtr = _copyV3SessionHandle(session);

    try {
      if (close(handlePtr) != 1) {
        throw StateError('V3-Session konnte nicht geschlossen werden.');
      }

      session._invalidateLocalHandle();
      _activeV3Sessions.remove(session);
    } finally {
      _zeroAndFreeBytes(handlePtr, _v3HandleBytes);
    }
  }

  @override
  Future<void> invalidateV3Sessions() async {
    _v3LifecycleGeneration++;
    _openLibrary();
    final invalidate = _tryLookupV3Invalidate();
    if (invalidate == null) {
      throw StateError(
        'Native V3-Funktion shadowspeak_v3_sessions_invalidate_all fehlt.',
      );
    }
    if (invalidate() != 1) {
      throw StateError('V3-Sessions konnten nicht invalidiert werden.');
    }

    for (final session in _activeV3Sessions) {
      session._invalidateLocalHandle();
    }
    _activeV3Sessions.clear();
  }

  @override
  Future<void> removeV3Vault() async {
    _v3LifecycleBlocked = true;
    _v3LifecycleGeneration++;

    // Erst alle nativen Sessions invalidieren.
    await invalidateV3Sessions();

    // Die Datei erst nach erfolgreicher Invalidierung entfernen.
    await _removeV3VaultFile();
  }

  Future<void> _removeV3VaultFile() async {
    _openLibrary();
    final remove = _tryLookupV3VaultRemove();
    if (remove == null) {
      throw StateError(
        'Native V3-Funktion shadowspeak_v3_vault_remove fehlt.',
      );
    }

    final dirPath = customVaultDir ?? await _vaultDir();
    final dirPtr = dirPath.toNativeUtf8(allocator: calloc);
    try {
      if (remove(dirPtr) != 1) {
        throw StateError('V3-Vault-Datei konnte nicht entfernt werden.');
      }
    } finally {
      zeroAndFreeNativeUtf8(dirPtr, 0);
    }
  }

  @override
  Future<void> triggerPanicWipe() async {
    _v3LifecycleBlocked = true;
    _v3LifecycleGeneration++;

    await runPanicWipeSequence(
      invalidateSessions: invalidateV3Sessions,
      cryptoShred: () async {
        _openLibrary();
        final shredFn = _lib!
            .lookupFunction<_VaultCryptoShredNative, _VaultCryptoShredDart>(
          'shadowspeak_vault_crypto_shred',
        );

        final dirPath = customVaultDir ?? await _vaultDir();
        final dirPtr = dirPath.toNativeUtf8(allocator: calloc);
        try {
          if (shredFn(dirPtr) != 1) {
            throw StateError('Rust-Crypto-Shred ist fehlgeschlagen.');
          }
        } finally {
          zeroAndFreeNativeUtf8(dirPtr, 0);
        }
      },
      removeVaultFile: _removeV3VaultFile,
      deleteIdentitySeed: PrivacyBridge.deleteIdentitySeed,
      deleteScreenSaverVerifier: PrivacyBridge.deleteScreenSaverVerifier,
      deleteBackendSecureStorage: PrivacyBridge.deleteBackendSecureStorage,
      deleteProfileAlias: _deleteProfileAlias,
    );
  }
}
