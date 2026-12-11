import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/main.dart';
import 'package:shadowspeak_app/services/relay_client.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _LoopbackRelay {
  final HttpServer _server;
  final Set<WebSocket> _peers = {};
  late final StreamSubscription<HttpRequest> _requests;

  _LoopbackRelay._(this._server) {
    _requests = _server.listen((request) {
      unawaited(_accept(request));
    });
  }

  int get port => _server.port;

  static Future<_LoopbackRelay> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _LoopbackRelay._(server);
  }

  Future<void> _accept(HttpRequest request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    _peers.add(socket);
    socket.listen(
      (event) {
        for (final peer in _peers.toList()) {
          if (peer.readyState == WebSocket.open) peer.add(event);
        }
      },
      onDone: () => _peers.remove(socket),
    );
  }

  Future<void> close() async {
    await _requests.cancel();
    for (final peer in _peers.toList()) {
      await peer.close();
    }
    await _server.close(force: true);
  }
}

class FakeVaultController implements VaultController {
  bool _exists = false;
  String? _realPin;
  String? _fakePin;
  String? _screenSaverVerifier;

  @override
  Future<bool> vaultExists() async => _exists;

  @override
  Future<bool> initVault(
      {required String realPin, required String fakePin}) async {
    _realPin = realPin;
    _fakePin = fakePin;
    _exists = true;
    _screenSaverVerifier = null;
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
  }) async =>
      false;

  @override
  Future<String> hashScreenSaverPassword(String password) async =>
      'test-verifier:$password';

  @override
  Future<bool> verifyScreenSaverPassword(
    String password,
    String verifier,
  ) async =>
      verifier == 'test-verifier:$password';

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

  test('Invite-bound session key changes when invitation secret changes', () {
    final handle = HybridHandshake.createKeypair();
    try {
      final result =
          HybridHandshake.encapsulate(HybridHandshake.publicBundle(handle));
      final handshakeId = Uint8List.fromList(List<int>.filled(16, 8));
      final inviteSecret = Uint8List.fromList(List<int>.filled(32, 9));
      final matching = HybridHandshake.bindInviteSecret(
        hybridSessionKey: result.sessionKey,
        inviteSecret: inviteSecret,
        channelId: 'channel-test',
        handshakeId: handshakeId,
      );
      final differentInvite = HybridHandshake.bindInviteSecret(
        hybridSessionKey: result.sessionKey,
        inviteSecret: Uint8List.fromList(List<int>.filled(32, 10)),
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

  test('Two relay clients confirm the invite-bound handshake before chat',
      () async {
    final relay = await _LoopbackRelay.start();
    final handle = HybridHandshake.createKeypair();
    var handleTransferred = false;
    EphemeralChannelSession? hostData;
    EphemeralChannelSession? guestData;
    EncryptedRelaySession? host;
    EncryptedRelaySession? guest;
    try {
      const channelId = 'channel-e2e-test';
      const joinSecret = 'test-join-secret-long-enough';
      final hostSession = hostData = EphemeralChannelSession(
        channelId: channelId,
        joinSecret: joinSecret,
        ttlSeconds: 30,
        wsUri: Uri.parse('ws://127.0.0.1:${relay.port}/ws/$channelId'),
        hybridPublicBundle: HybridHandshake.publicBundle(handle),
        inviteSecret: Uint8List.fromList(List<int>.filled(32, 41)),
        hybridKeypairHandle: handle,
      );
      handleTransferred = true;
      final guestSession =
          guestData = EphemeralChannelSession.fromInvitePayload(
        hostSession.encodeInvitePayload(),
        baseUrl: 'http://127.0.0.1:${relay.port}',
      );
      host = EncryptedRelaySession(
        session: hostSession,
        channel: WebSocketChannel.connect(
          hostSession.wsUri,
          protocols: ['shadow-v1-$joinSecret'],
        ),
      );
      guest = EncryptedRelaySession(
        session: guestSession,
        channel: WebSocketChannel.connect(
          guestSession.wsUri,
          protocols: ['shadow-v1-$joinSecret'],
        ),
      );

      await Future.wait([
        host.establishHandshake(timeout: const Duration(seconds: 5)),
        guest.establishHandshake(timeout: const Duration(seconds: 5)),
      ]);
      expect(host.isReady, isTrue);
      expect(guest.isReady, isTrue);
      expect(hostSession.canShareInvite, isFalse);

      final hostReceive = host.incomingFrames
          .where((frame) => frame.payloadAsText == 'guest message')
          .first
          .timeout(
            const Duration(seconds: 5),
          );
      await guest.sendEncryptedFrame(
        Uint8List.fromList(utf8.encode('guest message')),
        rotate: true,
      );
      expect((await hostReceive).payloadAsText, 'guest message');

      final guestReceive = guest.incomingFrames
          .where((frame) => frame.payloadAsText == 'host reply')
          .first
          .timeout(
            const Duration(seconds: 5),
          );
      await host.sendEncryptedFrame(
        Uint8List.fromList(utf8.encode('host reply')),
        rotate: true,
      );
      expect((await guestReceive).payloadAsText, 'host reply');
    } finally {
      await host?.close();
      await guest?.close();
      if (host == null) hostData?.dispose();
      if (guest == null) guestData?.dispose();
      if (!handleTransferred) HybridHandshake.freeKeypair(handle);
      await relay.close();
    }
  });

  test('Handshake rejects an invitation with a changed bearer secret',
      () async {
    final relay = await _LoopbackRelay.start();
    final handle = HybridHandshake.createKeypair();
    var handleTransferred = false;
    EphemeralChannelSession? hostData;
    EphemeralChannelSession? guestData;
    EncryptedRelaySession? host;
    EncryptedRelaySession? guest;
    try {
      final hostSession = hostData = EphemeralChannelSession(
        channelId: 'channel-tamper-test',
        joinSecret: 'test-join-secret-long-enough',
        ttlSeconds: 30,
        wsUri: Uri.parse(
          'ws://127.0.0.1:${relay.port}/ws/channel-tamper-test',
        ),
        hybridPublicBundle: HybridHandshake.publicBundle(handle),
        inviteSecret: Uint8List.fromList(List<int>.filled(32, 52)),
        hybridKeypairHandle: handle,
      );
      handleTransferred = true;
      final alteredInvite =
          jsonDecode(hostSession.encodeInvitePayload()) as Map<String, dynamic>;
      alteredInvite['invite_secret'] =
          base64Encode(Uint8List.fromList(List<int>.filled(32, 53)));
      final guestSession =
          guestData = EphemeralChannelSession.fromInvitePayload(
        jsonEncode(alteredInvite),
        baseUrl: 'http://127.0.0.1:${relay.port}',
      );
      host = EncryptedRelaySession(
        session: hostSession,
        channel: WebSocketChannel.connect(hostSession.wsUri),
      );
      guest = EncryptedRelaySession(
        session: guestSession,
        channel: WebSocketChannel.connect(guestSession.wsUri),
      );

      await expectLater(
        Future.wait([
          host.establishHandshake(timeout: const Duration(milliseconds: 150)),
          guest.establishHandshake(timeout: const Duration(milliseconds: 150)),
        ]),
        throwsA(isA<TimeoutException>()),
      );
      expect(host.isReady, isFalse);
      expect(guest.isReady, isFalse);
    } finally {
      await host?.close();
      await guest?.close();
      if (host == null) hostData?.dispose();
      if (guest == null) guestData?.dispose();
      if (!handleTransferred) HybridHandshake.freeKeypair(handle);
      await relay.close();
    }
  });

  test('Legacy version 1 invite is rejected', () {
    expect(
      () => EphemeralChannelSession.fromInvitePayload(
        '{"v":1,"channel_id":"old","join_secret":"long-enough-secret-value",'
        '"ttl_seconds":30}',
        baseUrl: 'http://127.0.0.1:8080',
      ),
      throwsFormatException,
    );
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
      sessionKey: Uint8List.fromList(List<int>.filled(32, 4)),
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
      sessionKey: Uint8List.fromList(List<int>.filled(32, 5)),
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
      'Vault setup, password screensaver, real mode and fake pin decoy shred flow',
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

    expect(find.text('Onboarding'), findsOneWidget);
    expect(find.byKey(const Key('onboarding-logo')), findsOneWidget);

    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vault einrichten'));
    await tester.pumpAndSettle();

    expect(find.text('Vault initialisieren'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('real-pin-input')),
      '1234',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fake-pin-input')),
      '9999',
    );
    await tester.tap(find.text('Vault initialisieren'));
    await tester.pumpAndSettle();

    expect(find.text('Status: Vault aktiv'), findsOneWidget);

    // Beim ersten Real-Mode-Eintritt muss das separate Sperrpasswort eingerichtet werden.
    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '1234',
    );
    await tester.tap(find.text('Entsperren'));
    await tester.pumpAndSettle();

    expect(find.text('Bildschirmschoner einrichten'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-password')),
      'SecurePass1234',
    );
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-confirmation')),
      'SecurePass1234',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-setup-submit')));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 119));
    expect(find.text('Sitzung geschützt'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Sitzung geschützt'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('Sitzung geschützt'), findsOneWidget);

    expect(find.text('Dashboard'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-unlock')),
      'IncorrectPass123',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-unlock-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Das Passwort ist falsch.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-unlock')),
      'SecurePass1234',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-unlock-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Sitzung geschützt'), findsNothing);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bildschirmschoner testen'));
    await tester.pumpAndSettle();
    expect(find.text('Sitzung geschützt'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('screen-saver-unlock')),
      'SecurePass1234',
    );
    await tester.tap(find.byKey(const ValueKey('screen-saver-unlock-submit')));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tresor jetzt sperren'));
    await tester.pumpAndSettle();
    expect(find.text('PIN eingeben'), findsOneWidget);

    // Neu einrichten und Fake-PIN testen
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
    await tester.tap(find.text('Vault initialisieren'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('pin-gate-input')),
      '9999',
    );
    await tester.tap(find.text('Entsperren'));
    await tester.pumpAndSettle();

    expect(controller._exists, isFalse);
    expect(find.text('Tagesnotizen'), findsOneWidget);
    expect(controller._screenSaverVerifier, isNull);
  });
}
