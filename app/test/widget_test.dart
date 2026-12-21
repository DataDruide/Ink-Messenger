import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/main.dart';
import 'package:shadowspeak_app/services/relay_client.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';

// ---------------------------------------------------------------------------
// Fake vault controller
// ---------------------------------------------------------------------------

class FakeVaultController implements VaultController {
  bool _exists = false;
  String? _realPin;
  String? _fakePin;
  String? _screenSaverVerifier;

  String get screenSaverNumericVerifierPrefix => 'numeric-v1';

  @override
  Future<bool> vaultExists() async => _exists;

  @override
  Future<bool> initVault({
    required String realPin,
    required String fakePin,
  }) async {
    if (realPin.length < 4 || fakePin.length < 4) return false;
    _realPin = realPin;
    _fakePin = fakePin;
    _exists = true;
    _screenSaverVerifier = null;
    return true;
  }

  @override
  Future<void> triggerPanicWipe() async {}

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
  }) async =>
      false;

  @override
  Future<String> hashScreenSaverPassword(String password) async =>
      'numeric-v1:test-verifier:$password';

  @override
  Future<bool> verifyScreenSaverPassword(
    String password,
    String verifier,
  ) async =>
      verifier == 'numeric-v1:test-verifier:$password';

  @override
  Future<String?> loadScreenSaverVerifier() async => _screenSaverVerifier;

  @override
  Future<void> storeScreenSaverVerifier(String verifier) async {
    _screenSaverVerifier = verifier;
  }

  @override
  Future<void> deleteScreenSaverVerifier() async {
    _screenSaverVerifier = null;
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Erzeugt einen deterministischen Base64-Seed aus 32 Bytes.
/// Entspricht dem Format, das `PrivacyBridge.createIdentitySeed()` liefert.
String _testSeed(String label) {
  final bytes = List<int>.generate(
    32,
    (i) => (label.hashCode + i * 31) & 0xFF,
  );
  return base64Encode(bytes);
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory' ||
          call.method == 'getApplicationDocumentsDirectory') {
        final dir = await Directory.systemTemp.createTemp('shadowspeak_ss_');
        return dir.path;
      }
      if (call.method == 'getTemporaryDirectory') {
        return Directory.systemTemp.path;
      }
      return null;
    });
  });

  // -------------------------------------------------------------------------
  // Signal / Hybrid unit tests
  // -------------------------------------------------------------------------

  test('Hybrid keypair creation exposes a 1600-byte public bundle', () {
    final handle = HybridHandshake.createKeypair();
    try {
      final bundle = HybridHandshake.publicBundleOf(handle);
      expect(bundle.length, 1600);
    } finally {
      HybridHandshake.freeKeypair(handle);
    }
  });

  test('Hybrid encapsulate/decapsulate produces matching session keys', () {
    final bobHandle = HybridHandshake.createKeypair();
    try {
      final bobBundle = HybridHandshake.publicBundleOf(bobHandle);
      final aliceResult = HybridHandshake.encapsulate(bobBundle);
      final bobSession =
          HybridHandshake.decapsulate(bobHandle, aliceResult.handshake);
      expect(aliceResult.sessionKey, bobSession);
      expect(aliceResult.sessionKey.length, 32);
      bobSession.fillRange(0, bobSession.length, 0);
    } finally {
      HybridHandshake.freeKeypair(bobHandle);
    }
  });

  test('Invite-bound session key changes when invitation secret changes', () {
    final handle = HybridHandshake.createKeypair();
    try {
      final result =
          HybridHandshake.encapsulate(HybridHandshake.publicBundleOf(handle));
      final handshakeId = Uint8List(16)..fillRange(0, 16, 8);
      final inviteSecret = Uint8List(32)..fillRange(0, 32, 9);
      final matching = HybridHandshake.bindInviteSecret(
        hybridSessionKey: result.sessionKey,
        inviteSecret: inviteSecret,
        channelId: 'channel-test',
        handshakeId: handshakeId,
      );
      final differentInvite = HybridHandshake.bindInviteSecret(
        hybridSessionKey: result.sessionKey,
        inviteSecret: Uint8List(32)..fillRange(0, 32, 10),
        channelId: 'channel-test',
        handshakeId: handshakeId,
      );
      expect(matching, isNot(equals(differentInvite)));
      result.sessionKey.fillRange(0, result.sessionKey.length, 0);
      matching.fillRange(0, matching.length, 0);
      differentInvite.fillRange(0, differentInvite.length, 0);
    } finally {
      HybridHandshake.freeKeypair(handle);
    }
  });

  // -------------------------------------------------------------------------
  // Signal protocol unit tests
  // -------------------------------------------------------------------------

  test('SignalProtocol derives distinct 33-byte identities', () {
    final a = SignalProtocol.identityPublic(_testSeed('alpha'));
    final b = SignalProtocol.identityPublic(_testSeed('beta'));
    expect(a.length, 33);
    expect(b.length, 33);
    expect(a, isNot(equals(b)));
  });

  test('Signal endpoints complete PQXDH prekey handshake', () {
    final alice = SignalProtocol.create(_testSeed('alice'));
    final bob = SignalProtocol.create(_testSeed('bob'));
    try {
      alice.pinPeerIdentity(bob.identity);
      bob.pinPeerIdentity(alice.identity);

      // Exchange bundles.
      alice.initiate(bob.bundle, bob.identity);
      bob.initiate(alice.bundle, alice.identity);

      final ciphertext = alice.encrypt(Uint8List.fromList(utf8.encode('hi')));
      final decrypted = bob.decrypt(ciphertext);
      expect(utf8.decode(decrypted.plaintext), 'hi');
      expect(decrypted.peerIdentity, alice.identity);
      decrypted.plaintext.fillRange(0, decrypted.plaintext.length, 0);
      decrypted.peerIdentity.fillRange(0, decrypted.peerIdentity.length, 0);
      ciphertext.fillRange(0, ciphertext.length, 0);
    } finally {
      alice.dispose();
      bob.dispose();
    }
  });

  // -------------------------------------------------------------------------
  // Ratchet unit tests
  // -------------------------------------------------------------------------

  test('Session key ratchet advances keys without reuse', () {
    final initial = Uint8List(32)..fillRange(0, 32, 7);
    final next = ratchetRelaySessionKey(initial);
    expect(next.length, 32);
    expect(next, isNot(equals(initial)));
  });

  // -------------------------------------------------------------------------
  // Legacy invite rejection
  // -------------------------------------------------------------------------

  test('Legacy version 1 invite is rejected', () {
    expect(
      () => EphemeralChannelSession.fromInvitePayload(
        '{"v":1,"channel_id":"old","join_secret":"long-enough-secret-value",'
        '"ttl_seconds":30}',
        baseUrl: 'http://127.0.0.1:8080',
        identitySeed: _testSeed('test'),
        expectedPeerIdentity: Uint8List(33),
      ),
      throwsFormatException,
    );
  });

  test('Invite with mismatched signal identity is rejected', () {
    final alice = SignalProtocol.create(_testSeed('alice-invite'));
    try {
      final otherIdentity = Uint8List(33)..fillRange(0, 33, 0xAB);
      final relay = RelayClient(baseUrl: 'http://127.0.0.1:8080');
      final invite = relay.buildSession(
        channelId: 'chan-invite',
        joinSecret: 'join-secret-long-enough-1',
        ttlSeconds: 45,
        signalBundle: alice.bundle,
        expectedPeerIdentity: alice.identity,
        signalEndpoint: alice,
        signalInvitationOwner: true,
      );
      final payload = invite.encodeInvitePayload();
      expect(
        () => EphemeralChannelSession.fromInvitePayload(
          payload,
          baseUrl: 'http://127.0.0.1:8080',
          identitySeed: _testSeed('alice-invite'),
          expectedPeerIdentity: otherIdentity,
        ),
        throwsFormatException,
      );
      invite.dispose();
    } finally {
      alice.dispose();
    }
  });

  // -------------------------------------------------------------------------
  // Relay integration: full PQXDH handshake over loopback
  // -------------------------------------------------------------------------

  // -------------------------------------------------------------------------
  // Widget test: onboarding → vault setup → real mode
  // -------------------------------------------------------------------------

  testWidgets(
      'Vault setup, password screensaver, real mode and fake pin decoy shred',
      (tester) async {
    final controller = FakeVaultController();
    const privacyChannel = MethodChannel('shadowspeak/privacy');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacyChannel, (call) async {
      switch (call.method) {
        case 'loadIdentitySeed':
          return null;
        case 'storeIdentitySeed':
          return (call.arguments as Map<Object?, Object?>)['seed'];
        case 'deleteIdentitySeed':
        case 'setSecureMode':
        case 'clearClipboard':
        case 'excludeFromBackup':
          return true;
        default:
          return null;
      }
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(privacyChannel, null);
    });

    await tester.pumpWidget(ShadowSpeakApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(find.text('Willkommen'), findsOneWidget);
    expect(find.byKey(const Key('onboarding-logo')), findsOneWidget);

    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Los geht\'s'));
    await tester.pumpAndSettle();

    expect(find.text('Tresor einrichten'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('real-pin-input')),
      '1234',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fake-pin-input')),
      '9999',
    );
    await tester.tap(find.text('Tresor einrichten'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Schutz ist eingerichtet').evaluate().isNotEmpty) break;
    }

    expect(find.text('Schutz ist eingerichtet'), findsOneWidget);
    await tester.tap(find.text('Weiter'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Status: Vault aktiv').evaluate().isNotEmpty) break;
    }

    expect(find.text('Status: Vault aktiv'), findsOneWidget);

    // First real-mode entry requires screensaver setup.
    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '1234',
    );
    await tester.tap(find.text('Anmelden'));
    await tester.pumpAndSettle();

    // Der RealModeScreen lädt beim Init asynchron Kontakte und den
    // Screensaver-Verifier. Warte bis zu 2.5s, bis der Setup-Screen
    // (oder ein Fehlerzustand) sichtbar ist.
    for (var i = 0; i < 50; i++) {
      final hasSetup =
          find.text('Bildschirmschoner einrichten').evaluate().isNotEmpty;
      final hasLoadError =
          find.text('Sicherer Zugriff nicht verfügbar').evaluate().isNotEmpty;
      if (hasSetup || hasLoadError) break;
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(
      find.text('Bildschirmschoner einrichten'),
      findsOneWidget,
      reason: 'Screensaver-Setup wird nach PIN-Entsperren erwartet, '
          'Das Screensaver-Setup sollte nach dem Entsperren sichtbar sein.',
    );

    // Reject short password.
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-password')),
      '12345',
    );
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-confirmation')),
      '12345',
    );
    final shortCodeSubmit = tester.widget<FilledButton>(
      find.byKey(const ValueKey('screen-saver-setup-submit')),
    );
    expect(
      shortCodeSubmit.onPressed,
      isNull,
      reason:
          'Ein zu kurzer Bildschirmschoner-Code darf nicht abgesendet werden.',
    );
    expect(
      find.text('Verwende 6 bis 12 Ziffern (0-9).'),
      findsNothing,
      reason:
          'Die UI blockiert den ungültigen Code bereits vor dem Controller.',
    );

    // Digits-only formatter strips letters.
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-password')),
      '12ab3456',
    );
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-confirmation')),
      '12ab3456',
    );
    await tester.pump();

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('screen-saver-password')),
          )
          .controller!
          .text,
      '123456',
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('screen-saver-confirmation')),
          )
          .controller!
          .text,
      '123456',
      reason: 'Das Bestätigungsfeld muss ebenfalls sechs Ziffern enthalten.',
    );

    final validCodeSubmit = tester.widget<FilledButton>(
      find.byKey(const ValueKey('screen-saver-setup-submit')),
    );
    expect(
      validCodeSubmit.onPressed,
      isNotNull,
      reason:
          'Bei zwei übereinstimmenden sechsstelligen Codes muss Speichern aktiv sein.',
    );

    await tester.tap(find.byKey(const ValueKey('screen-saver-setup-submit')));
    await tester.pumpAndSettle();

    // Navigate to chat.
    await tester.tap(find.text('Chat').last);
    await tester.pumpAndSettle();
    expect(find.text('Dein sicherer Raum'), findsOneWidget);
    expect(find.byTooltip('Menü öffnen'), findsOneWidget);

    await tester.tap(find.byTooltip('Menü öffnen'));
    await tester.pumpAndSettle();
    expect(find.text('Neuen geheimen Chat starten'), findsOneWidget);
    expect(find.text('Einladungscode annehmen'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(
      find.text('Neuen geheimen Chat starten'),
      findsNothing,
      reason:
          'Das Popup-Menü muss vor dem Wechsel zu Einstellungen geschlossen sein.',
    );
    expect(
      find.text('Einladungscode annehmen'),
      findsNothing,
      reason: 'Die Menüeinträge dürfen nach Escape nicht mehr sichtbar sein.',
    );

    // Settings: Setup-Overlay muss nach erfolgreichem Speichern verschwunden sein.
    expect(
      find.byKey(const ValueKey('screen-saver-setup-submit')),
      findsNothing,
      reason:
          'Das Bildschirmschoner-Setup darf nach dem Speichern nicht mehr blockieren.',
    );

    await tester.tap(find.text('Einstellungen').last);
    await tester.pumpAndSettle();

    final settingsNavigation = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(
      settingsNavigation.selectedIndex,
      3,
      reason: 'Der Einstellungs-Tab muss tatsächlich ausgewählt sein.',
    );

    // Epoch-Rotation ist direkt in den Einstellungen erreichbar.
    final epochRotation = find.text('Epoch-Rotation').first;
    await tester.ensureVisible(epochRotation);
    await tester.pumpAndSettle();
    await tester.tap(epochRotation);
    await tester.pumpAndSettle();

    expect(find.text('Schlüsselrotation deaktivieren?'), findsOneWidget);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
            find.ancestor(
              of: find.text('Epoch-Rotation').first,
              matching: find.byType(SwitchListTile),
            ),
          )
          .value,
      isTrue,
    );

    await tester.tap(find.text('Epoch-Rotation').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deaktivieren'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.dashboard_outlined));
    await tester.pumpAndSettle();

    // Inactivity triggers screensaver.
    await tester.pump(const Duration(seconds: 119));
    expect(find.text('Sitzung geschützt'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Sitzung geschützt'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('Sitzung geschützt'), findsOneWidget);

    // Wrong password is rejected.
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-unlock')),
      '654321',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-unlock-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Das Passwort ist falsch.'), findsOneWidget);

    // Correct password dismisses the screensaver.
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-unlock')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-unlock-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Sitzung geschützt'), findsNothing);

    // Manual screensaver simulation.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bildschirmschoner testen'));
    await tester.pumpAndSettle();
    expect(find.text('Sitzung geschützt'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-unlock')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-unlock-submit')));
    await tester.pumpAndSettle();

    // Lock from menu.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tresor jetzt sperren'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pin-gate-input')), findsOneWidget);

    // Re-init and test fake pin.
    await tester.tap(find.text('Vault neu initialisieren'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('real-pin-input')),
      '1234',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fake-pin-input')),
      '9999',
    );
    await tester.tap(find.text('Tresor einrichten'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Schutz ist eingerichtet').evaluate().isNotEmpty) break;
    }
    expect(find.text('Schutz ist eingerichtet'), findsOneWidget);
    await tester.tap(find.text('Weiter'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const ValueKey('pin-gate-input')).evaluate().isNotEmpty) {
        break;
      }
    }

    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '9999',
    );
    await tester.tap(find.text('Anmelden'));
    await tester.pumpAndSettle();

    expect(controller._exists, isFalse);
    expect(find.text('Tagesnotizen'), findsOneWidget);
    expect(controller._screenSaverVerifier, isNull);
  });
}
