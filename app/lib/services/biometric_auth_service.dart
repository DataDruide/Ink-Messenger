import 'package:flutter/services.dart';

/// Persistenz-Schnittstelle für den Nutzerwunsch zur biometrischen Entsperrung.
abstract class BiometricPreferenceStore {
  Future<bool> readBiometricUnlockEnabled();
  Future<void> writeBiometricUnlockEnabled(bool enabled);
}

/// In-Memory-Fallback für Tests und Umgebungen ohne persistierten Vault-Key.
class MemoryBiometricPreferenceStore implements BiometricPreferenceStore {
  bool _enabled = false;

  @override
  Future<bool> readBiometricUnlockEnabled() async => _enabled;

  @override
  Future<void> writeBiometricUnlockEnabled(bool enabled) async {
    _enabled = enabled;
  }
}

/// Schlankes Key-Value-Interface für den Vault-/Keystore-Adapter.
abstract class BiometricKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Persistente Implementierung auf Basis des Vault-/Secure-Storage-Layers.
class VaultBiometricPreferenceStore implements BiometricPreferenceStore {
  VaultBiometricPreferenceStore(
    this._storage, {
    this.key = 'epoka.biometric_unlock_enabled',
  });

  final BiometricKeyValueStore _storage;
  final String key;

  @override
  Future<bool> readBiometricUnlockEnabled() async {
    final raw = await _storage.read(key);
    return raw == '1' || raw == 'true';
  }

  @override
  Future<void> writeBiometricUnlockEnabled(bool enabled) async {
    if (!enabled) {
      await _storage.delete(key);
      return;
    }
    await _storage.write(key, '1');
  }
}

/// Kapselt plattformseitige Biometrie-Prüfung mit PIN-/Passcode-Fallback.
///
/// Solange `local_auth` nicht im `pubspec.yaml` aktiviert ist, meldet
/// `isAvailable()` `false` und `authenticate()` gibt `false` zurück, ohne zu crashen.
class BiometricAuthService {
  static const MethodChannel _channel = MethodChannel('shadowspeak/biometrics');

  Future<bool> isAvailable() async {
    try {
      final res = await _channel.invokeMethod<bool>('isAvailable');
      return res ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> authenticate({required String reason}) async {
    try {
      final res = await _channel.invokeMethod<bool>(
        'authenticate',
        {'reason': reason, 'allowDeviceCredentialFallback': true},
      );
      return res ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
