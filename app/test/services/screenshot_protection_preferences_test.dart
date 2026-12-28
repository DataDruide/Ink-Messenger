import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/screen_protection_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('shadowspeak/privacy');
  late ScreenProtectionService service;

  setUp(() {
    service = ScreenProtectionService(channel: channel);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('loadScreenshotProtection', () {
    test('loads enabled preference', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => true);

      expect(await service.loadScreenshotProtection(), isTrue);
    });

    test('loads disabled preference', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => false);

      expect(await service.loadScreenshotProtection(), isFalse);
    });

    test('uses secure default when native response is null', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);

      expect(await service.loadScreenshotProtection(), isTrue);
    });

    test('uses secure default when native method is unavailable', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        channel,
        (call) async => throw MissingPluginException(),
      );

      expect(await service.loadScreenshotProtection(), isTrue);
    });

    test('uses secure default after native platform error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'storage_error'),
      );

      expect(await service.loadScreenshotProtection(), isTrue);
    });
  });

  group('storeScreenshotProtection', () {
    test('stores enabled preference', () async {
      var receivedEnabled = false;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'storeScreenshotProtection');
        receivedEnabled = call.arguments['enabled'] as bool;
        return true;
      });

      expect(await service.storeScreenshotProtection(true), isTrue);
      expect(receivedEnabled, isTrue);
    });

    test('stores disabled preference', () async {
      var receivedEnabled = true;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        receivedEnabled = call.arguments['enabled'] as bool;
        return true;
      });

      expect(await service.storeScreenshotProtection(false), isTrue);
      expect(receivedEnabled, isFalse);
    });

    test('rejects false native storage response', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => false);

      expect(await service.storeScreenshotProtection(true), isFalse);
    });

    test('rejects null native storage response', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);

      expect(await service.storeScreenshotProtection(true), isFalse);
    });

    test('returns false when native storage fails', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'storage_error'),
      );

      expect(await service.storeScreenshotProtection(false), isFalse);
    });

    test('returns false when native method is unavailable', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        channel,
        (call) async => throw MissingPluginException(),
      );

      expect(await service.storeScreenshotProtection(false), isFalse);
    });
  });
}
