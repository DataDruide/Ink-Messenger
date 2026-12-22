import 'package:flutter/services.dart';

class ScreenProtectionService {
  ScreenProtectionService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('shadowspeak/privacy');

  final MethodChannel _channel;
  bool? _lastAppliedState;

  Future<bool> setSecureMode(bool enabled) async {
    if (_lastAppliedState == enabled) return true;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setSecureMode',
        {'enabled': enabled},
      );
      _lastAppliedState = enabled;
      return ok ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> clearClipboard() async {
    try {
      final ok = await _channel.invokeMethod<bool>('clearClipboard');
      return ok ?? true;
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
      return ok ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
