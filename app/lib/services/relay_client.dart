import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:web_socket_channel/web_socket_channel.dart';

typedef _RelayEncryptNative = Int32 Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  Uint32 plaintextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _RelayEncryptDart = int Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> plaintext,
  int plaintextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

typedef _RelayDecryptNative = Int32 Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  Uint32 ciphertextLen,
  Pointer<Uint8> output,
  Uint32 outputCapacity,
  Pointer<Uint32> outputLen,
);
typedef _RelayDecryptDart = int Function(
  Pointer<Utf8> joinSecret,
  Pointer<Utf8> channelId,
  Pointer<Utf8> aad,
  Pointer<Uint8> ciphertext,
  int ciphertextLen,
  Pointer<Uint8> output,
  int outputCapacity,
  Pointer<Uint32> outputLen,
);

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

class HybridHandshake {
  static DynamicLibrary? _library;
  static late final _HybridCreateDart _create;
  static late final _HybridFreeDart _free;
  static late final _HybridPublicDart _publicBundle;
  static late final _HybridEncapsulateDart _encapsulate;
  static late final _HybridDecapsulateDart _decapsulate;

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
      calloc.free(handshakePtr);
      calloc.free(sessionPtr);
    }
  }
}

Uint8List ratchetRelaySessionKey(Uint8List currentKey) {
  return _RelayCrypto.ratchetSession(currentKey);
}

class _RelayCrypto {
  static DynamicLibrary? _library;
  static late final _RelayEncryptDart _encrypt;
  static late final _RelayDecryptDart _decrypt;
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
          candidate.lookupFunction<_RelayEncryptNative, _RelayEncryptDart>(
            'shadowspeak_relay_encrypt',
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
    _encrypt = loaded.lookupFunction<_RelayEncryptNative, _RelayEncryptDart>(
      'shadowspeak_relay_encrypt',
    );
    _decrypt = loaded.lookupFunction<_RelayDecryptNative, _RelayDecryptDart>(
      'shadowspeak_relay_decrypt',
    );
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

  static Uint8List encrypt({
    required String joinSecret,
    required String channelId,
    required String aad,
    required Uint8List plaintext,
  }) {
    _open();
    final secretPtr = joinSecret.toNativeUtf8();
    final channelPtr = channelId.toNativeUtf8();
    final aadPtr = aad.toNativeUtf8();
    final inputPtr = calloc<Uint8>(plaintext.length);
    final outputCapacity = plaintext.length + 28;
    final outputPtr = calloc<Uint8>(outputCapacity);
    final outputLenPtr = calloc<Uint32>();
    try {
      for (var i = 0; i < plaintext.length; i++) {
        inputPtr[i] = plaintext[i];
      }
      final ok = _encrypt(
        secretPtr,
        channelPtr,
        aadPtr,
        inputPtr,
        plaintext.length,
        outputPtr,
        outputCapacity,
        outputLenPtr,
      );
      if (ok != 1) {
        throw StateError('Relay-Nachricht konnte nicht verschlüsselt werden.');
      }
      final length = outputLenPtr.value;
      return Uint8List.fromList(outputPtr.asTypedList(length));
    } finally {
      calloc.free(secretPtr);
      calloc.free(channelPtr);
      calloc.free(aadPtr);
      calloc.free(inputPtr);
      calloc.free(outputPtr);
      calloc.free(outputLenPtr);
    }
  }

  static Uint8List decrypt({
    required String joinSecret,
    required String channelId,
    required String aad,
    required Uint8List ciphertext,
  }) {
    _open();
    final secretPtr = joinSecret.toNativeUtf8();
    final channelPtr = channelId.toNativeUtf8();
    final aadPtr = aad.toNativeUtf8();
    final inputPtr = calloc<Uint8>(ciphertext.length);
    final outputPtr = calloc<Uint8>(ciphertext.length);
    final outputLenPtr = calloc<Uint32>();
    try {
      for (var i = 0; i < ciphertext.length; i++) {
        inputPtr[i] = ciphertext[i];
      }
      final ok = _decrypt(
        secretPtr,
        channelPtr,
        aadPtr,
        inputPtr,
        ciphertext.length,
        outputPtr,
        ciphertext.length,
        outputLenPtr,
      );
      if (ok != 1) {
        throw StateError(
          'Relay-Nachricht konnte nicht authentifiziert werden.',
        );
      }
      final length = outputLenPtr.value;
      return Uint8List.fromList(outputPtr.asTypedList(length));
    } finally {
      calloc.free(secretPtr);
      calloc.free(channelPtr);
      calloc.free(aadPtr);
      calloc.free(inputPtr);
      calloc.free(outputPtr);
      calloc.free(outputLenPtr);
    }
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

  EphemeralChannelSession({
    required this.channelId,
    required this.joinSecret,
    required this.ttlSeconds,
    required this.wsUri,
    this.sessionKey,
  });

  String encodeInvitePayload() {
    return jsonEncode({
      'v': 1,
      'channel_id': channelId,
      'join_secret': joinSecret,
      'ttl_seconds': ttlSeconds,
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
    if (decoded['v'] != 1) {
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

    if (channelId.isEmpty || joinSecret.isEmpty) {
      throw const FormatException('Invite fehlt channel_id oder join_secret.');
    }
    if (joinSecret.length < 16) {
      throw const FormatException(
        'Join-Secret ist zu kurz für einen sicheren Kanal.',
      );
    }
    if (ttl < 5 || ttl > 3600) {
      throw const FormatException(
        'Invite enthält einen ungültigen TTL-Wert.',
      );
    }

    return RelayClient(baseUrl: baseUrl).buildSession(
      channelId: channelId,
      joinSecret: joinSecret,
      ttlSeconds: ttl,
    );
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
  final EphemeralChannelSession session;
  final WebSocketChannel? channel;
  int _frameCounter = 0;
  int _highestSeenEpoch = 0;
  Uint8List? _sessionKey;
  int _sessionKeyEpoch = 0;
  final Set<String> _seenFrameDigests = {};

  EncryptedRelaySession({
    required this.session,
    this.channel,
  }) : _sessionKey = session.sessionKey;

  int get frameCounter => _frameCounter;

  Uint8List buildFramedPayload(Uint8List plaintext, {bool rotate = false}) {
    if (rotate) {
      _frameCounter += 1;
      final sessionKey = _sessionKey;
      if (sessionKey != null) {
        _sessionKey = ratchetRelaySessionKey(sessionKey);
        _sessionKeyEpoch = _frameCounter;
      }
    }
    final aadString = '${session.channelId}:epoch=$_frameCounter';
    final aadBytes = utf8.encode(aadString);
    final sessionKey = _sessionKey ?? session.sessionKey;
    final encryptedWire = sessionKey != null
        ? _RelayCrypto.encryptSession(
            sessionKey: sessionKey,
            aad: aadString,
            plaintext: plaintext,
          )
        : _RelayCrypto.encrypt(
            joinSecret: session.joinSecret,
            channelId: session.channelId,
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

  bool _acceptFrame(DecodedRelayFrame frame) {
    final expectedPrefix = '${session.channelId}:epoch=';
    if (!frame.aad.startsWith(expectedPrefix) || frame.nonce.length != 12) {
      return false;
    }
    final frameEpoch = frame.epoch;
    if (frameEpoch == null || frameEpoch < _highestSeenEpoch) {
      return false;
    }

    final digest =
        '${frame.aad}|${base64Encode(frame.nonce)}|${base64Encode(frame.payload)}';
    if (!_seenFrameDigests.add(digest)) {
      return false;
    }

    if (_seenFrameDigests.length > 2048) {
      _seenFrameDigests.remove(_seenFrameDigests.first);
    }

    if (frameEpoch > _highestSeenEpoch) {
      _highestSeenEpoch = frameEpoch;
    }
    if (frameEpoch > _frameCounter) {
      _frameCounter = frameEpoch;
    }
    return true;
  }

  void _advanceSessionKeyToEpoch(int targetEpoch) {
    var sessionKey = _sessionKey;
    if (sessionKey == null) return;
    var ratchetedKey = sessionKey;
    while (_sessionKeyEpoch < targetEpoch) {
      ratchetedKey = ratchetRelaySessionKey(ratchetedKey);
      _sessionKeyEpoch += 1;
    }
    _sessionKey = ratchetedKey;
  }

  Stream<DecodedRelayFrame> get incomingFrames {
    final ch = channel;
    if (ch == null) return const Stream.empty();
    return ch.stream.expand<DecodedRelayFrame>((event) {
      Uint8List? raw;
      if (event is List<int>) {
        raw = Uint8List.fromList(event);
      } else if (event is Uint8List) {
        raw = event;
      }
      if (raw == null) return const [];
      final parsed = parseFramedPayload(raw);
      if (parsed == null || !_acceptFrame(parsed)) return const [];
      try {
        if (parsed.epoch != null) {
          _advanceSessionKeyToEpoch(parsed.epoch!);
        }
        final ciphertextWire = Uint8List.fromList([
          ...parsed.nonce,
          ...parsed.payload,
        ]);
        final sessionKey = _sessionKey ?? session.sessionKey;
        final plaintext = sessionKey != null
            ? _RelayCrypto.decryptSession(
                sessionKey: sessionKey,
                aad: parsed.aad,
                ciphertext: ciphertextWire,
              )
            : _RelayCrypto.decrypt(
                joinSecret: session.joinSecret,
                channelId: session.channelId,
                aad: parsed.aad,
                ciphertext: ciphertextWire,
              );
        return [
          DecodedRelayFrame(
            aad: parsed.aad,
            epoch: parsed.epoch,
            nonce: parsed.nonce,
            payload: plaintext,
          ),
        ];
      } catch (_) {
        return const [];
      }
    });
  }

  Future<void> sendEncryptedFrame(Uint8List plaintext,
      {bool rotate = false}) async {
    final framed = buildFramedPayload(plaintext, rotate: rotate);
    channel?.sink.add(framed);
  }

  Future<void> close() async {
    await channel?.sink.close();
  }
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
  }) {
    final wsBase = baseUrl
        .replaceFirst('http://', 'ws://')
        .replaceFirst('https://', 'wss://');
    final uri = Uri.parse('$wsBase/ws/${Uri.encodeComponent(channelId)}');
    return EphemeralChannelSession(
      channelId: channelId,
      joinSecret: joinSecret,
      ttlSeconds: ttlSeconds,
      wsUri: uri,
    );
  }

  Future<EphemeralChannelSession> createChannel({int ttlSeconds = 30}) async {
    if (ttlSeconds < 5 || ttlSeconds > 3600) {
      throw ArgumentError(
        'TTL muss zwischen 5 und 3600 Sekunden liegen.',
      );
    }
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
    );
  }

  EphemeralChannelSession joinFromInvite(String invitePayload) {
    return EphemeralChannelSession.fromInvitePayload(
      invitePayload,
      baseUrl: baseUrl,
    );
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
