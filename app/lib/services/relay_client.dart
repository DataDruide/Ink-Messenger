import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:web_socket_channel/web_socket_channel.dart';

Uint8List _secureRandomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

typedef _SessionEncryptNative = Int32 Function(
  Pointer<Uint8> sessionKey,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  Uint32 plaintextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _SessionEncryptDart = int Function(
  Pointer<Uint8> sessionKey,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  int plaintextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _SessionDecryptNative = Int32 Function(
  Pointer<Uint8> sessionKey,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  Uint32 ciphertextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _SessionDecryptDart = int Function(
  Pointer<Uint8> sessionKey,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  int ciphertextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _SessionRatchetNative = Int32 Function(
  Pointer<Uint8> currentKey,
  Pointer<Uint8> nextKeyOutput,
  Uint32 nextKeyCapacity,
);
typedef _SessionRatchetDart = int Function(
  Pointer<Uint8> currentKey,
  Pointer<Uint8> nextKeyOutput,
  int nextKeyCapacity,
);

typedef _HybridCreateNative = Uint64 Function();
typedef _HybridCreateDart = int Function();
typedef _HybridFreeNative = Void Function(Uint64 handle);
typedef _HybridFreeDart = void Function(int handle);
typedef _HybridPublicNative = Int32 Function(
  Uint64 handle,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
);
typedef _HybridPublicDart = int Function(
  int handle,
  Pointer<Uint8> output,
  int outputCapacity,
);
typedef _HybridEncapsulateNative = Int32 Function(
  Pointer<Uint8> peerBundle,
  Uint32 peerBundleLen,
  Pointer<Uint8> handshakeOutput,
  Uint32 handshakeCapacity,
  Pointer<Uint8> sessionOutput,
  Uint32 sessionCapacity,
  Pointer<Uint32> handshakeLenOutput,
);
typedef _HybridEncapsulateDart = int Function(
  Pointer<Uint8> peerBundle,
  int peerBundleLen,
  Pointer<Uint8> handshakeOutput,
  int handshakeCapacity,
  Pointer<Uint8> sessionOutput,
  int sessionCapacity,
  Pointer<Uint32> handshakeLenOutput,
);
typedef _HybridDecapsulateNative = Int32 Function(
  Uint64 handle,
  Pointer<Uint8> handshake,
  Uint32 handshakeLen,
  Pointer<Uint8> sessionOutput,
  Uint32 sessionCapacity,
);
typedef _HybridDecapsulateDart = int Function(
  int handle,
  Pointer<Uint8> handshake,
  int handshakeLen,
  Pointer<Uint8> sessionOutput,
  int sessionCapacity,
);
typedef _HybridBindInviteNative = Int32 Function(
  Pointer<Uint8> hybridSessionKey,
  Pointer<Uint8> inviteSecret,
  Pointer<Utf8> channelId,
  Pointer<Uint8> handshakeId,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
);
typedef _HybridBindInviteDart = int Function(
  Pointer<Uint8> hybridSessionKey,
  Pointer<Uint8> inviteSecret,
  Pointer<Utf8> channelId,
  Pointer<Uint8> handshakeId,
  Pointer<Uint8> output,
  int outputCapacity,
);

class HybridHandshake {
  static DynamicLibrary? _library;
  static late final _HybridCreateDart _create;
  static late final _HybridFreeDart _free;
  static late final _HybridPublicDart _publicBundle;
  static late final _HybridEncapsulateDart _encapsulate;
  static late final _HybridDecapsulateDart _decapsulate;
  static late final _HybridBindInviteDart _bindInviteSecret;

  static void _open() {
    if (_library != null) return;
    DynamicLibrary? loaded;
    if (Platform.isAndroid) {
      for (final name in const [
        'libshadowspeak_core.so',
        'shadowspeak_core.so',
      ]) {
        try {
          loaded = DynamicLibrary.open(name);
          break;
        } catch (_) {}
      }
    } else if (Platform.isIOS) {
      for (final loader in <DynamicLibrary Function()>[
        () => DynamicLibrary.open('Runner.debug.dylib'),
        () => DynamicLibrary.executable(),
        () => DynamicLibrary.process(),
        () => DynamicLibrary.open('libshadowspeak_core.dylib'),
      ]) {
        try {
          final candidate = loader();
          candidate.lookupFunction<_HybridCreateNative, _HybridCreateDart>(
              'shadowspeak_hybrid_create_keypair');
          loaded = candidate;
          break;
        } catch (_) {}
      }
    } else {
      final candidates = <String>[
        p.normalize(p.join(
          Directory.current.path,
          '../target/debug/libshadowspeak_core.dylib',
        )),
        p.normalize(p.join(
          Directory.current.path,
          'target/debug/libshadowspeak_core.dylib',
        )),
        '/Users/marcelzimmermann/shadowspeak/target/debug/libshadowspeak_core.dylib',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          loaded = DynamicLibrary.open(path);
          break;
        }
      }
    }
    if (loaded == null) {
      throw StateError(
        'Native hybride Verschlüsselungsbibliothek nicht gefunden.',
      );
    }
    _create = loaded.lookupFunction<_HybridCreateNative, _HybridCreateDart>(
      'shadowspeak_hybrid_create_keypair',
    );
    _free = loaded.lookupFunction<_HybridFreeNative, _HybridFreeDart>(
      'shadowspeak_hybrid_free_keypair',
    );
    _publicBundle =
        loaded.lookupFunction<_HybridPublicNative, _HybridPublicDart>(
      'shadowspeak_hybrid_public_bundle',
    );
    _encapsulate =
        loaded.lookupFunction<_HybridEncapsulateNative, _HybridEncapsulateDart>(
      'shadowspeak_hybrid_encapsulate',
    );
    _decapsulate =
        loaded.lookupFunction<_HybridDecapsulateNative, _HybridDecapsulateDart>(
      'shadowspeak_hybrid_decapsulate',
    );
    _bindInviteSecret =
        loaded.lookupFunction<_HybridBindInviteNative, _HybridBindInviteDart>(
            'shadowspeak_hybrid_bind_invite_secret');
    _library = loaded;
  }

  static int createKeypair() {
    _open();
    final handle = _create();
    if (handle == 0) {
      throw StateError('Hybrides Schlüsselpaar konnte nicht erstellt werden.');
    }
    return handle;
  }

  static void freeKeypair(int handle) {
    _open();
    _free(handle);
  }

  static Uint8List publicBundle(int handle) {
    _open();
    final output = calloc<Uint8>(1600);
    try {
      if (_publicBundle(handle, output, 1600) != 1) {
        throw StateError('Hybrid-Public-Bundle konnte nicht erstellt werden.');
      }
      return Uint8List.fromList(output.asTypedList(1600));
    } finally {
      calloc.free(output);
    }
  }

  static ({Uint8List handshake, Uint8List sessionKey}) encapsulate(
    Uint8List peerBundle,
  ) {
    _open();
    if (peerBundle.length != 1600) {
      throw ArgumentError('Ungültiges hybrides Public-Bundle.');
    }
    final peerPtr = calloc<Uint8>(1600);
    final handshakePtr = calloc<Uint8>(1600);
    final sessionPtr = calloc<Uint8>(32);
    final handshakeLenPtr = calloc<Uint32>();
    try {
      for (var i = 0; i < peerBundle.length; i++) {
        peerPtr[i] = peerBundle[i];
      }
      if (_encapsulate(
            peerPtr,
            1600,
            handshakePtr,
            1600,
            sessionPtr,
            32,
            handshakeLenPtr,
          ) !=
          1) {
        throw StateError('Hybrid-Handshake konnte nicht erstellt werden.');
      }
      final handshakeLength = handshakeLenPtr.value;
      return (
        handshake: Uint8List.fromList(
          handshakePtr.asTypedList(handshakeLength),
        ),
        sessionKey: Uint8List.fromList(sessionPtr.asTypedList(32)),
      );
    } finally {
      sessionPtr.asTypedList(32).fillRange(0, 32, 0);
      calloc.free(peerPtr);
      calloc.free(handshakePtr);
      calloc.free(sessionPtr);
      calloc.free(handshakeLenPtr);
    }
  }

  static Uint8List decapsulate(int handle, Uint8List handshake) {
    _open();
    if (handshake.length != 1600) {
      throw ArgumentError('Ungültige hybride Handshake-Nachricht.');
    }
    final handshakePtr = calloc<Uint8>(1600);
    final sessionPtr = calloc<Uint8>(32);
    try {
      for (var i = 0; i < handshake.length; i++) {
        handshakePtr[i] = handshake[i];
      }
      if (_decapsulate(handle, handshakePtr, 1600, sessionPtr, 32) != 1) {
        throw StateError(
          'Hybrid-Handshake konnte nicht authentifiziert werden.',
        );
      }
      return Uint8List.fromList(sessionPtr.asTypedList(32));
    } finally {
      sessionPtr.asTypedList(32).fillRange(0, 32, 0);
      calloc.free(handshakePtr);
      calloc.free(sessionPtr);
    }
  }

  static Uint8List bindInviteSecret({
    required Uint8List hybridSessionKey,
    required Uint8List inviteSecret,
    required String channelId,
    required Uint8List handshakeId,
  }) {
    _open();
    if (hybridSessionKey.length != 32 ||
        inviteSecret.length != 32 ||
        handshakeId.length != 16 ||
        channelId.isEmpty ||
        channelId.length > 256 ||
        channelId.contains('\u0000')) {
      throw ArgumentError('Ungültige Eingabelänge für Invite-Key-Bindung.');
    }

    final keyPtr = calloc<Uint8>(32);
    final secretPtr = calloc<Uint8>(32);
    final channelPtr = channelId.toNativeUtf8();
    final handshakePtr = calloc<Uint8>(16);
    final outputPtr = calloc<Uint8>(32);
    try {
      for (var i = 0; i < 32; i++) {
        keyPtr[i] = hybridSessionKey[i];
        secretPtr[i] = inviteSecret[i];
      }
      for (var i = 0; i < 16; i++) {
        handshakePtr[i] = handshakeId[i];
      }
      if (_bindInviteSecret(
            keyPtr,
            secretPtr,
            channelPtr,
            handshakePtr,
            outputPtr,
            32,
          ) !=
          1) {
        throw StateError('Invite-gebundene Schlüsselableitung fehlgeschlagen.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(32));
    } finally {
      keyPtr.asTypedList(32).fillRange(0, 32, 0);
      secretPtr.asTypedList(32).fillRange(0, 32, 0);
      handshakePtr.asTypedList(16).fillRange(0, 16, 0);
      outputPtr.asTypedList(32).fillRange(0, 32, 0);
      calloc.free(keyPtr);
      calloc.free(secretPtr);
      malloc.free(channelPtr);
      calloc.free(handshakePtr);
      calloc.free(outputPtr);
    }
  }
}

Uint8List ratchetRelaySessionKey(Uint8List currentKey) {
  return _RelayCrypto.ratchetSession(currentKey);
}

class _RelayCrypto {
  static DynamicLibrary? _library;
  static late final _SessionEncryptDart _sessionEncrypt;
  static late final _SessionDecryptDart _sessionDecrypt;
  static late final _SessionRatchetDart _sessionRatchet;

  static void _open() {
    if (_library != null) return;

    DynamicLibrary? loaded;
    if (Platform.isAndroid) {
      for (final name in const [
        'libshadowspeak_core.so',
        'shadowspeak_core.so',
      ]) {
        try {
          loaded = DynamicLibrary.open(name);
          break;
        } catch (_) {}
      }
    } else if (Platform.isIOS) {
      for (final loader in <DynamicLibrary Function()>[
        () => DynamicLibrary.open('Runner.debug.dylib'),
        () => DynamicLibrary.executable(),
        () => DynamicLibrary.process(),
        () => DynamicLibrary.open('libshadowspeak_core.dylib'),
      ]) {
        try {
          final candidate = loader();
          candidate.lookupFunction<_SessionEncryptNative, _SessionEncryptDart>(
            'shadowspeak_session_encrypt',
          );
          loaded = candidate;
          break;
        } catch (_) {}
      }
    } else {
      final candidates = <String>[
        p.normalize(p.join(
          Directory.current.path,
          '../target/debug/libshadowspeak_core.dylib',
        )),
        p.normalize(p.join(
          Directory.current.path,
          'target/debug/libshadowspeak_core.dylib',
        )),
        '/Users/marcelzimmermann/shadowspeak/target/debug/libshadowspeak_core.dylib',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          loaded = DynamicLibrary.open(path);
          break;
        }
      }
    }

    if (loaded == null) {
      throw StateError(
        'Native Verschlüsselungsbibliothek für ShadowSpeak nicht gefunden.',
      );
    }
    _sessionEncrypt =
        loaded.lookupFunction<_SessionEncryptNative, _SessionEncryptDart>(
      'shadowspeak_session_encrypt',
    );
    _sessionDecrypt =
        loaded.lookupFunction<_SessionDecryptNative, _SessionDecryptDart>(
      'shadowspeak_session_decrypt',
    );
    _sessionRatchet =
        loaded.lookupFunction<_SessionRatchetNative, _SessionRatchetDart>(
      'shadowspeak_session_ratchet',
    );
    _library = loaded;
  }

  static Uint8List encryptSession({
    required Uint8List sessionKey,
    required String aad,
    required Uint8List plaintext,
  }) {
    _open();
    if (sessionKey.length != 32) {
      throw ArgumentError('Ungültiger 32-Byte-Session-Key.');
    }
    final keyPtr = calloc<Uint8>(32);
    final aadPtr = aad.toNativeUtf8();
    final inputPtr = calloc<Uint8>(plaintext.length);
    final outputCapacity = plaintext.length + 28;
    final outputPtr = calloc<Uint8>(outputCapacity);
    final outputLenPtr = calloc<Uint32>();
    try {
      for (var i = 0; i < 32; i++) {
        keyPtr[i] = sessionKey[i];
      }
      for (var i = 0; i < plaintext.length; i++) {
        inputPtr[i] = plaintext[i];
      }
      final ok = _sessionEncrypt(
        keyPtr,
        aadPtr,
        inputPtr,
        plaintext.length,
        outputPtr,
        outputCapacity,
        outputLenPtr,
      );
      if (ok != 1) {
        throw StateError(
            'Session-Nachricht konnte nicht verschlüsselt werden.');
      }
      return Uint8List.fromList(
        outputPtr.asTypedList(outputLenPtr.value),
      );
    } finally {
      keyPtr.asTypedList(32).fillRange(0, 32, 0);
      inputPtr.asTypedList(plaintext.length).fillRange(0, plaintext.length, 0);
      calloc.free(keyPtr);
      calloc.free(aadPtr);
      calloc.free(inputPtr);
      calloc.free(outputPtr);
      calloc.free(outputLenPtr);
    }
  }

  static Uint8List decryptSession({
    required Uint8List sessionKey,
    required String aad,
    required Uint8List ciphertext,
  }) {
    _open();
    if (sessionKey.length != 32) {
      throw ArgumentError('Ungültiger 32-Byte-Session-Key.');
    }
    final keyPtr = calloc<Uint8>(32);
    final aadPtr = aad.toNativeUtf8();
    final inputPtr = calloc<Uint8>(ciphertext.length);
    final outputPtr = calloc<Uint8>(ciphertext.length);
    final outputLenPtr = calloc<Uint32>();
    try {
      for (var i = 0; i < 32; i++) {
        keyPtr[i] = sessionKey[i];
      }
      for (var i = 0; i < ciphertext.length; i++) {
        inputPtr[i] = ciphertext[i];
      }
      final ok = _sessionDecrypt(
        keyPtr,
        aadPtr,
        inputPtr,
        ciphertext.length,
        outputPtr,
        ciphertext.length,
        outputLenPtr,
      );
      if (ok != 1) {
        throw StateError(
          'Session-Nachricht konnte nicht authentifiziert werden.',
        );
      }
      return Uint8List.fromList(
        outputPtr.asTypedList(outputLenPtr.value),
      );
    } finally {
      keyPtr.asTypedList(32).fillRange(0, 32, 0);
      outputPtr
          .asTypedList(ciphertext.length)
          .fillRange(0, ciphertext.length, 0);
      calloc.free(keyPtr);
      calloc.free(aadPtr);
      calloc.free(inputPtr);
      calloc.free(outputPtr);
      calloc.free(outputLenPtr);
    }
  }

  static Uint8List ratchetSession(Uint8List currentKey) {
    _open();
    if (currentKey.length != 32) {
      throw ArgumentError('Ungültiger 32-Byte-Session-Key.');
    }
    final currentPtr = calloc<Uint8>(32);
    final nextPtr = calloc<Uint8>(32);
    try {
      for (var i = 0; i < 32; i++) {
        currentPtr[i] = currentKey[i];
      }
      if (_sessionRatchet(currentPtr, nextPtr, 32) != 1) {
        throw StateError('Session-Key-Ratchet ist fehlgeschlagen.');
      }
      return Uint8List.fromList(nextPtr.asTypedList(32));
    } finally {
      currentPtr.asTypedList(32).fillRange(0, 32, 0);
      nextPtr.asTypedList(32).fillRange(0, 32, 0);
      calloc.free(currentPtr);
      calloc.free(nextPtr);
    }
  }
}

class EphemeralChannelSession {
  final String channelId;
  final String joinSecret;
  final int ttlSeconds;
  final Uri wsUri;
  final Uint8List? sessionKey;
  final Uint8List? hybridPublicBundle;
  final Uint8List? inviteSecret;
  int? _hybridKeypairHandle;
  bool _inviteConsumed = false;
  bool _disposed = false;

  EphemeralChannelSession({
    required this.channelId,
    required this.joinSecret,
    required this.ttlSeconds,
    required this.wsUri,
    this.sessionKey,
    this.hybridPublicBundle,
    this.inviteSecret,
    int? hybridKeypairHandle,
  }) : _hybridKeypairHandle = hybridKeypairHandle;

  bool get isInvitationOwner => _hybridKeypairHandle != null;

  bool get canShareInvite =>
      isInvitationOwner && !_inviteConsumed && !_disposed;

  int? get hybridKeypairHandle => _hybridKeypairHandle;

  void disposeHybridKeypair() {
    final handle = _hybridKeypairHandle;
    _hybridKeypairHandle = null;
    if (handle != null) {
      HybridHandshake.freeKeypair(handle);
    }
  }

  void markInviteConsumed() {
    _inviteConsumed = true;
  }

  void clearInviteSecret() {
    inviteSecret?.fillRange(0, inviteSecret!.length, 0);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _inviteConsumed = true;
    clearInviteSecret();
    disposeHybridKeypair();
  }

  String encodeInvitePayload() {
    if (!canShareInvite || hybridPublicBundle == null || inviteSecret == null) {
      throw StateError('Diese Einladung ist nicht mehr teilbar.');
    }
    return jsonEncode({
      'v': 2,
      'channel_id': channelId,
      'join_secret': joinSecret,
      'ttl_seconds': ttlSeconds,
      'hybrid_public_bundle': base64Encode(hybridPublicBundle!),
      'invite_secret': base64Encode(inviteSecret!),
    });
  }

  static EphemeralChannelSession fromInvitePayload(
    String rawPayload, {
    required String baseUrl,
  }) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Invite-Payload darf nicht leer sein.');
    }

    final dynamic decodedValue = jsonDecode(trimmed);
    if (decodedValue is! Map) {
      throw const FormatException('Ungültiges Invite-Format.');
    }
    final decoded = decodedValue;
    if (decoded['v'] != 2) {
      throw const FormatException('Unbekannte oder ungültige Invite-Version.');
    }

    final channelId = decoded['channel_id'] is String
        ? (decoded['channel_id'] as String).trim()
        : '';
    final joinSecret = decoded['join_secret'] is String
        ? (decoded['join_secret'] as String).split('#').first.trim()
        : '';
    final ttlValue = decoded['ttl_seconds'];
    final ttl = ttlValue is num ? ttlValue.toInt() : 30;
    final bundleValue = decoded['hybrid_public_bundle'];
    final secretValue = decoded['invite_secret'];

    if (channelId.isEmpty || joinSecret.isEmpty) {
      throw const FormatException('Invite fehlt channel_id oder join_secret.');
    }
    if (joinSecret.length < 16 ||
        joinSecret.length > 256 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(joinSecret)) {
      throw const FormatException(
        'Join-Secret hat ein ungültiges Format oder eine ungültige Länge.',
      );
    }
    if (ttl < 5 || ttl > 3600) {
      throw const FormatException(
        'Invite enthält einen ungültigen TTL-Wert.',
      );
    }
    if (bundleValue is! String || secretValue is! String) {
      throw const FormatException('Invite fehlt die Hybrid-Handshake-Daten.');
    }
    late final Uint8List publicBundle;
    late final Uint8List inviteSecret;
    try {
      publicBundle = base64Decode(bundleValue);
      inviteSecret = base64Decode(secretValue);
    } on FormatException {
      throw const FormatException('Invite enthält ungültige Handshake-Daten.');
    }
    if (publicBundle.length != 1600 || inviteSecret.length != 32) {
      throw const FormatException('Invite enthält ungültige Handshake-Daten.');
    }

    try {
      return RelayClient(baseUrl: baseUrl).buildSession(
        channelId: channelId,
        joinSecret: joinSecret,
        ttlSeconds: ttl,
        hybridPublicBundle: publicBundle,
        inviteSecret: inviteSecret,
      );
    } catch (_) {
      inviteSecret.fillRange(0, inviteSecret.length, 0);
      rethrow;
    }
  }
}

class DecodedRelayFrame {
  final String aad;
  final int? epoch;
  final Uint8List nonce;
  final Uint8List payload;

  DecodedRelayFrame({
    required this.aad,
    required this.epoch,
    required this.nonce,
    required this.payload,
  });

  String get payloadAsText => utf8.decode(payload, allowMalformed: true);
}

/// Kapselt den Sende- und Empfangspfad über den ephemeren Relay-Kanal.
/// Bindet `channelId` und die aktuelle `epoch` im AAD-Kontext und prüft
/// eingehende Frames gegen Kanal, Epoch-Fortschritt und Duplikate.
class EncryptedRelaySession {
  static const List<int> _controlMagic = [0x53, 0x53, 0x48, 0x4b];
  static const int _controlVersion = 1;
  static const int _controlHeaderLength = 22;
  static const int _initControl = 1;
  static const int _hostProofControl = 2;
  static const int _guestProofControl = 3;
  static const int _finalProofControl = 4;
  static const int _maxPendingHandshakes = 8;

  final EphemeralChannelSession session;
  final WebSocketChannel? channel;
  int _frameCounter = 0;
  int _highestSeenEpoch = 0;
  Uint8List? _sessionKey;
  int _sessionKeyEpoch = 0;
  final Set<String> _seenFrameDigests = {};
  final Map<String, Uint8List> _pendingSessionKeys = {};
  final StreamController<DecodedRelayFrame> _incomingController =
      StreamController<DecodedRelayFrame>.broadcast();
  StreamSubscription<dynamic>? _channelSubscription;
  Completer<void>? _handshakeCompleter;
  Uint8List? _handshakeId;
  bool _handshakeStarted = false;
  bool _guestProofSent = false;
  bool _ready;
  bool _closed = false;
  bool _cleanupComplete = false;

  EncryptedRelaySession({
    required this.session,
    this.channel,
  })  : _sessionKey = session.sessionKey,
        _ready = session.sessionKey != null {
    final ch = channel;
    if (ch != null) {
      _channelSubscription = ch.stream.listen(
        (event) => unawaited(_handleIncomingEvent(event)),
        onError: (Object error, StackTrace stackTrace) {
          _incomingController.addError(error, stackTrace);
          _failHandshake(error, stackTrace);
        },
        onDone: () {
          if (!_ready && !_closed) {
            _failHandshake(StateError('Relay-Verbindung wurde geschlossen.'));
          }
        },
      );
    }
  }

  int get frameCounter => _frameCounter;
  bool get isReady => _ready;

  Future<void> establishHandshake({
    Duration? timeout,
  }) {
    if (_ready) return Future<void>.value();
    if (_closed) {
      return Future<void>.error(StateError('Relay-Sitzung ist geschlossen.'));
    }
    final completer = _handshakeCompleter ??= Completer<void>();
    if (!_handshakeStarted) {
      _handshakeStarted = true;
      unawaited(_beginHandshake());
    }
    final handshakeTimeout = timeout ?? Duration(seconds: session.ttlSeconds);
    return completer.future.timeout(
      handshakeTimeout,
      onTimeout: () {
        final error = TimeoutException(
          'Hybrider Handshake wurde nicht rechtzeitig bestätigt.',
          handshakeTimeout,
        );
        _failHandshake(error);
        throw error;
      },
    );
  }

  Future<void> _beginHandshake() async {
    try {
      final ch = channel;
      if (ch == null) {
        throw StateError('Relay-Verbindung fehlt.');
      }
      await ch.ready;
      if (_closed) return;
      if (session.isInvitationOwner) return;
      final bundle = session.hybridPublicBundle;
      final inviteSecret = session.inviteSecret;
      if (bundle == null ||
          bundle.length != 1600 ||
          inviteSecret == null ||
          inviteSecret.length != 32) {
        throw StateError('Invite enthält keine gültigen Hybrid-Schlüssel.');
      }

      final handshakeId = _secureRandomBytes(16);
      _handshakeId = handshakeId;
      final encapsulated = HybridHandshake.encapsulate(bundle);
      try {
        _sessionKey = HybridHandshake.bindInviteSecret(
          hybridSessionKey: encapsulated.sessionKey,
          inviteSecret: inviteSecret,
          channelId: session.channelId,
          handshakeId: handshakeId,
        );
      } finally {
        encapsulated.sessionKey.fillRange(
          0,
          encapsulated.sessionKey.length,
          0,
        );
      }
      _sendControl(_initControl, handshakeId, encapsulated.handshake);
    } catch (error, stackTrace) {
      _failHandshake(error, stackTrace);
    }
  }

  Future<void> _handleIncomingEvent(dynamic event) async {
    final raw = switch (event) {
      Uint8List bytes => bytes,
      List<int> bytes => Uint8List.fromList(bytes),
      _ => null,
    };
    if (raw == null) return;

    if (_hasControlMagic(raw)) {
      try {
        await _handleControl(raw);
      } catch (error, stackTrace) {
        _failHandshake(error, stackTrace);
      }
      return;
    }
    try {
      _handleApplicationFrame(raw);
    } catch (error, stackTrace) {
      if (!_incomingController.isClosed) {
        _incomingController.addError(error, stackTrace);
      }
    }
  }

  bool _hasControlMagic(Uint8List raw) {
    if (raw.length < _controlMagic.length) return false;
    for (var i = 0; i < _controlMagic.length; i++) {
      if (raw[i] != _controlMagic[i]) return false;
    }
    return true;
  }

  Future<void> _handleControl(Uint8List raw) async {
    if (_closed) return;
    if (raw.length < _controlHeaderLength || raw[4] != _controlVersion) {
      return;
    }
    final type = raw[5];
    final handshakeId = Uint8List.fromList(raw.sublist(6, 22));
    final payload = Uint8List.fromList(raw.sublist(_controlHeaderLength));
    switch (type) {
      case _initControl:
        await _handleInit(handshakeId, payload);
        break;
      case _hostProofControl:
        await _handleHostProof(handshakeId, payload);
        break;
      case _guestProofControl:
        await _handleGuestProof(handshakeId, payload);
        break;
      case _finalProofControl:
        await _handleFinalProof(handshakeId, payload);
        break;
      default:
        return;
    }
  }

  Future<void> _handleInit(
    Uint8List handshakeId,
    Uint8List handshake,
  ) async {
    if (!session.isInvitationOwner || _ready) return;
    if (handshake.length != 1600) return;
    final id = _hex(handshakeId);
    if (_pendingSessionKeys.containsKey(id)) return;
    if (_pendingSessionKeys.length >= _maxPendingHandshakes) return;
    final handle = session.hybridKeypairHandle;
    final inviteSecret = session.inviteSecret;
    if (handle == null || inviteSecret == null || inviteSecret.length != 32) {
      throw StateError('Ephemerer Hybrid-Schlüssel ist nicht verfügbar.');
    }

    late final Uint8List hybridSessionKey;
    try {
      hybridSessionKey = HybridHandshake.decapsulate(handle, handshake);
    } on StateError {
      return;
    }
    late final Uint8List boundSessionKey;
    try {
      boundSessionKey = HybridHandshake.bindInviteSecret(
        hybridSessionKey: hybridSessionKey,
        inviteSecret: inviteSecret,
        channelId: session.channelId,
        handshakeId: handshakeId,
      );
    } finally {
      hybridSessionKey.fillRange(0, hybridSessionKey.length, 0);
    }
    _pendingSessionKeys[id] = boundSessionKey;
    await _sendEncryptedProof(
      _hostProofControl,
      handshakeId,
      boundSessionKey,
      'host-proof',
      'shadowspeak-host-proof-v1',
    );
  }

  Future<void> _handleHostProof(
    Uint8List handshakeId,
    Uint8List proof,
  ) async {
    if (session.isInvitationOwner ||
        _ready ||
        _guestProofSent ||
        !_matchesHandshakeId(handshakeId)) {
      return;
    }
    final key = _sessionKey;
    if (key == null ||
        !_matchesEncryptedProof(
          proof,
          key,
          handshakeId,
          'host-proof',
          'shadowspeak-host-proof-v1',
        )) {
      return;
    }
    _guestProofSent = true;
    await _sendEncryptedProof(
      _guestProofControl,
      handshakeId,
      key,
      'guest-proof',
      'shadowspeak-guest-proof-v1',
    );
  }

  Future<void> _handleGuestProof(
    Uint8List handshakeId,
    Uint8List proof,
  ) async {
    if (!session.isInvitationOwner || _ready) return;
    final id = _hex(handshakeId);
    final key = _pendingSessionKeys[id];
    if (key == null ||
        !_matchesEncryptedProof(
          proof,
          key,
          handshakeId,
          'guest-proof',
          'shadowspeak-guest-proof-v1',
        )) {
      return;
    }

    _pendingSessionKeys.remove(id);
    await _sendEncryptedProof(
      _finalProofControl,
      handshakeId,
      key,
      'final-proof',
      'shadowspeak-final-proof-v1',
    );
    _markReady(key);
  }

  Future<void> _handleFinalProof(
    Uint8List handshakeId,
    Uint8List proof,
  ) async {
    if (session.isInvitationOwner ||
        _ready ||
        !_matchesHandshakeId(handshakeId)) {
      return;
    }
    final key = _sessionKey;
    if (key == null ||
        !_matchesEncryptedProof(
          proof,
          key,
          handshakeId,
          'final-proof',
          'shadowspeak-final-proof-v1',
        )) {
      return;
    }
    _markReady(key);
  }

  Future<void> _sendEncryptedProof(
    int type,
    Uint8List handshakeId,
    Uint8List key,
    String aadLabel,
    String proofText,
  ) async {
    final aad = _handshakeAad(handshakeId, aadLabel);
    final encrypted = _RelayCrypto.encryptSession(
      sessionKey: key,
      aad: aad,
      plaintext: Uint8List.fromList(utf8.encode(proofText)),
    );
    _sendControl(type, handshakeId, encrypted);
  }

  bool _matchesEncryptedProof(
    Uint8List wire,
    Uint8List key,
    Uint8List handshakeId,
    String aadLabel,
    String expected,
  ) {
    try {
      final plaintext = _RelayCrypto.decryptSession(
        sessionKey: key,
        aad: _handshakeAad(handshakeId, aadLabel),
        ciphertext: wire,
      );
      final matches = utf8.decode(plaintext) == expected;
      plaintext.fillRange(0, plaintext.length, 0);
      return matches;
    } catch (_) {
      return false;
    }
  }

  String _handshakeAad(Uint8List handshakeId, String label) =>
      '${session.channelId}:hybrid-v1:${_hex(handshakeId)}:$label';

  bool _matchesHandshakeId(Uint8List handshakeId) {
    final expected = _handshakeId;
    if (expected == null || expected.length != handshakeId.length) return false;
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected[i] ^ handshakeId[i];
    }
    return difference == 0;
  }

  String _hex(Uint8List bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  void _sendControl(int type, Uint8List handshakeId, Uint8List payload) {
    if (handshakeId.length != 16 || _closed) {
      throw StateError('Handshake-Control-Frame kann nicht gesendet werden.');
    }
    final frame = BytesBuilder(copy: false)
      ..add(_controlMagic)
      ..add([_controlVersion, type])
      ..add(handshakeId)
      ..add(payload);
    final ch = channel;
    if (ch == null) throw StateError('Relay-Verbindung fehlt.');
    ch.sink.add(frame.toBytes());
  }

  void _markReady(Uint8List key) {
    if (_ready || _closed) return;
    _sessionKey = key;
    _ready = true;
    if (session.isInvitationOwner) {
      session.markInviteConsumed();
      final handle = session.hybridKeypairHandle;
      if (handle != null) {
        session.disposeHybridKeypair();
      }
    }
    session.clearInviteSecret();
    for (final pendingKey in _pendingSessionKeys.values) {
      pendingKey.fillRange(0, pendingKey.length, 0);
    }
    _pendingSessionKeys.clear();
    final completer = _handshakeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _failHandshake(Object error, [StackTrace? stackTrace]) {
    if (_ready || _closed) return;
    final completer = _handshakeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error, stackTrace);
    }
    _sessionKey?.fillRange(0, _sessionKey!.length, 0);
    _sessionKey = null;
    for (final pendingKey in _pendingSessionKeys.values) {
      pendingKey.fillRange(0, pendingKey.length, 0);
    }
    _pendingSessionKeys.clear();
    session.dispose();
    _closed = true;
  }

  Uint8List buildFramedPayload(Uint8List plaintext, {bool rotate = false}) {
    if (!_ready) {
      throw StateError('Nachrichten erst nach bestätigtem Handshake senden.');
    }
    if (rotate) {
      _frameCounter += 1;
      final sessionKey = _sessionKey;
      if (sessionKey != null) {
        _sessionKey = ratchetRelaySessionKey(sessionKey);
        sessionKey.fillRange(0, sessionKey.length, 0);
        _sessionKeyEpoch = _frameCounter;
      }
    }
    final aadString = '${session.channelId}:epoch=$_frameCounter';
    final aadBytes = utf8.encode(aadString);
    final sessionKey = _sessionKey;
    if (sessionKey == null) {
      throw StateError('Session-Schlüssel ist nicht verfügbar.');
    }
    final encryptedWire = _RelayCrypto.encryptSession(
      sessionKey: sessionKey,
      aad: aadString,
      plaintext: plaintext,
    );
    if (encryptedWire.length < 12) {
      throw StateError('Ungültige verschlüsselte Relay-Nachricht.');
    }
    final nonce = encryptedWire.sublist(0, 12);
    final ciphertext = encryptedWire.sublist(12);
    final header = ByteData(8)
      ..setUint16(0, aadBytes.length, Endian.big)
      ..setUint16(2, nonce.length, Endian.big)
      ..setUint32(4, ciphertext.length, Endian.big);

    final out = BytesBuilder(copy: false)
      ..add(header.buffer.asUint8List())
      ..add(aadBytes)
      ..add(nonce)
      ..add(ciphertext);
    return out.toBytes();
  }

  static int? _extractEpoch(String aad) {
    final idx = aad.lastIndexOf(':epoch=');
    if (idx == -1) return null;
    return int.tryParse(aad.substring(idx + ':epoch='.length).trim());
  }

  static DecodedRelayFrame? parseFramedPayload(Uint8List raw) {
    if (raw.length < 8) return null;
    final view = ByteData.sublistView(raw);
    final aadLen = view.getUint16(0, Endian.big);
    final nonceLen = view.getUint16(2, Endian.big);
    final payloadLen = view.getUint32(4, Endian.big);

    if (nonceLen != 12) return null;
    final expectedTotal = 8 + aadLen + nonceLen + payloadLen;
    if (raw.length != expectedTotal) return null;

    var offset = 8;
    final aadBytes = raw.sublist(offset, offset + aadLen);
    offset += aadLen;
    final nonce = raw.sublist(offset, offset + nonceLen);
    offset += nonceLen;
    final payload = raw.sublist(offset, offset + payloadLen);

    final aad = utf8.decode(aadBytes, allowMalformed: true);
    return DecodedRelayFrame(
      aad: aad,
      epoch: _extractEpoch(aad),
      nonce: nonce,
      payload: payload,
    );
  }

  Uint8List? _sessionKeyAtEpoch(int targetEpoch) {
    var sessionKey = _sessionKey;
    if (sessionKey == null ||
        targetEpoch < _sessionKeyEpoch ||
        targetEpoch - _sessionKeyEpoch > 1024) {
      return null;
    }
    var ratchetedKey = Uint8List.fromList(sessionKey);
    var epoch = _sessionKeyEpoch;
    while (epoch < targetEpoch) {
      ratchetedKey = ratchetRelaySessionKey(ratchetedKey);
      epoch += 1;
    }
    return ratchetedKey;
  }

  void _handleApplicationFrame(Uint8List raw) {
    if (!_ready) return;
    final parsed = parseFramedPayload(raw);
    if (parsed == null) return;
    final frameEpoch = parsed.epoch;
    if (frameEpoch == null ||
        !parsed.aad.startsWith('${session.channelId}:epoch=') ||
        frameEpoch < _highestSeenEpoch) {
      return;
    }
    final digest =
        '${parsed.aad}|${base64Encode(parsed.nonce)}|${base64Encode(parsed.payload)}';
    if (_seenFrameDigests.contains(digest)) return;
    final key = _sessionKeyAtEpoch(frameEpoch);
    if (key == null) return;

    final ciphertextWire = Uint8List.fromList([
      ...parsed.nonce,
      ...parsed.payload,
    ]);
    try {
      final plaintext = _RelayCrypto.decryptSession(
        sessionKey: key,
        aad: parsed.aad,
        ciphertext: ciphertextWire,
      );
      _sessionKey?.fillRange(0, _sessionKey!.length, 0);
      _sessionKey = key;
      _sessionKeyEpoch = frameEpoch;
      _highestSeenEpoch = frameEpoch;
      if (frameEpoch > _frameCounter) {
        _frameCounter = frameEpoch;
      }
      _seenFrameDigests.add(digest);
      if (_seenFrameDigests.length > 2048) {
        _seenFrameDigests.remove(_seenFrameDigests.first);
      }
      _incomingController.add(
        DecodedRelayFrame(
          aad: parsed.aad,
          epoch: parsed.epoch,
          nonce: parsed.nonce,
          payload: plaintext,
        ),
      );
    } catch (error, stackTrace) {
      key.fillRange(0, key.length, 0);
      if (!_incomingController.isClosed) {
        _incomingController.addError(
          StateError('Relay-Frame konnte nicht authentifiziert werden: $error'),
          stackTrace,
        );
      }
    }
  }

  Future<void> sendEncryptedFrame(Uint8List plaintext,
      {bool rotate = false}) async {
    final framed = buildFramedPayload(plaintext, rotate: rotate);
    final ch = channel;
    if (ch == null) throw StateError('Relay-Verbindung fehlt.');
    ch.sink.add(framed);
  }

  Future<void> close() async {
    if (_cleanupComplete) return;
    _closed = true;
    final completer = _handshakeCompleter;
    if (!_ready && completer != null && !completer.isCompleted) {
      completer.completeError(
        StateError('Relay-Sitzung wurde vor dem Handshake geschlossen.'),
      );
    }
    try {
      await _channelSubscription?.cancel();
    } finally {
      try {
        await channel?.sink.close();
      } finally {
        _sessionKey?.fillRange(0, _sessionKey!.length, 0);
        _sessionKey = null;
        for (final pendingKey in _pendingSessionKeys.values) {
          pendingKey.fillRange(0, pendingKey.length, 0);
        }
        _pendingSessionKeys.clear();
        session.dispose();
        _cleanupComplete = true;
        await _incomingController.close();
      }
    }
  }

  Stream<DecodedRelayFrame> get incomingFrames => _incomingController.stream;
}

class RelayClient {
  final String baseUrl;
  final Map<String, EphemeralChannelSession> _activeSessions = {};

  RelayClient({String? baseUrl}) : baseUrl = baseUrl ?? defaultBaseUrl();

  static String defaultBaseUrl() {
    if (Platform.isAndroid) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://127.0.0.1:8080';
  }

  EphemeralChannelSession buildSession({
    required String channelId,
    required String joinSecret,
    required int ttlSeconds,
    required Uint8List hybridPublicBundle,
    required Uint8List inviteSecret,
    int? hybridKeypairHandle,
  }) {
    if (channelId.isEmpty ||
        channelId.length > 256 ||
        channelId.contains('\u0000') ||
        joinSecret.length < 16 ||
        joinSecret.length > 256 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(joinSecret) ||
        ttlSeconds < 5 ||
        ttlSeconds > 3600 ||
        hybridPublicBundle.length != 1600 ||
        inviteSecret.length != 32) {
      throw ArgumentError('Ungültige Daten für Relay-Sitzung.');
    }
    final wsBase = baseUrl
        .replaceFirst('http://', 'ws://')
        .replaceFirst('https://', 'wss://');
    final uri = Uri.parse('$wsBase/ws/${Uri.encodeComponent(channelId)}');
    return EphemeralChannelSession(
      channelId: channelId,
      joinSecret: joinSecret,
      ttlSeconds: ttlSeconds,
      wsUri: uri,
      hybridPublicBundle: hybridPublicBundle,
      inviteSecret: inviteSecret,
      hybridKeypairHandle: hybridKeypairHandle,
    );
  }

  Future<EphemeralChannelSession> createChannel({int ttlSeconds = 30}) async {
    if (ttlSeconds < 5 || ttlSeconds > 3600) {
      throw ArgumentError(
        'TTL muss zwischen 5 und 3600 Sekunden liegen.',
      );
    }
    final keypairHandle = HybridHandshake.createKeypair();
    Uint8List? inviteSecret;
    try {
      final hybridPublicBundle = HybridHandshake.publicBundle(keypairHandle);
      inviteSecret = _secureRandomBytes(32);
      final uri = Uri.parse('$baseUrl/channels');
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'ttl_seconds': ttlSeconds}),
      );

      if (resp.statusCode != 201) {
        throw Exception(
            'Kanal konnte nicht erstellt werden (HTTP ${resp.statusCode})');
      }
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map) {
        throw const FormatException('Ungültige Antwort beim Kanal-Aufbau.');
      }
      final channelId = decoded['channel_id'] is String
          ? (decoded['channel_id'] as String).trim()
          : '';
      final joinSecret = decoded['join_secret'] is String
          ? (decoded['join_secret'] as String).trim()
          : '';
      final ttlValue = decoded['ttl_seconds'];
      final ttl = ttlValue is num ? ttlValue.toInt() : ttlSeconds;
      if (channelId.isEmpty || joinSecret.isEmpty || ttl < 5 || ttl > 3600) {
        throw const FormatException(
          'Antwort beim Kanal-Aufbau enthält ungültige Daten.',
        );
      }

      return buildSession(
        channelId: channelId,
        joinSecret: joinSecret,
        ttlSeconds: ttl,
        hybridPublicBundle: hybridPublicBundle,
        inviteSecret: inviteSecret,
        hybridKeypairHandle: keypairHandle,
      );
    } catch (_) {
      inviteSecret?.fillRange(0, inviteSecret.length, 0);
      HybridHandshake.freeKeypair(keypairHandle);
      rethrow;
    }
  }

  EphemeralChannelSession joinFromInvite(String invitePayload) {
    return EphemeralChannelSession.fromInvitePayload(
      invitePayload,
      baseUrl: baseUrl,
    );
  }

  void forgetSession(String channelId) {
    _activeSessions.remove(channelId);
  }

  Future<void> closeChannel(String channelId) async {
    final session = _activeSessions[channelId];
    if (session == null) {
      throw StateError('Kanal besitzt kein verifiziertes Join-Secret.');
    }
    final uri = Uri.parse(
      '$baseUrl/channels/${Uri.encodeComponent(channelId)}/close',
    );
    final resp = await http.post(
      uri,
      headers: {
        'x-shadow-secret': session.joinSecret,
        'Content-Type': 'application/json',
      },
    );
    if (resp.statusCode != 204 && resp.statusCode != 404) {
      throw Exception(
        'Kanal konnte nicht geschlossen werden (HTTP ${resp.statusCode})',
      );
    }
    _activeSessions.remove(channelId);
  }

  EncryptedRelaySession openEncryptedSession(EphemeralChannelSession session) {
    _activeSessions[session.channelId] = session;
    return EncryptedRelaySession(
      session: session,
      channel: WebSocketChannel.connect(
        session.wsUri,
        protocols: ['shadow-v1-${session.joinSecret}'],
      ),
    );
  }
}
