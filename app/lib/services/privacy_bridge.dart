import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';

class PrivacyBridge {
  static const MethodChannel _channel = MethodChannel('shadowspeak/privacy');

  static Future<void> setSecureMode(bool enabled) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('setSecureMode', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<void> clearClipboard() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('clearClipboard');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<void> excludeFromBackup(String path) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('excludeFromBackup', {
        'path': path,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<String?> loadIdentitySeed() async {
    if (kIsWeb) return null;
    try {
      final result = await _channel.invokeMethod<String>('loadIdentitySeed');
      return result?.isNotEmpty == true ? result : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<String?> createIdentitySeed() async {
    if (kIsWeb) return null;
    try {
      final random = Random.secure();
      final seedBytes = List<int>.generate(32, (_) => random.nextInt(256));
      final seed = base64Encode(seedBytes);
      final result = await _channel.invokeMethod<String>(
        'storeIdentitySeed',
        {'seed': seed},
      );
      return result?.isNotEmpty == true ? result : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> deleteIdentitySeed() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('deleteIdentitySeed');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
