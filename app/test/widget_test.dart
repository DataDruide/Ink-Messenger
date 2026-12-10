import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/main.dart';
import 'package:shadowspeak_app/services/relay_client.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';

class FakeVaultController implements VaultController {
  bool _exists = false;
  String? _realPin;
  String? _fakePin;

  @override
  Future<bool> vaultExists() async => _exists;

  @override
  Future<bool> initVault({required String realPin, required String fakePin}) async {
    _realPin = realPin;
    _fakePin = fakePin;
    _exists = true;
    return true;
  }

  @override
  Future<PinMode> verifyPin(String pin) async {
    if (!_exists) return PinMode.invalid;
    if (pin == _realPin) return PinMode.real;
    if (pin == _fakePin) {
      _exists = false;
      return PinMode.decoy;
    }
    return PinMode.invalid;
  }

  @override
  Future<bool> enforceInactivity({
    required int lastActivityUnixSecs,
    required int nowUnixSecs,
  }) async {
    if (!_exists) return false;
    if (nowUnixSecs > lastActivityUnixSecs && (nowUnixSecs - lastActivityUnixSecs) >= 60) {
      _exists = false;
      return true;
    }
    return false;
  }
}

void main() {
  test('EncryptedRelaySession increments epoch and parses back payload + AAD', () {
    final session = EphemeralChannelSession(
      channelId: 'chan-test-1',
      joinSecret: 'secret-1',
      ttlSeconds: 30,
      wsUri: Uri.parse('ws://127.0.0.1:8080/ws/chan-test-1?secret=secret-1'),
    );
    final enc = EncryptedRelaySession(session: session);

    final f0 = enc.buildFramedPayload(Uint8List.fromList('hello'.codeUnits), rotate: false);
    final decoded0 = EncryptedRelaySession.parseFramedPayload(f0);
    expect(decoded0, isNotNull);
    expect(decoded0!.aad, 'chan-test-1:epoch=0');
    expect(decoded0.payloadAsText, 'hello');

    final f1 = enc.buildFramedPayload(Uint8List.fromList('world'.codeUnits), rotate: true);
    final decoded1 = EncryptedRelaySession.parseFramedPayload(f1);
    expect(enc.frameCounter, 1);
    expect(decoded1, isNotNull);
    expect(decoded1!.aad, 'chan-test-1:epoch=1');
    expect(decoded1.payloadAsText, 'world');
  });

  testWidgets('Vault setup, real mode and fake pin decoy shred flow', (tester) async {
    final controller = FakeVaultController();

    await tester.pumpWidget(ShadowSpeakApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Status: Kein aktiver Vault'), findsOneWidget);

    await tester.tap(find.text('Vault einrichten'));
    await tester.pumpAndSettle();

    final pinInputs = find.byType(TextField);
    await tester.enterText(pinInputs.at(0), '1234');
    await tester.enterText(pinInputs.at(1), '9999');
    await tester.tap(find.text('Vault initialisieren'));
    await tester.pumpAndSettle();

    expect(find.text('Status: Vault aktiv'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('Entsperren'));
    await tester.pumpAndSettle();

    expect(find.text('ShadowSpeak · Real Mode'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '9999');
    await tester.tap(find.text('Entsperren'));
    await tester.pumpAndSettle();

    expect(find.text('Tagesnotizen'), findsOneWidget);
  });
}
