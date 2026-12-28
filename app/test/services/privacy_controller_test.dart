import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/privacy_controller.dart';
import 'package:shadowspeak_app/services/screen_protection_service.dart';

class ControlledScreenProtectionService extends ScreenProtectionService {
  ControlledScreenProtectionService();

  final List<bool> calls = [];
  final Completer<bool> firstCall = Completer<bool>();
  final List<bool> responses = [];

  bool blockFirstCall = false;

  @override
  Future<bool> setSecureMode(bool enabled) async {
    calls.add(enabled);

    if (blockFirstCall && calls.length == 1) {
      return firstCall.future;
    }

    if (responses.isNotEmpty) {
      return responses.removeAt(0);
    }

    return true;
  }
}

void main() {
  group('PrivacyController', () {
    test('serialisiert native Secure-Mode-Aufrufe', () async {
      final service = ControlledScreenProtectionService()
        ..blockFirstCall = true;

      final controller = PrivacyController(service: service);

      final first = controller.setSecureMode(true);
      final second = controller.setSecureMode(false);

      // Die Future-Verkettung startet den ersten Aufruf asynchron.
      await Future<void>.delayed(Duration.zero);

      expect(service.calls, [true]);

      service.firstCall.complete(true);

      await Future.wait([first, second]);

      expect(service.calls, [true, false]);
    });

    test('führt weitere Aufrufe nach einem Fehler aus', () async {
      final service = ControlledScreenProtectionService()
        ..responses.addAll([false, true]);

      final controller = PrivacyController(service: service);

      await expectLater(
        controller.setSecureMode(true),
        throwsA(isA<StateError>()),
      );

      await controller.setSecureMode(false);

      expect(service.calls, [true, false]);
    });
  });
}
