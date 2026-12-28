import 'package:flutter/services.dart';

class ScreenProtectionService {
  ScreenProtectionService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('shadowspeak/privacy');

  final MethodChannel _channel;

  /// Lädt die dauerhafte Benutzereinstellung.
  ///
  /// Bei einem Ladefehler wird true zurückgegeben, damit ein Fehler
  /// nicht versehentlich zum Deaktivieren des Schutzes führt.
  Future<bool> loadScreenshotProtection() async {
    try {
      final enabled = await _channel.invokeMethod<bool>(
        'loadScreenshotProtection',
      );
      return enabled ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// Speichert ausschließlich die dauerhafte Benutzereinstellung.
  Future<bool> storeScreenshotProtection(bool enabled) async {
    try {
      final saved = await _channel.invokeMethod<bool>(
        'storeScreenshotProtection',
        {'enabled': enabled},
      );
      return saved == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Setzt den aktuell wirksamen nativen Schutz.
  /// Ändert nicht die dauerhafte Benutzereinstellung.
  Future<bool> setSecureMode(bool enabled) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setSecureMode',
        {'enabled': enabled},
      );
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> clearClipboard() async {
    try {
      final ok = await _channel.invokeMethod<bool>('clearClipboard');
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> excludeFromBackup(String path) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'excludeFromBackup',
        {'path': path},
      );
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
