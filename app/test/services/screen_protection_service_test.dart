import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/screen_protection_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/screen_protection');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('ScreenProtectionService.setSecureMode', () {
    test('liefert true nur bei nativer true-Rückmeldung', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => true);

      final service = ScreenProtectionService(channel: channel);

      expect(await service.setSecureMode(true), isTrue);
      expect(await service.setSecureMode(false), isTrue);
    });

    test('behandelt false als Fehlschlag und versucht erneut', () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        return false;
      });

      final service = ScreenProtectionService(channel: channel);

      expect(await service.setSecureMode(true), isFalse);
      expect(await service.setSecureMode(true), isFalse);
      expect(calls, 2);
    });

    test('behandelt null als Fehlschlag', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);

      final service = ScreenProtectionService(channel: channel);

      expect(await service.setSecureMode(true), isFalse);
    });

    test('behandelt PlatformException als Fehlschlag', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'secure_mode_error');
      });

      final service = ScreenProtectionService(channel: channel);

      expect(await service.setSecureMode(true), isFalse);
    });

    test('behandelt fehlendes natives Plugin als Fehlschlag', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw MissingPluginException();
      });

      final service = ScreenProtectionService(channel: channel);

      expect(await service.setSecureMode(true), isFalse);
    });
  });

  group('weitere native Datenschutzoperationen', () {
    test('clearClipboard akzeptiert null nicht als Erfolg', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);

      final service = ScreenProtectionService(channel: channel);

      expect(await service.clearClipboard(), isFalse);
    });

    test('excludeFromBackup akzeptiert null nicht als Erfolg', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);

      final service = ScreenProtectionService(channel: channel);

      expect(await service.excludeFromBackup('/vault'), isFalse);
    });
  });
}
