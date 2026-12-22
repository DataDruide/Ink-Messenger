import 'package:flutter/services.dart';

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
