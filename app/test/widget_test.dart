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

class FakeVaultController implements VaultController, VaultV3Initializer {
  @override
  Future<String?> exportEncryptedBackup({
    required String passphrase,
  }) async =>
      null;

  @override
  Future<bool> rekeyVault({
    required String currentRealPin,
    required String newRealPin,
    String decoyPin = '',
  }) async =>
      false;

  bool _exists = false;
  String? _realPin;
  String? _fakePin;
  String? _screenSaverVerifier;

  String get screenSaverNumericVerifierPrefix => 'numeric-v1';

  // Ausschließlich für Tests: einen neuen Setup-Durchlauf simulieren.
  // Das verändert keine produktive Vault-Implementierung.
  void resetForTest() {
    _exists = false;
    _realPin = null;
    _fakePin = null;
    _screenSaverVerifier = null;
  }

  @override
  Future<bool> vaultExists() async => _exists;

  @override
  Future<VaultFormat> vaultStatus() async =>
      _exists ? VaultFormat.v2 : VaultFormat.none;

  @override
  Future<bool> migrateVault({
    required String realPin,
    required String fakePin,
  }) async =>
      false;

  @override
  Future<void> activatePanicGuard() async {}

  @override
  Future<VaultV3InitResult> initV3Vault({
    required String realPin,
    required String decoyPin,
    required Uint8List payload,
  }) async {
    if (_exists) return VaultV3InitResult.alreadyExists;

    if (realPin.length < 4 ||
        decoyPin.length < 4 ||
        realPin == decoyPin ||
        payload.isEmpty) {
      throw ArgumentError('Ungültige Test-V3-Initialisierung.');
    }

    _realPin = realPin;
    _fakePin = decoyPin;
    _exists = true;
    _screenSaverVerifier = null;

    return VaultV3InitResult.created;
  }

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
  Future<List<int>?> importEncryptedBackup({
    required String passphrase,
    required List<int> containerBytes,
  }) async =>
      null;

  @override
  Future<void> triggerPanicWipe() async {}

  @override
  Future<PinMode> verifyPin(String pin) async {
    if (!_exists) return PinMode.invalid;
    if (pin == _realPin) return PinMode.real;
    if (pin == _fakePin) {
      // Die Tarn-PIN öffnet nur den Decoy-Modus.
      // Der echte Tresor bleibt vollständig erhalten.
      return PinMode.decoy;
    }
    return PinMode.invalid;
  }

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
  var storedScreensaverTimeout = 120;

  setUp(() {
    storedScreensaverTimeout = 120;
  });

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

    // Native PrivacyBridge-Aufrufe im Widget-Test simulieren.
    const privacyChannel = MethodChannel('shadowspeak/privacy');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacyChannel, (call) async {
      switch (call.method) {
        case 'loadScreenshotProtection':
          return true;
        case 'storeScreenshotProtection':
          return true;
        case 'loadScreensaverTimeout':
          return storedScreensaverTimeout;
        case 'storeScreensaverTimeout':
          final seconds =
              (call.arguments as Map<dynamic, dynamic>?)?['seconds'];
          if (seconds is! int || !{0, 30, 60, 300, 900}.contains(seconds)) {
            throw PlatformException(
              code: 'invalid_preference',
              message: 'Ungültiger Timeout.',
            );
          }
          storedScreensaverTimeout = seconds;
          return true;
        case 'setSecureMode':
        case 'deleteIdentitySeed':
        case 'storeIdentitySeed':
          return true;
        case 'loadIdentitySeed':
          return null;
        default:
          return null;
      }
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
      'Vault setup, password screensaver, real mode and fake pin decoy preserves vault',
      (tester) async {
    final controller = FakeVaultController();
    const privacyChannel = MethodChannel('shadowspeak/privacy');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacyChannel, (call) async {
      switch (call.method) {
        case 'loadScreenshotProtection':
          return true;
        case 'storeScreenshotProtection':
          return true;
        case 'loadScreensaverTimeout':
          return storedScreensaverTimeout;
        case 'storeScreensaverTimeout':
          final seconds =
              (call.arguments as Map<dynamic, dynamic>?)?['seconds'];
          if (seconds is! int || !{0, 30, 60, 300, 900}.contains(seconds)) {
            throw PlatformException(
              code: 'invalid_preference',
              message: 'Ungültiger Timeout.',
            );
          }
          storedScreensaverTimeout = seconds;
          return true;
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

    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(EpokaApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();

    expect(find.text('Dein privater Messenger'), findsOneWidget);
    expect(find.byKey(const Key('onboarding-logo')), findsOneWidget);

    await tester.tap(find.text('Weiter'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.tap(find.text('Weiter'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.tap(find.text('Los geht\'s'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    // "Los geht's" öffnet direkt die Tresor-Einrichtung.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    // Die Setup-Seite muss mit beiden PIN-Feldern und dem
    // tatsächlichen Einrichtungsbutton sichtbar sein.
    expect(
      find.byKey(const ValueKey('real-pin-input')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('fake-pin-input')),
      findsOneWidget,
    );
    expect(
      find.text('Persönlichen Tresor einrichten'),
      findsOneWidget,
    );

    // Erst jetzt dürfen die PIN-Eingabefelder vorhanden sein.
    expect(
      find.byKey(const ValueKey('real-pin-input')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('fake-pin-input')),
      findsOneWidget,
    );
    expect(
      find.text('Persönlichen Tresor einrichten'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('real-pin-input')),
      '5831',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fake-pin-input')),
      '9472',
    );
    await tester.tap(find.text('Persönlichen Tresor einrichten'));

    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Dein Tresor ist bereit.').evaluate().isNotEmpty) {
        break;
      }
    }

    expect(find.text('Dein Tresor ist bereit.'), findsOneWidget);
    expect(find.text('Weiter zu Epoka'), findsOneWidget);

    await tester.tap(find.text('Weiter zu Epoka'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Vault aktiv').evaluate().isNotEmpty) {
        break;
      }
    }

    expect(find.text('Vault aktiv'), findsOneWidget);

    // Der Willkommensdialog ist verpflichtend und blockiert
    // Eingaben im darunterliegenden PIN-Gate.
    expect(find.text('Verstanden'), findsOneWidget);
    await tester.tap(find.text('Verstanden'));
    await tester.pump(const Duration(milliseconds: 100));

    // First real-mode entry requires screensaver setup.
    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '5831',
    );
    await tester.tap(find.text('Anmelden'));

    // Das PIN-Gate besitzt eine dauerhaft wiederholende Logo-Animation.
    // Deshalb kein pumpAndSettle(), sondern begrenztes asynchrones Warten.
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));

      final hasSetup = find.text('Code festlegen').evaluate().isNotEmpty;
      final hasLoadError =
          find.text('Sicherer Zugriff nicht verfügbar').evaluate().isNotEmpty;

      if (hasSetup || hasLoadError) break;
    }

    expect(
      find.text('Code festlegen'),
      findsOneWidget,
      reason: 'Screensaver-Setup wird nach PIN-Entsperren erwartet, '
          'Das Screensaver-Setup sollte nach dem Entsperren sichtbar sein.',
    );

    // Das aktuelle Screensaver-Setup verwendet ein Taschenrechner-Tastenfeld.
    Future<void> enterCalculatorCode(String code) async {
      for (final digit in code.split('')) {
        await tester.tap(find.text(digit).last);
        await tester.pump();
      }
    }

    // Timeout über die echte Einstellungsoberfläche ändern.
    Future<void> selectScreensaverTimeout(String option) async {
      await tester.tap(find.text('Einstellungen').last);
      await tester.pumpAndSettle();

      final timeoutTile = find.text('Bildschirmschoner-Timeout').first;
      await tester.ensureVisible(timeoutTile);
      await tester.pumpAndSettle();
      await tester.tap(timeoutTile);
      await tester.pumpAndSettle();

      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.dashboard_outlined));
      await tester.pumpAndSettle();
    }

    // Fünf Ziffern reichen nicht aus: Weiter muss deaktiviert bleiben.
    await enterCalculatorCode('12345');

    expect(
      find.widgetWithText(FilledButton, 'Weiter'),
      findsNothing,
      reason:
          'Bei einem fünfstelligen Code darf der Weiter-Button nicht erscheinen.',
    );

    // Zurücksetzen und einen gültigen sechsstelligen Code eingeben.
    await tester.tap(find.text('AC').last);
    await enterCalculatorCode('123456');

    final validCodeSubmit = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Weiter'),
    );
    expect(
      validCodeSubmit.onPressed,
      isNotNull,
      reason: 'Ein sechsstelliger Code muss akzeptiert werden.',
    );

    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    expect(find.text('Code bestätigen'), findsOneWidget);

    // Den Code im zweiten Schritt erneut eingeben.
    await enterCalculatorCode('123456');

    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Speichern'),
    );
    expect(
      saveButton.onPressed,
      isNotNull,
      reason: 'Übereinstimmende Codes müssen gespeichert werden können.',
    );

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    // Navigate to chat.
    await tester.tap(find.text('Chat').last);
    await tester.pumpAndSettle();
    expect(find.text('Dein sicherer Raum'), findsOneWidget);

    // Neue Chat-Übersicht und vorbereiteter Gruppenchat.
    expect(find.text('Unterhaltungen'), findsOneWidget);
    expect(find.text('Gruppen'), findsOneWidget);
    expect(
      find.textContaining(
        'Gruppennachrichten bleiben bis zur vollständigen MLS-Integration gesperrt.',
      ),
      findsOneWidget,
      reason:
          'Gruppennachrichten dürfen vor der MLS-Integration nicht verfügbar sein.',
    );
    expect(
      find.textContaining('Noch keine verifizierten Kontakte'),
      findsOneWidget,
    );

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
      find.text('Speichern'),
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
    expect(find.text('Rechnen leicht gemacht'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Rechnen leicht gemacht'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('Rechnen leicht gemacht'), findsOneWidget);

    // Wrong password is rejected.
    await enterCalculatorCode('654321');
    await tester.pumpAndSettle();
    expect(find.text('Das Passwort ist falsch.'), findsOneWidget);

    // Correct password dismisses the screensaver.
    await tester.tap(find.text('AC').last);
    await tester.pump();
    await enterCalculatorCode('123456');
    await tester.pumpAndSettle();
    expect(find.text('Rechnen leicht gemacht'), findsNothing);

    // Lifecycle-Test 1: Die vollständige Hintergrundzeit zählt.
    await selectScreensaverTimeout('30 Sekunden');

    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.paused,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 31));

    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      if (find.byKey(const ValueKey('pin-gate-input')).evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(
      find.byKey(const ValueKey('pin-gate-input')),
      findsOneWidget,
      reason: 'Nach 31 Sekunden im Hintergrund muss der gesamte Vault '
          'direkt bei Rückkehr gesperrt sein.',
    );
    expect(
      find.text('Rechnen leicht gemacht'),
      findsNothing,
      reason: 'Der Screensaver darf die vollständige Vault-Sperre '
          'nicht ersetzen.',
    );

    // Für den nächsten Lifecycle-Test erneut mit der echten PIN anmelden.
    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '5831',
    );
    await tester.tap(find.text('Anmelden'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('pin-gate-input')),
      findsNothing,
      reason:
          'Nach korrekter PIN darf das PIN-Gate nicht mehr angezeigt werden.',
    );

    expect(
      find.byType(NavigationBar),
      findsOneWidget,
      reason: 'Nach korrekter PIN muss der echte Real-Mode geöffnet sein.',
    );

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
      reason: 'Nach dem Login muss das Dashboard ausgewählt sein.',
    );

    // Lifecycle-Test 2: Nach 20 Sekunden Hintergrund bleiben 10 Sekunden.
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.paused,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));

    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 9));

    expect(
      find.text('Rechnen leicht gemacht'),
      findsNothing,
      reason: 'Nach insgesamt 29 Sekunden darf der 30-Sekunden-Timeout '
          'noch nicht ausgelöst haben.',
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(
      find.text('Rechnen leicht gemacht'),
      findsOneWidget,
      reason: 'Die verbleibende Sekunde muss den Screensaver auslösen.',
    );

    await enterCalculatorCode('123456');
    await tester.pumpAndSettle();
    expect(find.text('Rechnen leicht gemacht'), findsNothing);

    // Lifecycle-Test 3: Timeout "Aus" deaktiviert die automatische Sperre.
    await selectScreensaverTimeout('Aus');
    await tester.pump(const Duration(seconds: 120));
    await tester.pumpAndSettle();

    expect(
      find.text('Rechnen leicht gemacht'),
      findsNothing,
      reason: 'Bei deaktiviertem Timeout darf der Screensaver nicht '
          'automatisch erscheinen.',
    );

    // Manual screensaver simulation.
    await tester.tap(find.byTooltip('Menü öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bildschirmschoner testen'));
    await tester.pumpAndSettle();
    expect(find.text('Rechnen leicht gemacht'), findsOneWidget);

    await enterCalculatorCode('123456');
    await tester.pumpAndSettle();
    expect(find.text('Rechnen leicht gemacht'), findsNothing);

    // Lock from menu.
    await tester.tap(find.byTooltip('Menü öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tresor jetzt sperren'));
    // Der Sperrvorgang kann eine dauerhaft laufende Animation hinterlassen.
    // Deshalb gezielt pumpen, statt auf vollständige Ruhe zu warten.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('pin-gate-input')), findsOneWidget);

    // Re-init and test fake pin.
    // Der Test simuliert hier ausdrücklich einen zurückgesetzten Test-Vault.
    controller.resetForTest();
    await tester.tap(find.text('Vault neu initialisieren'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('real-pin-input')),
      '5831',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fake-pin-input')),
      '9472',
    );
    await tester.tap(find.text('Persönlichen Tresor einrichten'));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Dein Tresor ist bereit.').evaluate().isNotEmpty) break;
    }
    expect(find.text('Dein Tresor ist bereit.'), findsOneWidget);
    await tester.tap(find.text('Weiter zu Epoka'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const ValueKey('pin-gate-input')).evaluate().isNotEmpty) {
        break;
      }
    }

    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '9472',
    );
    await tester.tap(find.text('Anmelden'));
    await tester.pumpAndSettle();

    expect(controller._exists, isTrue,
        reason: 'Die Tarn-PIN darf den echten Tresor nicht löschen.');
    expect(find.text('Tagesnotizen'), findsOneWidget);
    expect(controller._screenSaverVerifier, isNull);
  });
}
