import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'privacy_controller.dart';

class PrivacyBridge {
  static const MethodChannel _channel = MethodChannel('shadowspeak/privacy');

  static void _requireSuccess(bool? result, String operation) {
    if (result != true) {
      throw StateError('Native privacy operation failed: $operation');
    }
  }

  static Future<void> setSecureMode(bool enabled) async {
    if (kIsWeb) {
      throw UnsupportedError('Secure mode requires a native platform.');
    }

    await PrivacyController.instance.setSecureMode(enabled);
  }

  /// Aktiviert den persistenten nativen Panic-Schutz.
  ///
  /// Android speichert den Zustand synchron in SharedPreferences,
  /// bevor FLAG_SECURE angewendet und Erfolg gemeldet wird.
  static Future<void> activatePanicGuard() async {
    if (kIsWeb) {
      throw UnsupportedError('Panic-Schutz benötigt eine native Plattform.');
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    final active = await _channel.invokeMethod<bool>('activatePanicGuard');
    _requireSuccess(active, 'activatePanicGuard');
  }

  /// Hebt den Panic-Schutz ausschließlich nach erfolgreicher V3-Neuanlage
  /// auf. Android prüft zusätzlich die V3-Datei und ihre Kennung.
  static Future<void> clearPanicGuardAfterVaultSetup() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    final cleared = await _channel.invokeMethod<bool>(
      'clearPanicGuardAfterVaultSetup',
    );
    _requireSuccess(cleared, 'clearPanicGuardAfterVaultSetup');
  }

  static Future<void> clearClipboard() async {
    if (kIsWeb) return;

    final result = await _channel.invokeMethod<bool>('clearClipboard');
    _requireSuccess(result, 'clearClipboard');
  }

  static Future<void> excludeFromBackup(String path) async {
    if (kIsWeb) return;
    if (path.trim().isEmpty) {
      throw ArgumentError.value(path, 'path', 'Must not be empty.');
    }

    final result = await _channel.invokeMethod<bool>(
      'excludeFromBackup',
      {'path': path},
    );
    _requireSuccess(result, 'excludeFromBackup');
  }

  /// Liefert das native, von Android-Backups ausgeschlossene V3-Verzeichnis.
  static Future<String> getV3VaultDirectory() async {
    if (kIsWeb) {
      throw UnsupportedError('V3-Vault benötigt nativen Dateispeicher.');
    }

    final path = await _channel.invokeMethod<String>(
      'getV3VaultDirectory',
    );

    if (path == null || path.trim().isEmpty) {
      throw StateError('Das native V3-Verzeichnis ist ungültig.');
    }

    return path;
  }

  static const Set<int> _screensaverTimeoutValues = {
    0,
    30,
    60,
    300,
    900,
  };

  static Future<int> loadScreensaverTimeout() async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Timeout-Speicherung benötigt eine native Plattform.');
    }

    final seconds = await _channel.invokeMethod<int>(
      'loadScreensaverTimeout',
    );

    if (seconds == null ||
        (seconds != 120 && !_screensaverTimeoutValues.contains(seconds))) {
      throw StateError('Gespeicherter Inaktivitäts-Timeout ist ungültig.');
    }

    return seconds;
  }

  static Future<void> storeScreensaverTimeout(int seconds) async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Timeout-Speicherung benötigt eine native Plattform.');
    }
    if (!_screensaverTimeoutValues.contains(seconds)) {
      throw ArgumentError.value(seconds, 'seconds', 'Ungültiger Timeout.');
    }

    final saved = await _channel.invokeMethod<bool>(
      'storeScreensaverTimeout',
      {'seconds': seconds},
    );

    _requireSuccess(saved, 'storeScreensaverTimeout');
  }

  static Future<String?> loadIdentitySeed() async {
    if (kIsWeb) {
      throw UnsupportedError('Identity storage requires a native platform.');
    }

    final seed = await _channel.invokeMethod<String>('loadIdentitySeed');

    if (seed == null) return null;
    if (seed.isEmpty) {
      throw StateError('Stored identity seed is empty.');
    }

    final bytes = base64Decode(seed);
    if (bytes.length != 32) {
      throw StateError('Stored identity seed has an invalid length.');
    }

    return seed;
  }

  static Future<String> createIdentitySeed() async {
    if (kIsWeb) {
      throw UnsupportedError('Identity storage requires a native platform.');
    }

    final random = Random.secure();
    final seedBytes = List<int>.generate(32, (_) => random.nextInt(256));
    final seed = base64Encode(seedBytes);

    final stored = await _channel.invokeMethod<bool>(
      'storeIdentitySeed',
      {'seed': seed},
    );

    _requireSuccess(stored, 'storeIdentitySeed');
    return seed;
  }

  static Future<void> deleteIdentitySeed() async {
    if (kIsWeb) {
      throw UnsupportedError('Identity storage requires a native platform.');
    }

    final result = await _channel.invokeMethod<bool>('deleteIdentitySeed');
    _requireSuccess(result, 'deleteIdentitySeed');
  }

  static Future<void> storeBackendTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Backend token storage requires a native platform.');
    }
    if (accessToken.trim().isEmpty || refreshToken.trim().isEmpty) {
      throw ArgumentError('Backend tokens must not be empty.');
    }

    final payload = jsonEncode({
      'access_token': accessToken,
      'refresh_token': refreshToken,
    });

    final stored = await _channel.invokeMethod<bool>(
      'storeBackendTokens',
      {'tokens': payload},
    );
    _requireSuccess(stored, 'storeBackendTokens');
  }

  static Future<Map<String, String>?> loadBackendTokens() async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Backend token storage requires a native platform.');
    }

    final payload = await _channel.invokeMethod<String>('loadBackendTokens');
    if (payload == null) return null;

    final decoded = jsonDecode(payload);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Stored backend tokens are invalid.');
    }

    final accessToken = decoded['access_token'];
    final refreshToken = decoded['refresh_token'];
    if (accessToken is! String ||
        refreshToken is! String ||
        accessToken.isEmpty ||
        refreshToken.isEmpty) {
      throw StateError('Stored backend token pair is incomplete.');
    }

    return {
      'access_token': accessToken,
      'refresh_token': refreshToken,
    };
  }

  static Future<void> deleteBackendTokens() async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Backend token storage requires a native platform.');
    }

    final deleted = await _channel.invokeMethod<bool>('deleteBackendTokens');
    _requireSuccess(deleted, 'deleteBackendTokens');
  }

  static Future<void> markBackendRefreshPending() async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Backend refresh state requires a native secure store.',
      );
    }

    final stored = await _channel.invokeMethod<bool>(
      'markBackendRefreshPending',
    );
    _requireSuccess(stored, 'markBackendRefreshPending');
  }

  static Future<bool> hasPendingBackendRefresh() async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Backend refresh state requires a native secure store.',
      );
    }

    final pending = await _channel.invokeMethod<bool>(
      'hasPendingBackendRefresh',
    );

    if (pending == null) {
      throw StateError(
        'Backend-Refresh-Status konnte nicht sicher gelesen werden.',
      );
    }

    return pending;
  }

  static Future<void> clearBackendRefreshPending() async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Backend refresh state requires a native secure store.',
      );
    }

    final cleared = await _channel.invokeMethod<bool>(
      'clearBackendRefreshPending',
    );
    _requireSuccess(cleared, 'clearBackendRefreshPending');
  }

  static Future<void> deleteBackendSecureStorage() async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Backend secure storage requires a native secure store.',
      );
    }

    final deleted = await _channel.invokeMethod<bool>(
      'deleteBackendSecureStorage',
    );
    _requireSuccess(deleted, 'deleteBackendSecureStorage');
  }

  static Future<String?> loadScreenSaverVerifier() async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Screen saver credentials require a native vault.',
      );
    }

    final verifier =
        await _channel.invokeMethod<String>('loadScreenSaverVerifier');

    if (verifier != null && verifier.isEmpty) {
      throw StateError('Stored screen saver verifier is empty.');
    }

    return verifier;
  }

  static Future<void> storeScreenSaverVerifier(String verifier) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Screen saver credentials require a native vault.',
      );
    }
    if (verifier.isEmpty) {
      throw ArgumentError.value(verifier, 'verifier', 'Must not be empty.');
    }

    final stored = await _channel.invokeMethod<bool>(
      'storeScreenSaverVerifier',
      {'verifier': verifier},
    );

    _requireSuccess(stored, 'storeScreenSaverVerifier');
  }

  static Future<void> deleteScreenSaverVerifier() async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Screen saver credentials require a native vault.',
      );
    }

    final deleted =
        await _channel.invokeMethod<bool>('deleteScreenSaverVerifier');

    _requireSuccess(deleted, 'deleteScreenSaverVerifier');
  }
}
