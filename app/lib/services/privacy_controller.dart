import 'dart:async';

import 'screen_protection_service.dart';

/// Appweit zentrale Steuerung des nativen Geräteschutzes.
///
/// Alle Secure-Mode-Aufrufe werden serialisiert. Es wird bewusst kein
/// lokaler Erfolgs-Cache geführt, da der native Zustand extern geändert
/// oder durch eine Activity-Neuerstellung verloren gehen kann.
class PrivacyController {
  PrivacyController({ScreenProtectionService? service})
      : _service = service ?? ScreenProtectionService();

  static final PrivacyController instance = PrivacyController._();

  PrivacyController._() : _service = ScreenProtectionService();

  final ScreenProtectionService _service;
  Future<void> _pendingOperation = Future<void>.value();

  Future<void> setSecureMode(bool enabled) {
    final operation =
        _pendingOperation.catchError((Object _) {}).then<void>((_) async {
      final success = await _service.setSecureMode(enabled);
      if (!success) {
        throw StateError(
          'Native privacy operation failed: setSecureMode',
        );
      }
    });

    _pendingOperation = operation;
    return operation;
  }
}
