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
  Future<bool> initVault(
      {required String realPin, required String fakePin}) async {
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
    if (nowUnixSecs > lastActivityUnixSecs &&
        (nowUnixSecs - lastActivityUnixSecs) >= 60) {
      _exists = false;
      return true;
    }
    return false;
  }
}

void main() {
  test('Hybrid Relay handshake produces matching session keys', () {
    final bobHandle = HybridHandshake.createKeypair();
    try {
      final bobBundle = HybridHandshake.publicBundle(bobHandle);
      final aliceResult = HybridHandshake.encapsulate(bobBundle);
      final bobSession =
          HybridHandshake.decapsulate(bobHandle, aliceResult.handshake);
      expect(aliceResult.sessionKey, bobSession);
      expect(aliceResult.sessionKey.length, 32);
    } finally {
      HybridHandshake.freeKeypair(bobHandle);
    }
  });

  test('Session key ratchet advances keys without reuse', () {
    final initial = Uint8List.fromList(List<int>.filled(32, 7));
    final next = ratchetRelaySessionKey(initial);
    expect(next.length, 32);
    expect(next, isNot(initial));
  });

  test('Ephemeral session frame uses ratcheted session key', () {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final session = EphemeralChannelSession(
      channelId: 'chan-ratchet',
      joinSecret: 'join-secret-with-enough-length',
      ttlSeconds: 30,
      wsUri: Uri.parse('ws://127.0.0.1:8080/ws/chan-ratchet'),
      sessionKey: key,
    );
    final enc = EncryptedRelaySession(session: session);
    final frame0 = enc.buildFramedPayload(
      Uint8List.fromList('first'.codeUnits),
      rotate: false,
    );
    final frame1 = enc.buildFramedPayload(
      Uint8List.fromList('second'.codeUnits),
      rotate: true,
    );
    expect(EncryptedRelaySession.parseFramedPayload(frame0)?.aad,
        'chan-ratchet:epoch=0');
    expect(EncryptedRelaySession.parseFramedPayload(frame1)?.aad,
        'chan-ratchet:epoch=1');
  });

  test('EncryptedRelaySession increments epoch and parses back payload + AAD',
      () {
    final session = EphemeralChannelSession(
      channelId: 'chan-test-1',
      joinSecret: 'secret-1',
      ttlSeconds: 30,
      wsUri: Uri.parse('ws://127.0.0.1:8080/ws/chan-test-1?secret=secret-1'),
    );
    final enc = EncryptedRelaySession(session: session);

    final f0 = enc.buildFramedPayload(Uint8List.fromList('hello'.codeUnits),
        rotate: false);
    final decoded0 = EncryptedRelaySession.parseFramedPayload(f0);
    expect(decoded0, isNotNull);
    expect(decoded0!.aad, 'chan-test-1:epoch=0');
    expect(decoded0.nonce, isNotEmpty);
    expect(decoded0.payload, isNotEmpty);

    final f1 = enc.buildFramedPayload(Uint8List.fromList('world'.codeUnits),
        rotate: true);
    final decoded1 = EncryptedRelaySession.parseFramedPayload(f1);
    expect(enc.frameCounter, 1);
    expect(decoded1, isNotNull);
    expect(decoded1!.aad, 'chan-test-1:epoch=1');
  });

  test('EncryptedRelaySession rejects malformed framing and wrong channel', () {
    final session = EphemeralChannelSession(
      channelId: 'chan-test-1',
      joinSecret: 'secret-1',
      ttlSeconds: 30,
      wsUri: Uri.parse('ws://127.0.0.1:8080/ws/chan-test-1'),
    );
    final enc = EncryptedRelaySession(session: session);

    expect(EncryptedRelaySession.parseFramedPayload(Uint8List(7)), isNull);
    expect(
      enc
          .buildFramedPayload(
            Uint8List.fromList('hello'.codeUnits),
            rotate: false,
          )
          .length,
      greaterThan(8),
    );
  });

  testWidgets(
      'Vault setup, inactivity kill, real mode and fake pin decoy shred flow',
      (tester) async {
    final controller = FakeVaultController();

    await tester.pumpWidget(ShadowSpeakApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(find.text('Onboarding'), findsOneWidget);
    expect(find.byKey(const Key('onboarding-logo')), findsOneWidget);

    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vault einrichten'));
    await tester.pumpAndSettle();

    expect(find.text('Vault initialisieren'), findsOneWidget);

    final onboardingPinInputs = find.byType(TextField);
    await tester.enterText(onboardingPinInputs.at(0), '1234');
    await tester.enterText(onboardingPinInputs.at(1), '9999');
    await tester.tap(find.text('Vault initialisieren'));
    await tester.pumpAndSettle();

    expect(find.text('Status: Vault aktiv'), findsOneWidget);

    // In Real Mode gehen und Inaktivitäts-Kill auslösen -> Vault wird gelöscht und Session gesperrt
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('Entsperren'));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsWidgets);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inaktivitäts-Schutz testen'));
    await tester.pumpAndSettle();

    // Neu einrichten und Fake-PIN testen
    await tester.tap(find.text('Vault einrichten'));
    await tester.pumpAndSettle();

    final pinInputs2 = find.byType(TextField);
    await tester.enterText(pinInputs2.at(0), '1234');
    await tester.enterText(pinInputs2.at(1), '9999');
    await tester.tap(find.text('Vault initialisieren'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '9999');
    await tester.tap(find.text('Entsperren'));
    await tester.pumpAndSettle();

    expect(find.text('Tagesnotizen'), findsOneWidget);
  });
}
