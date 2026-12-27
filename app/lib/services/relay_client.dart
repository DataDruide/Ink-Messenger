import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'mailbox_fetcher.dart';
import 'relay_endpoint_pool.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

// ---------------------------------------------------------------------------
// Constants
// ---------------------------------------------------------------------------

const int _kSessionKeyLen = 32;
const int _kHybridBundleLen = 1600;
const int _kHybridHandshakeLen = 1600;
const int _kSignalIdentityLen = 33;
const int _kSignalBundleMax = 16 * 1024;
const int _kSignalMessageMax = 64 * 1024;
const int _kSignalCiphertextMax = _kSignalMessageMax + 2048;
const int _kMaxControlFrameBytes = 16 * 1024;
const int _kMaxSeenControlDigests = 128;
const int _kMaxChannelIdLen = 256;
const int _kMaxSeenDigests = 2048;

// ---------------------------------------------------------------------------
// Secure random
// ---------------------------------------------------------------------------

Uint8List _secureRandomBytes(int length) {
  if (length <= 0) {
    throw ArgumentError('length must be positive');
  }
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

// ---------------------------------------------------------------------------
// Hex helpers
// ---------------------------------------------------------------------------

Uint8List _hexToBytes(String hex) {
  if (hex.length.isOdd || !RegExp(r'^[A-Fa-f0-9]+$').hasMatch(hex)) {
    throw const FormatException('Ungültige hexadezimale Zeichenkette.');
  }
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _hex(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

bool _constantTimeEqual(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  var difference = 0;
  for (var index = 0; index < left.length; index++) {
    difference |= (left[index] ^ right[index]) & 0xff;
  }
  return difference == 0;
}

// ---------------------------------------------------------------------------
// Native bindings: Hybrid PQ handshake
// ---------------------------------------------------------------------------

typedef _HybridCreateNative = Uint64 Function();
typedef _HybridCreateDart = int Function();
typedef _HybridFreeNative = Void Function(Uint64);
typedef _HybridFreeDart = void Function(int);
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
  static _HybridCreateDart? _create;
  static _HybridFreeDart? _free;
  static _HybridPublicDart? _publicBundle;
  static _HybridEncapsulateDart? _encapsulate;
  static _HybridDecapsulateDart? _decapsulate;
  static _HybridBindInviteDart? _bindInviteSecret;

  static void _open() {
    if (_library != null) return;
    final loaded = _openLibrary('shadowspeak_hybrid_create_keypair');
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
      'shadowspeak_hybrid_bind_invite_secret',
    );
    _library = loaded;
  }

  static int createKeypair() {
    _open();
    final handle = _create!();
    if (handle == 0) {
      throw StateError('Hybrides Schlüsselpaar konnte nicht erstellt werden.');
    }
    return handle;
  }

  static void freeKeypair(int handle) {
    _open();
    _free!(handle);
  }

  static Uint8List publicBundleOf(int handle) {
    _open();
    final output = calloc<Uint8>(_kHybridBundleLen);
    try {
      if (_publicBundle!(handle, output, _kHybridBundleLen) != 1) {
        throw StateError('Hybrid-Public-Bundle konnte nicht erstellt werden.');
      }
      return Uint8List.fromList(output.asTypedList(_kHybridBundleLen));
    } finally {
      output.asTypedList(_kHybridBundleLen).fillRange(0, _kHybridBundleLen, 0);
      calloc.free(output);
    }
  }

  static ({Uint8List handshake, Uint8List sessionKey}) encapsulate(
    Uint8List peerBundle,
  ) {
    _open();
    if (peerBundle.length != _kHybridBundleLen) {
      throw ArgumentError('Ungültiges hybrides Public-Bundle.');
    }
    final peerPtr = calloc<Uint8>(_kHybridBundleLen);
    final handshakePtr = calloc<Uint8>(_kHybridHandshakeLen);
    final sessionPtr = calloc<Uint8>(_kSessionKeyLen);
    final handshakeLenPtr = calloc<Uint32>();
    try {
      peerPtr.asTypedList(_kHybridBundleLen).setAll(0, peerBundle);
      if (_encapsulate!(
            peerPtr,
            _kHybridBundleLen,
            handshakePtr,
            _kHybridHandshakeLen,
            sessionPtr,
            _kSessionKeyLen,
            handshakeLenPtr,
          ) !=
          1) {
        throw StateError('Hybrid-Handshake konnte nicht erstellt werden.');
      }
      final produced = handshakeLenPtr.value;
      if (produced == 0 || produced > _kHybridHandshakeLen) {
        throw StateError('Hybrid-Handshake lieferte ungültige Länge.');
      }
      return (
        handshake: Uint8List.fromList(handshakePtr.asTypedList(produced)),
        sessionKey: Uint8List.fromList(sessionPtr.asTypedList(_kSessionKeyLen)),
      );
    } finally {
      peerPtr.asTypedList(_kHybridBundleLen).fillRange(0, _kHybridBundleLen, 0);
      handshakePtr
          .asTypedList(_kHybridHandshakeLen)
          .fillRange(0, _kHybridHandshakeLen, 0);
      sessionPtr.asTypedList(_kSessionKeyLen).fillRange(0, _kSessionKeyLen, 0);
      calloc.free(peerPtr);
      calloc.free(handshakePtr);
      calloc.free(sessionPtr);
      calloc.free(handshakeLenPtr);
    }
  }

  static Uint8List decapsulate(int handle, Uint8List handshake) {
    _open();
    if (handshake.length != _kHybridHandshakeLen) {
      throw ArgumentError('Ungültige hybride Handshake-Nachricht.');
    }
    final handshakePtr = calloc<Uint8>(_kHybridHandshakeLen);
    final sessionPtr = calloc<Uint8>(_kSessionKeyLen);
    try {
      handshakePtr.asTypedList(_kHybridHandshakeLen).setAll(0, handshake);
      if (_decapsulate!(
            handle,
            handshakePtr,
            _kHybridHandshakeLen,
            sessionPtr,
            _kSessionKeyLen,
          ) !=
          1) {
        throw StateError(
          'Hybrid-Handshake konnte nicht authentifiziert werden.',
        );
      }
      return Uint8List.fromList(sessionPtr.asTypedList(_kSessionKeyLen));
    } finally {
      handshakePtr
          .asTypedList(_kHybridHandshakeLen)
          .fillRange(0, _kHybridHandshakeLen, 0);
      sessionPtr.asTypedList(_kSessionKeyLen).fillRange(0, _kSessionKeyLen, 0);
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
    if (hybridSessionKey.length != _kSessionKeyLen ||
        inviteSecret.length != _kSessionKeyLen ||
        handshakeId.length != 16 ||
        channelId.isEmpty ||
        channelId.length > _kMaxChannelIdLen ||
        channelId.contains('\u0000')) {
      throw ArgumentError('Ungültige Eingabelänge für Invite-Key-Bindung.');
    }

    final keyPtr = calloc<Uint8>(_kSessionKeyLen);
    final secretPtr = calloc<Uint8>(_kSessionKeyLen);
    final channelUtf8Length = utf8.encode(channelId).length + 1;
    final channelPtr = channelId.toNativeUtf8(allocator: calloc);
    final handshakePtr = calloc<Uint8>(16);
    final outputPtr = calloc<Uint8>(_kSessionKeyLen);
    try {
      keyPtr.asTypedList(_kSessionKeyLen).setAll(0, hybridSessionKey);
      secretPtr.asTypedList(_kSessionKeyLen).setAll(0, inviteSecret);
      handshakePtr.asTypedList(16).setAll(0, handshakeId);
      if (_bindInviteSecret!(
            keyPtr,
            secretPtr,
            channelPtr,
            handshakePtr,
            outputPtr,
            _kSessionKeyLen,
          ) !=
          1) {
        throw StateError('Invite-gebundene Schlüsselableitung fehlgeschlagen.');
      }
      return Uint8List.fromList(outputPtr.asTypedList(_kSessionKeyLen));
    } finally {
      _zeroAndFreeNativeBytes(keyPtr, _kSessionKeyLen);
      _zeroAndFreeNativeBytes(secretPtr, _kSessionKeyLen);
      _zeroAndFreeNativeUtf8(channelPtr, channelUtf8Length);
      _zeroAndFreeNativeBytes(handshakePtr, 16);
      _zeroAndFreeNativeBytes(outputPtr, _kSessionKeyLen);
    }
  }
}


// ---------------------------------------------------------------------------
// Native bindings: session AEAD + ratchet
// ---------------------------------------------------------------------------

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

Uint8List ratchetRelaySessionKey(Uint8List currentKey) {
  return _RelayCrypto.ratchetSession(currentKey);
}

class _RelayCrypto {
  static DynamicLibrary? _library;
  static _SessionRatchetDart? _sessionRatchet;

  static void _open() {
    if (_library != null) return;
    final loaded = _openLibrary('shadowspeak_session_ratchet');
    _sessionRatchet =
        loaded.lookupFunction<_SessionRatchetNative, _SessionRatchetDart>(
      'shadowspeak_session_ratchet',
    );
    _library = loaded;
  }

  static Uint8List ratchetSession(Uint8List currentKey) {
    _open();
    if (currentKey.length != _kSessionKeyLen) {
      throw ArgumentError('Ungültiger 32-Byte-Session-Key.');
    }
    final currentPtr = calloc<Uint8>(_kSessionKeyLen);
    final nextPtr = calloc<Uint8>(_kSessionKeyLen);
    try {
      currentPtr.asTypedList(_kSessionKeyLen).setAll(0, currentKey);
      if (_sessionRatchet!(currentPtr, nextPtr, _kSessionKeyLen) != 1) {
        throw StateError('Session-Key-Ratchet ist fehlgeschlagen.');
      }
      return Uint8List.fromList(nextPtr.asTypedList(_kSessionKeyLen));
    } finally {
      currentPtr.asTypedList(_kSessionKeyLen).fillRange(0, _kSessionKeyLen, 0);
      nextPtr.asTypedList(_kSessionKeyLen).fillRange(0, _kSessionKeyLen, 0);
      calloc.free(currentPtr);
      calloc.free(nextPtr);
    }
  }
}

// ---------------------------------------------------------------------------
// Native bindings: Signal (PQXDH)
// ---------------------------------------------------------------------------

typedef _SignalIdentityPublicNative = Int32 Function(
  Pointer<Utf8>,
  Pointer<Uint8>,
  Uint32,
);
typedef _SignalIdentityPublicDart = int Function(
  Pointer<Utf8>,
  Pointer<Uint8>,
  int,
);
typedef _SignalCreateNative = Uint64 Function(
  Pointer<Utf8>,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
);
typedef _SignalCreateDart = int Function(
  Pointer<Utf8>,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
);
typedef _SignalFreeNative = Void Function(Uint64);
typedef _SignalFreeDart = void Function(int);
typedef _SignalPinNative = Int32 Function(
  Uint64,
  Pointer<Uint8>,
  Uint32,
);
typedef _SignalPinDart = int Function(int, Pointer<Uint8>, int);
typedef _SignalInitiateNative = Int32 Function(
  Uint64,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
);
typedef _SignalInitiateDart = int Function(
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
);
typedef _SignalTransformNative = Int32 Function(
  Uint64,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
);
typedef _SignalTransformDart = int Function(
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
);
typedef _SignalDecryptNative = Int32 Function(
  Uint64,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
);
typedef _SignalDecryptDart = int Function(
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
);

class SignalProtocol {
  static DynamicLibrary? _library;
  static _SignalIdentityPublicDart? _identityPublic;
  static _SignalCreateDart? _create;
  static _SignalFreeDart? _free;
  static _SignalPinDart? _pin;
  static _SignalInitiateDart? _initiate;
  static _SignalTransformDart? _encrypt;
  static _SignalDecryptDart? _decrypt;

  static void _open() {
    if (_library != null) return;
    final loaded = _openLibrary('shadowspeak_signal_identity_public');
    _identityPublic = loaded.lookupFunction<_SignalIdentityPublicNative,
        _SignalIdentityPublicDart>('shadowspeak_signal_identity_public');
    _create = loaded.lookupFunction<_SignalCreateNative, _SignalCreateDart>(
      'shadowspeak_signal_endpoint_create',
    );
    _free = loaded.lookupFunction<_SignalFreeNative, _SignalFreeDart>(
      'shadowspeak_signal_endpoint_free',
    );
    _pin = loaded.lookupFunction<_SignalPinNative, _SignalPinDart>(
      'shadowspeak_signal_endpoint_pin_peer',
    );
    _initiate =
        loaded.lookupFunction<_SignalInitiateNative, _SignalInitiateDart>(
            'shadowspeak_signal_endpoint_initiate');
    _encrypt =
        loaded.lookupFunction<_SignalTransformNative, _SignalTransformDart>(
            'shadowspeak_signal_endpoint_encrypt');
    _decrypt = loaded.lookupFunction<_SignalDecryptNative, _SignalDecryptDart>(
      'shadowspeak_signal_endpoint_decrypt',
    );
    _library = loaded;
  }

  static Uint8List identityPublic(String identitySeed) {
    if (identitySeed.trim().isEmpty) {
      throw ArgumentError('Identity-Seed darf nicht leer sein.');
    }
    _open();

    final seedUtf8Length = utf8.encode(identitySeed).length + 1;
    Pointer<Utf8>? seedPtr;
    Pointer<Uint8>? outputPtr;

    try {
      seedPtr = identitySeed.toNativeUtf8(allocator: calloc);
      outputPtr = calloc<Uint8>(_kSignalIdentityLen);

      if (_identityPublic!(seedPtr, outputPtr, _kSignalIdentityLen) != 1) {
        throw StateError('Signal-Identität konnte nicht abgeleitet werden.');
      }

      return Uint8List.fromList(
        outputPtr.asTypedList(_kSignalIdentityLen),
      );
    } finally {
      final seed = seedPtr;
      if (seed != null) {
        seed
            .cast<Uint8>()
            .asTypedList(seedUtf8Length)
            .fillRange(0, seedUtf8Length, 0);
        calloc.free(seed);
      }

      final output = outputPtr;
      if (output != null) {
        output
            .asTypedList(_kSignalIdentityLen)
            .fillRange(0, _kSignalIdentityLen, 0);
        calloc.free(output);
      }
    }
  }

  static SignalEndpoint create(String identitySeed) {
    if (identitySeed.trim().isEmpty) {
      throw ArgumentError('Identity-Seed darf nicht leer sein.');
    }
    _open();

    final seedUtf8Length = utf8.encode(identitySeed).length + 1;
    Pointer<Utf8>? seedPtr;
    Pointer<Uint8>? bundlePtr;
    Pointer<Uint32>? bundleLenPtr;
    var handle = 0;
    var ownershipTransferred = false;

    try {
      seedPtr = identitySeed.toNativeUtf8(allocator: calloc);
      bundlePtr = calloc<Uint8>(_kSignalBundleMax);
      bundleLenPtr = calloc<Uint32>();

      handle = _create!(
        seedPtr,
        bundlePtr,
        _kSignalBundleMax,
        bundleLenPtr,
      );

      if (handle == 0 ||
          bundleLenPtr.value == 0 ||
          bundleLenPtr.value > _kSignalBundleMax) {
        throw StateError('Signal-Sitzung konnte nicht initialisiert werden.');
      }

      final bundleBytes =
          Uint8List.fromList(bundlePtr.asTypedList(bundleLenPtr.value));
      final identity = identityPublic(identitySeed);
      final endpoint = SignalEndpoint._(handle, bundleBytes, identity);

      ownershipTransferred = true;
      return endpoint;
    } finally {
      try {
        if (handle != 0 && !ownershipTransferred) {
          _free!(handle);
        }
      } finally {
        final seed = seedPtr;
        if (seed != null) {
          seed
              .cast<Uint8>()
              .asTypedList(seedUtf8Length)
              .fillRange(0, seedUtf8Length, 0);
          calloc.free(seed);
        }

        final bundle = bundlePtr;
        if (bundle != null) {
          bundle
              .asTypedList(_kSignalBundleMax)
              .fillRange(0, _kSignalBundleMax, 0);
          calloc.free(bundle);
        }

        final bundleLength = bundleLenPtr;
        if (bundleLength != null) {
          bundleLength.value = 0;
          calloc.free(bundleLength);
        }
      }
    }
  }
}

class SignalEndpoint {
  final int _handle;
  final Uint8List bundle;
  final Uint8List identity;
  bool _disposed = false;

  SignalEndpoint._(this._handle, this.bundle, this.identity);

  void _ensureOpen() {
    if (_disposed) throw StateError('Signal-Sitzung ist geschlossen.');
  }

  void pinPeerIdentity(Uint8List peerIdentity) {
    _ensureOpen();
    if (peerIdentity.length != _kSignalIdentityLen) {
      throw ArgumentError(
        'Signal-Identität muss $_kSignalIdentityLen Bytes lang sein.',
      );
    }

    Pointer<Uint8>? identityPtr;
    try {
      identityPtr = calloc<Uint8>(_kSignalIdentityLen);
      final identity = identityPtr;
      identity.asTypedList(_kSignalIdentityLen).setAll(0, peerIdentity);

      if (SignalProtocol._pin!(
            _handle,
            identity,
            _kSignalIdentityLen,
          ) !=
          1) {
        throw StateError(
          'Signal-Identität konnte nicht festgeschrieben werden.',
        );
      }
    } finally {
      final identity = identityPtr;
      if (identity != null) {
        try {
          identity
              .asTypedList(_kSignalIdentityLen)
              .fillRange(0, _kSignalIdentityLen, 0);
        } finally {
          calloc.free(identity);
        }
      }
    }
  }

  void initiate(Uint8List peerBundle, Uint8List expectedIdentity) {
    _ensureOpen();
    if (peerBundle.isEmpty || peerBundle.length > _kSignalBundleMax) {
      throw ArgumentError('Signal-Bundle hat eine ungültige Länge.');
    }
    if (expectedIdentity.length != _kSignalIdentityLen) {
      throw ArgumentError('Signal-Identität hat eine ungültige Länge.');
    }

    Pointer<Uint8>? bundlePtr;
    Pointer<Uint8>? identityPtr;

    try {
      bundlePtr = calloc<Uint8>(peerBundle.length);
      identityPtr = calloc<Uint8>(_kSignalIdentityLen);

      bundlePtr.asTypedList(peerBundle.length).setAll(0, peerBundle);
      identityPtr.asTypedList(_kSignalIdentityLen).setAll(0, expectedIdentity);

      if (SignalProtocol._initiate!(
            _handle,
            bundlePtr,
            peerBundle.length,
            identityPtr,
            _kSignalIdentityLen,
          ) !=
          1) {
        throw StateError('Signal-Prekey-Bundle oder Identität ist ungültig.');
      }
    } finally {
      final identity = identityPtr;
      if (identity != null) {
        try {
          identity
              .asTypedList(_kSignalIdentityLen)
              .fillRange(0, _kSignalIdentityLen, 0);
        } finally {
          calloc.free(identity);
        }
      }

      final bundle = bundlePtr;
      if (bundle != null) {
        try {
          bundle
              .asTypedList(peerBundle.length)
              .fillRange(0, peerBundle.length, 0);
        } finally {
          calloc.free(bundle);
        }
      }
    }
  }

  Uint8List encrypt(Uint8List plaintext) {
    _ensureOpen();
    if (plaintext.isEmpty) {
      throw ArgumentError('Signal-Klartext darf nicht leer sein.');
    }
    if (plaintext.length > _kSignalMessageMax) {
      throw ArgumentError('Signal-Klartext überschreitet das Maximum.');
    }

    const capacity = _kSignalMessageMax + 2048;
    Pointer<Uint8>? plaintextPtr;
    Pointer<Uint8>? outputPtr;
    Pointer<Uint32>? outputLenPtr;

    try {
      plaintextPtr = calloc<Uint8>(plaintext.length);
      outputPtr = calloc<Uint8>(capacity);
      outputLenPtr = calloc<Uint32>();

      plaintextPtr.asTypedList(plaintext.length).setAll(0, plaintext);

      if (SignalProtocol._encrypt!(
            _handle,
            plaintextPtr,
            plaintext.length,
            outputPtr,
            capacity,
            outputLenPtr,
          ) !=
          1) {
        throw StateError('Signal-Nachricht konnte nicht verschlüsselt werden.');
      }

      final produced = outputLenPtr.value;
      if (produced == 0 || produced > capacity) {
        throw StateError('Signal-Encrypt lieferte ungültige Länge.');
      }

      return Uint8List.fromList(outputPtr.asTypedList(produced));
    } finally {
      final outputLength = outputLenPtr;
      if (outputLength != null) {
        outputLength.value = 0;
        calloc.free(outputLength);
      }

      final output = outputPtr;
      if (output != null) {
        try {
          output.asTypedList(capacity).fillRange(0, capacity, 0);
        } finally {
          calloc.free(output);
        }
      }

      final input = plaintextPtr;
      if (input != null) {
        try {
          input.asTypedList(plaintext.length).fillRange(0, plaintext.length, 0);
        } finally {
          calloc.free(input);
        }
      }
    }
  }

  ({Uint8List plaintext, Uint8List peerIdentity}) decrypt(
    Uint8List ciphertext,
  ) {
    _ensureOpen();
    if (ciphertext.isEmpty || ciphertext.length > _kSignalMessageMax + 2048) {
      throw ArgumentError('Signal-Chiffrat hat eine ungültige Länge.');
    }

    Pointer<Uint8>? ciphertextPtr;
    Pointer<Uint8>? plaintextPtr;
    Pointer<Uint32>? plaintextLenPtr;
    Pointer<Uint8>? identityPtr;
    Pointer<Uint32>? identityLenPtr;

    try {
      ciphertextPtr = calloc<Uint8>(ciphertext.length);
      plaintextPtr = calloc<Uint8>(_kSignalMessageMax);
      plaintextLenPtr = calloc<Uint32>();
      identityPtr = calloc<Uint8>(_kSignalIdentityLen);
      identityLenPtr = calloc<Uint32>();

      ciphertextPtr.asTypedList(ciphertext.length).setAll(0, ciphertext);

      if (SignalProtocol._decrypt!(
                _handle,
                ciphertextPtr,
                ciphertext.length,
                plaintextPtr,
                _kSignalMessageMax,
                plaintextLenPtr,
                identityPtr,
                _kSignalIdentityLen,
                identityLenPtr,
              ) !=
              1 ||
          identityLenPtr.value != _kSignalIdentityLen) {
        throw StateError(
            'Signal-Nachricht konnte nicht authentifiziert werden.');
      }

      final produced = plaintextLenPtr.value;
      if (produced == 0 || produced > _kSignalMessageMax) {
        throw StateError('Signal-Decrypt lieferte ungültige Länge.');
      }

      return (
        plaintext: Uint8List.fromList(plaintextPtr.asTypedList(produced)),
        peerIdentity:
            Uint8List.fromList(identityPtr.asTypedList(_kSignalIdentityLen)),
      );
    } finally {
      final identityLength = identityLenPtr;
      if (identityLength != null) {
        identityLength.value = 0;
        calloc.free(identityLength);
      }

      final identity = identityPtr;
      if (identity != null) {
        try {
          identity
              .asTypedList(_kSignalIdentityLen)
              .fillRange(0, _kSignalIdentityLen, 0);
        } finally {
          calloc.free(identity);
        }
      }

      final plaintextLength = plaintextLenPtr;
      if (plaintextLength != null) {
        plaintextLength.value = 0;
        calloc.free(plaintextLength);
      }

      final plaintext = plaintextPtr;
      if (plaintext != null) {
        try {
          plaintext
              .asTypedList(_kSignalMessageMax)
              .fillRange(0, _kSignalMessageMax, 0);
        } finally {
          calloc.free(plaintext);
        }
      }

      final inputCiphertext = ciphertextPtr;
      if (inputCiphertext != null) {
        try {
          inputCiphertext
              .asTypedList(ciphertext.length)
              .fillRange(0, ciphertext.length, 0);
        } finally {
          calloc.free(inputCiphertext);
        }
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;

    try {
      SignalProtocol._free!(_handle);
    } finally {
      bundle.fillRange(0, bundle.length, 0);
      identity.fillRange(0, identity.length, 0);
    }
  }
}

// ---------------------------------------------------------------------------
// Shared library loading
// ---------------------------------------------------------------------------

DynamicLibrary _openLibrary(String probeSymbol) {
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
        candidate.lookup<NativeFunction<Int32 Function()>>(probeSymbol);
        loaded = candidate;
        break;
      } catch (_) {}
    }
  } else {
    final overrideLib = Platform.environment['EPOKA_FFI_LIB'];
    final candidates = <String>[
      if (overrideLib != null && overrideLib.trim().isNotEmpty)
        overrideLib.trim(),
      p.normalize(p.join(Directory.current.path,
          '../target/debug/deps/libshadowspeak_core.dylib')),
      p.normalize(p.join(
          Directory.current.path, '../target/debug/libshadowspeak_core.dylib')),
      p.normalize(p.join(Directory.current.path,
          '../target/release/deps/libshadowspeak_core.dylib')),
      p.normalize(p.join(
          Directory.current.path, '../target/release/libshadowspeak_core.dylib')),
      p.normalize(p.join(Directory.current.path,
          'target/debug/deps/libshadowspeak_core.dylib')),
      p.normalize(p.join(
          Directory.current.path, 'target/debug/libshadowspeak_core.dylib')),
      p.normalize(p.join(Directory.current.path,
          'target/release/libshadowspeak_core.dylib')),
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
      'Native Verschlüsselungsbibliothek für Epoka nicht gefunden.',
    );
  }
  return loaded;
}

// ---------------------------------------------------------------------------
// Ephemeral channel session
// ---------------------------------------------------------------------------

void _zeroizeBytes(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return;
  bytes.fillRange(0, bytes.length, 0);
}

void _zeroAndFreeNativeBytes(Pointer<Uint8>? pointer, int length) {
  if (pointer == null) return;
  if (length > 0) {
    pointer.asTypedList(length).fillRange(0, length, 0);
  }
  calloc.free(pointer);
}

void _zeroAndFreeNativeUtf8(Pointer<Utf8>? pointer, int byteLengthWithNull) {
  if (pointer == null) return;
  if (byteLengthWithNull > 0) {
    pointer
        .cast<Uint8>()
        .asTypedList(byteLengthWithNull)
        .fillRange(0, byteLengthWithNull, 0);
  }
  calloc.free(pointer);
}

class EphemeralChannelSession {
  final String channelId;
  final String joinSecret;
  final int ttlSeconds;
  final Uri wsUri;
  final String relayOrigin;
  final Uint8List? sessionKey;
  final Uint8List? hybridPublicBundle;
  final Uint8List? inviteSecret;
  final Uint8List? signalBundle;
  final Uint8List? expectedPeerIdentity;
  final SignalEndpoint? signalEndpoint;
  final bool signalInvitationOwner;
  bool _zeroized = false;

  bool get isZeroized => _zeroized;

  void zeroize() {
    if (_zeroized) return;
    _zeroized = true;
    _zeroizeBytes(sessionKey);
    _zeroizeBytes(hybridPublicBundle);
    _zeroizeBytes(inviteSecret);
    _zeroizeBytes(signalBundle);
    _zeroizeBytes(expectedPeerIdentity);
  }
  int? _hybridKeypairHandle;
  bool _inviteConsumed = false;
  bool _disposed = false;

  EphemeralChannelSession({
    required this.channelId,
    required this.joinSecret,
    required this.ttlSeconds,
    required this.wsUri,
    required this.relayOrigin,
    this.sessionKey,
    this.hybridPublicBundle,
    this.inviteSecret,
    this.signalBundle,
    this.expectedPeerIdentity,
    this.signalEndpoint,
    this.signalInvitationOwner = false,
    int? hybridKeypairHandle,
  }) : _hybridKeypairHandle = hybridKeypairHandle;

  bool get isInvitationOwner => _hybridKeypairHandle != null;

  bool get canShareInvite =>
      signalInvitationOwner &&
      signalBundle != null &&
      expectedPeerIdentity != null &&
      !_inviteConsumed &&
      !_disposed;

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
    final secret = inviteSecret;
    if (secret != null) secret.fillRange(0, secret.length, 0);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _inviteConsumed = true;

    clearInviteSecret();

    try {
      disposeHybridKeypair();
    } finally {
      try {
        signalEndpoint?.dispose();
      } finally {
        final bundle = signalBundle;
        if (bundle != null) {
          bundle.fillRange(0, bundle.length, 0);
        }

        final peerIdentity = expectedPeerIdentity;
        if (peerIdentity != null) {
          peerIdentity.fillRange(0, peerIdentity.length, 0);
        }
      }
    }
  }

  String encodeInvitePayload() {
    final bundle = signalBundle;
    final endpoint = signalEndpoint;
    if (!canShareInvite ||
        bundle == null ||
        endpoint == null ||
        expectedPeerIdentity == null) {
      throw StateError('Diese Einladung ist nicht mehr teilbar.');
    }
    return jsonEncode({
      'v': 4,
      'relay_origin': relayOrigin,
      'channel_id': channelId,
      'join_secret': joinSecret,
      'ttl_seconds': ttlSeconds,
      'signal_bundle': base64Encode(bundle),
      'signal_identity_key': _hex(endpoint.identity),
    });
  }

  static EphemeralChannelSession fromInvitePayload(
    String rawPayload, {
    required String baseUrl,
    required String identitySeed,
    required Uint8List expectedPeerIdentity,
  }) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Invite-Payload darf nicht leer sein.');
    }
    if (expectedPeerIdentity.length != _kSignalIdentityLen) {
      throw ArgumentError('Erwartete Signal-Identität muss 33 Bytes haben.');
    }

    final dynamic decodedValue = jsonDecode(trimmed);
    if (decodedValue is! Map) {
      throw const FormatException('Ungültiges Invite-Format.');
    }
    final inviteVersion = decodedValue['v'];
    if (inviteVersion != 3 && inviteVersion != 4) {
      throw const FormatException(
        'Unbekannte oder ungültige Invite-Version.',
      );
    }

    final inviteRelayOrigin = RelayClient.inviteRelayOrigin(
      trimmed,
      baseUrl: baseUrl,
    );

    final channelId = decodedValue['channel_id'] is String
        ? (decodedValue['channel_id'] as String).trim()
        : '';
    final joinSecret = decodedValue['join_secret'] is String
        ? (decodedValue['join_secret'] as String).split('#').first.trim()
        : '';
    final ttlValue = decodedValue['ttl_seconds'];
    final ttl = ttlValue is num ? ttlValue.toInt() : 30;
    final bundleValue = decodedValue['signal_bundle'];
    final identityValue = decodedValue['signal_identity_key'];

    if (channelId.isEmpty ||
        channelId.length > _kMaxChannelIdLen ||
        channelId.contains('\u0000') ||
        joinSecret.isEmpty) {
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
      throw const FormatException('Invite enthält einen ungültigen TTL-Wert.');
    }
    if (bundleValue is! String || identityValue is! String) {
      throw const FormatException('Invite fehlen die Signal-Handshake-Daten.');
    }

    Uint8List? publicBundle;
    Uint8List? signalIdentity;
    final ownedPeerIdentity = Uint8List.fromList(expectedPeerIdentity);
    SignalEndpoint? endpoint;
    var ownershipTransferred = false;

    try {
      try {
        publicBundle = base64Decode(bundleValue);
        signalIdentity = _hexToBytes(identityValue);
      } on FormatException {
        throw const FormatException(
          'Invite enthält ungültige Signal-Daten.',
        );
      }

      final bundle = publicBundle;
      final identity = signalIdentity;

      if (bundle.isEmpty ||
          bundle.length > _kSignalBundleMax ||
          identity.length != _kSignalIdentityLen ||
          !_constantTimeEqual(identity, ownedPeerIdentity)) {
        throw const FormatException(
          'Invite gehört nicht zur manuell verifizierten Signal-Identität.',
        );
      }

      // Den temporären Decode-Puffer unmittelbar nach dem Vergleich löschen.
      identity.fillRange(0, identity.length, 0);
      signalIdentity = null;

      endpoint = SignalProtocol.create(identitySeed);
      endpoint.initiate(bundle, ownedPeerIdentity);

      final session = RelayClient(baseUrl: baseUrl).buildSession(
        relayOrigin: inviteRelayOrigin,
        channelId: channelId,
        joinSecret: joinSecret,
        ttlSeconds: ttl,
        signalBundle: bundle,
        expectedPeerIdentity: ownedPeerIdentity,
        signalEndpoint: endpoint,
        signalInvitationOwner: false,
      );

      ownershipTransferred = true;
      return session;
    } finally {
      signalIdentity?.fillRange(0, signalIdentity.length, 0);

      if (!ownershipTransferred) {
        try {
          endpoint?.dispose();
        } finally {
          publicBundle?.fillRange(0, publicBundle.length, 0);
          ownedPeerIdentity.fillRange(0, ownedPeerIdentity.length, 0);
        }
      }
    }
  }
}

class DecodedRelayFrame {
  final String aad;
  final int? epoch;
  final Uint8List nonce;
  final Uint8List payload;
  final void Function(DecodedRelayFrame)? _onDispose;
  bool _disposed = false;

  DecodedRelayFrame({
    required this.aad,
    required this.epoch,
    required this.nonce,
    required this.payload,
    void Function(DecodedRelayFrame)? onDispose,
  }) : _onDispose = onDispose;

  String get payloadAsText => utf8.decode(payload, allowMalformed: true);

  void dispose() {
    if (_disposed) return;
    _disposed = true;

    try {
      payload.fillRange(0, payload.length, 0);
    } finally {
      try {
        nonce.fillRange(0, nonce.length, 0);
      } finally {
        _onDispose?.call(this);
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Legacy (pre-Signal) encrypted relay session — retained for compatibility
// ---------------------------------------------------------------------------

const bool kRelayTraceLogs = bool.fromEnvironment(
  'SHADOWSPEAK_RELAY_TRACE',
  defaultValue: false,
);

void _relayTrace(String message) {
  if (kRelayTraceLogs) {
    debugPrint(message);
  }
}

class EncryptedRelaySession {
  static const List<int> _controlMagic = [0x53, 0x53, 0x48, 0x4b];
  static const List<int> _applicationMagic = [0x53, 0x53, 0x41, 0x50];
  static const int _controlVersion = 2;
  static const int _controlHeaderLength = 22;
  static const int _initControl = 1;
  static const int _hostProofControl = 2;
  static const int _guestProofControl = 3;
  static const int _finalProofControl = 4;

  final EphemeralChannelSession session;
  final WebSocket? ws;
  final void Function()? _onClosed;
  final StreamController<DecodedRelayFrame> _incomingController =
      StreamController<DecodedRelayFrame>();
  final Set<String> _seenFrameDigests = {};
  final Set<String> _seenControlDigests = {};
  final Set<DecodedRelayFrame> _pendingFrames = {};
  StreamSubscription<dynamic>? _channelSubscription;
  Completer<void>? _handshakeCompleter;
  Uint8List? _handshakeId;
  int _frameCounter = 0;
  bool _handshakeStarted = false;
  bool _ready = false;
  bool _closed = false;
  bool _cleanupComplete = false;
  bool _remoteClosed = false;

  EncryptedRelaySession({
    required this.session,
    this.ws,
    void Function()? onClosed,
  }) : _onClosed = onClosed {
    final websocket = ws;
    if (websocket != null) {
      if (kDebugMode) {
        _relayTrace('[EncryptedRelaySession] Abonniere WebSocket-Stream...');
      }
      if (kDebugMode) {
        _relayTrace('[EncryptedRelaySession] ${DateTime.now().toIso8601String()} Rufe websocket.listen auf...');
      }
      _channelSubscription = websocket
          .asyncMap<void>((event) => _handleIncomingEvent(event))
          .listen(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          if (kDebugMode) {
            debugPrint('[EncryptedRelaySession] onError: <redacted>');
          }
          _incomingController.addError(error, stackTrace);
          _failHandshake(error, stackTrace);
        },
        onDone: () {
          if (kDebugMode) {
            _relayTrace('[EncryptedRelaySession] onDone: Verbindung geschlossen '
              '(ready=$_ready, closed=$_closed, '
              'readyState=${websocket.readyState}, '
              'closeCode=${websocket.closeCode}, '
              'closeReason=${websocket.closeReason}');
          }

          _remoteClosed = true;

          if (_closed) return;

          final error = StateError(
            'Relay-WebSocket wurde unerwartet geschlossen '
            '(readyState=${websocket.readyState}, '
            'closeCode=${websocket.closeCode}).',
          );

          _ready = false;

          if (!_incomingController.isClosed) {
            _incomingController.addError(error, StackTrace.current);
          }

          _failHandshake(error, StackTrace.current);
        },
      );
    }
  }

  void rememberOutgoingFrame(Uint8List framed) {
    if (framed.length <= 8) return;
    final digest = base64Encode(framed.sublist(8));
    _seenFrameDigests.add(digest);
    if (_seenFrameDigests.length > _kMaxSeenDigests) {
      _seenFrameDigests.remove(_seenFrameDigests.first);
    }
  }

  void _rememberControlDigest(String digest) {
    if (!_seenControlDigests.add(digest)) return;
    if (_seenControlDigests.length > _kMaxSeenControlDigests) {
      _seenControlDigests.remove(_seenControlDigests.first);
    }
  }

  int get frameCounter => _frameCounter;
  bool get isReady => _ready;
  bool get isSocketOpen =>
      !_closed &&
      !_remoteClosed &&
      ws != null &&
      ws!.readyState == WebSocket.open;

  Future<void> establishHandshake({Duration? timeout}) {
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
          'PQXDH-Handshake wurde nicht rechtzeitig bestätigt.',
          handshakeTimeout,
        );
        _failHandshake(error);
        throw error;
      },
    );
  }

  Future<void> _beginHandshake() async {
    try {
      final websocket = ws;
      if (websocket == null) throw StateError('Relay-Verbindung fehlt.');
      // ready ist bei WebSocket nicht nötig
      if (_closed || session.signalInvitationOwner) return;
      final endpoint = session.signalEndpoint;
      final expectedIdentity = session.expectedPeerIdentity;
      if (endpoint == null || expectedIdentity == null) {
        throw StateError('Geprüfte Signal-Identität fehlt.');
      }
      final handshakeId = _secureRandomBytes(16);
      _handshakeId = handshakeId;
      await _sendSignalProof(_initControl, handshakeId, endpoint, 'init');
    } catch (error, stackTrace) {
      _failHandshake(error, stackTrace);
    }
  }

  Future<void> _handleIncomingEvent(dynamic event) async {
    if (event is! List<int> || event.length < 4) return;

    final isControl = event[0] == _controlMagic[0] &&
        event[1] == _controlMagic[1] &&
        event[2] == _controlMagic[2] &&
        event[3] == _controlMagic[3];

    if (isControl && event.length > _kMaxControlFrameBytes) {
      _failHandshake(
        const FormatException(
            'Handshake-Control-Frame überschreitet das Größenlimit.'),
      );
      return;
    }

    if (!isControl && event.length > 8 + _kSignalCiphertextMax) {
      return;
    }

    final raw = event is Uint8List ? event : Uint8List.fromList(event);

    if (_hasMagic(raw, _controlMagic)) {
      try {
        await _handleControl(raw);
      } catch (error, stackTrace) {
        _failHandshake(error, stackTrace);
      }
      return;
    }
    if (_hasMagic(raw, _applicationMagic)) {
      _handleApplicationFrame(raw);
    }
  }

  bool _hasMagic(Uint8List raw, List<int> magic) {
    if (raw.length < magic.length) return false;
    for (var index = 0; index < magic.length; index++) {
      if (raw[index] != magic[index]) return false;
    }
    return true;
  }

  Future<void> _handleControl(Uint8List raw) async {
    if (_closed) return;
    if (raw.length > _kMaxControlFrameBytes ||
        raw.length < _controlHeaderLength + 2) {
      throw const FormatException('Ungültige Handshake-Control-Frame-Länge.');
    }
    if (raw[4] != _controlVersion) {
      throw const FormatException('Unbekannte Handshake-Version.');
    }
    final type = raw[5];
    if (type < _initControl || type > _finalProofControl) {
      throw const FormatException('Unbekannter Handshake-Nachrichtentyp.');
    }

    final controlKey = base64Encode(raw);
    if (_seenControlDigests.contains(controlKey)) return;
    _rememberControlDigest(controlKey);

    final handshakeId = Uint8List.fromList(raw.sublist(6, 22));
    final payload = Uint8List.fromList(raw.sublist(_controlHeaderLength));

    try {
      switch (type) {
        case _initControl:
          await _handleInit(handshakeId, payload);
          break;
        case _hostProofControl:
          await _handlePeerProof(
            handshakeId,
            payload,
            expectedType: 'host-proof',
            responseType: _guestProofControl,
            responseName: 'guest-proof',
          );
          break;
        case _guestProofControl:
          await _handlePeerProof(
            handshakeId,
            payload,
            expectedType: 'guest-proof',
            responseType: _finalProofControl,
            responseName: 'final-proof',
          );
          break;
        case _finalProofControl:
          await _handleFinalProof(handshakeId, payload);
          break;
        default:
          throw const FormatException('Unbekannter Handshake-Nachrichtentyp.');
      }
    } finally {
      handshakeId.fillRange(0, handshakeId.length, 0);
      payload.fillRange(0, payload.length, 0);
    }
  }

  Future<void> _handleInit(Uint8List handshakeId, Uint8List ciphertext) async {
    if (!session.signalInvitationOwner || _ready) {
      return;
    }
    if (_handshakeId != null) {
      if (_constantTimeEqual(_handshakeId!, handshakeId)) return;
      throw StateError('Unerwarteter PQXDH-Start mit anderer Handshake-ID.');
    }
    final endpoint = session.signalEndpoint;
    if (endpoint == null) throw StateError('Signal-Sitzung fehlt.');
    _handshakeId = Uint8List.fromList(handshakeId);
    _expectProof(endpoint, ciphertext, handshakeId, 'init');
    await _sendSignalProof(
      _hostProofControl,
      handshakeId,
      endpoint,
      'host-proof',
    );
  }

  Future<void> _handlePeerProof(
    Uint8List handshakeId,
    Uint8List ciphertext, {
    required String expectedType,
    required int responseType,
    required String responseName,
  }) async {
    final ownerMismatch =
        session.signalInvitationOwner != (expectedType == 'guest-proof');
    final idMatch = _matchesHandshakeId(handshakeId);
    if (_ready || ownerMismatch || !idMatch) {
      if (kDebugMode) {
        debugPrint(
          '[Handshake] Proof-Mismatch: channel=${session.channelId} '
          'expected=<redacted>xpectedType owner=${session.signalInvitationOwner} '
          'ready=$_ready idMatch=$idMatch rxId=${_hex(handshakeId)}',
        );
      }
      throw StateError('PQXDH-Bestätigung passt nicht zur Sitzung.');
    }
    final endpoint = session.signalEndpoint;
    if (endpoint == null) throw StateError('Signal-Sitzung fehlt.');
    _expectProof(endpoint, ciphertext, handshakeId, expectedType);
    await _sendSignalProof(responseType, handshakeId, endpoint, responseName);
    if (_closed) return;
    if (responseType == _finalProofControl) _markReady();
  }

  Future<void> _handleFinalProof(
    Uint8List handshakeId,
    Uint8List ciphertext,
  ) async {
    if (session.signalInvitationOwner ||
        _ready ||
        !_matchesHandshakeId(handshakeId)) {
      throw StateError('Finale PQXDH-Bestätigung passt nicht zur Sitzung.');
    }
    final endpoint = session.signalEndpoint;
    if (endpoint == null) throw StateError('Signal-Sitzung fehlt.');
    _expectProof(endpoint, ciphertext, handshakeId, 'final-proof');
    _markReady();
  }

  void _expectProof(
    SignalEndpoint endpoint,
    Uint8List ciphertext,
    Uint8List handshakeId,
    String expectedType,
  ) {
    final result = endpoint.decrypt(ciphertext);
    try {
      final decoded = jsonDecode(utf8.decode(result.plaintext));
      if (decoded is! Map ||
          decoded['type'] != expectedType ||
          decoded['channel_id'] != session.channelId ||
          decoded['handshake_id'] != _hex(handshakeId)) {
        throw const FormatException('PQXDH-Nachweis ist ungültig.');
      }
      final expectedIdentity = session.expectedPeerIdentity;
      if (expectedIdentity == null ||
          !_constantTimeEqual(result.peerIdentity, expectedIdentity)) {
        throw StateError('Signal-Gegenstelle ist nicht verifiziert.');
      }
    } finally {
      result.plaintext.fillRange(0, result.plaintext.length, 0);
      result.peerIdentity.fillRange(0, result.peerIdentity.length, 0);
    }
  }

  Future<void> _sendSignalProof(
    int type,
    Uint8List handshakeId,
    SignalEndpoint endpoint,
    String proofType,
  ) async {
    final plaintext = Uint8List.fromList(
      utf8.encode(jsonEncode({
        'type': proofType,
        'channel_id': session.channelId,
        'handshake_id': _hex(handshakeId),
      })),
    );
    try {
      final ciphertext = endpoint.encrypt(plaintext);
      try {
        _sendControl(type, handshakeId, ciphertext);
      } finally {
        ciphertext.fillRange(0, ciphertext.length, 0);
      }
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }
  }

  void _sendControl(int type, Uint8List handshakeId, Uint8List payload) {
    if (kDebugMode) {
      _relayTrace('[EncryptedRelaySession] _sendControl: type=$type, payloadLen=${payload.length}, closed=$_closed');
    }
    if (handshakeId.length != 16 ||
        type < _initControl ||
        type > _finalProofControl ||
        payload.length < 2 ||
        payload.length + _controlHeaderLength > _kMaxControlFrameBytes ||
        _closed) {
      throw StateError('Handshake-Control-Frame kann nicht gesendet werden.');
    }

    if (!isSocketOpen) {
      throw StateError('Relay-WebSocket ist nicht mehr offen.');
    }
    final websocket = ws!;

    final frame = Uint8List(_controlHeaderLength + payload.length)
      ..setAll(0, _controlMagic)
      ..[4] = _controlVersion
      ..[5] = type
      ..setAll(6, handshakeId)
      ..setAll(_controlHeaderLength, payload);

    _rememberControlDigest(base64Encode(frame));
    websocket.add(frame);
  }

  bool _matchesHandshakeId(Uint8List handshakeId) {
    final expected = _handshakeId;
    return expected != null && _constantTimeEqual(expected, handshakeId);
  }

  void _markReady() {
    if (_ready || _closed) return;
    _ready = true;
    if (session.signalInvitationOwner) {
      session.markInviteConsumed();
      session.signalBundle?.fillRange(0, session.signalBundle!.length, 0);
    }
    final completer = _handshakeCompleter;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  void _failHandshake(Object error, [StackTrace? stackTrace]) {
    if (_closed) return;

    final wasReady = _ready;
    _ready = false;

    final completer = _handshakeCompleter;
    if (!wasReady && completer != null && !completer.isCompleted) {
      completer.completeError(error, stackTrace);
    }

    unawaited(close());
  }

  Uint8List buildFramedPayload(Uint8List plaintext, {bool rotate = false}) {
    if (kDebugMode) {
      _relayTrace('[EncryptedRelaySession] buildFramedPayload aufgerufen (ready=$_ready, closed=$_closed)');
    }
    if (!_ready || _closed || _remoteClosed) {
      throw StateError(
        'Nachrichten erst nach bestätigtem Signal-Handshake senden.',
      );
    }
    if (plaintext.isEmpty) {
      throw ArgumentError('Framed payload darf nicht leer sein.');
    }
    if (plaintext.length > _kSignalMessageMax) {
      throw ArgumentError('Klartext überschreitet das Signal-Limit.');
    }
    final endpoint = session.signalEndpoint;
    if (endpoint == null) throw StateError('Signal-Sitzung fehlt.');
    final ciphertext = endpoint.encrypt(plaintext);
    if (ciphertext.length > _kSignalCiphertextMax) {
      ciphertext.fillRange(0, ciphertext.length, 0);
      throw StateError('Signal-Nachricht überschreitet das Größenlimit.');
    }
    _frameCounter++;
    final header = ByteData(4)..setUint32(0, ciphertext.length, Endian.big);
    final frame = Uint8List(4 + 4 + ciphertext.length)
      ..setAll(0, _applicationMagic)
      ..setAll(4, header.buffer.asUint8List())
      ..setAll(8, ciphertext);
    ciphertext.fillRange(0, ciphertext.length, 0);
    return frame;
  }

  void _disposePendingFrames() {
    final pending = _pendingFrames.toList(growable: false);
    for (final frame in pending) {
      frame.dispose();
    }
  }

  void _emitApplicationFrame(Uint8List plaintext) {
    late final DecodedRelayFrame frame;
    frame = DecodedRelayFrame(
      aad: session.channelId,
      epoch: _frameCounter,
      nonce: Uint8List(0),
      payload: plaintext,
      onDispose: (disposedFrame) {
        _pendingFrames.remove(disposedFrame);
      },
    );

    _pendingFrames.add(frame);

    try {
      if (_closed || _incomingController.isClosed) {
        frame.dispose();
        return;
      }
      _incomingController.add(frame);
    } catch (_) {
      frame.dispose();
      rethrow;
    }
  }

  void _handleApplicationFrame(Uint8List raw) {
    if (!_ready || raw.length < 8) return;
    final length = ByteData.sublistView(raw).getUint32(4, Endian.big);
    if (length < 2 ||
        length > _kSignalCiphertextMax ||
        raw.length != 8 + length) {
      return;
    }
    final ciphertext = Uint8List.fromList(raw.sublist(8));
    final digest = base64Encode(ciphertext);
    if (_seenFrameDigests.contains(digest)) {
      ciphertext.fillRange(0, ciphertext.length, 0);
      return;
    }
    final endpoint = session.signalEndpoint;
    if (endpoint == null) {
      ciphertext.fillRange(0, ciphertext.length, 0);
      return;
    }
    try {
      var plaintextTransferred = false;
      final result = endpoint.decrypt(ciphertext);
      try {
        final expectedIdentity = session.expectedPeerIdentity;
        if (expectedIdentity == null ||
            !_constantTimeEqual(result.peerIdentity, expectedIdentity)) {
          throw StateError('Signal-Gegenstelle ist nicht verifiziert.');
        }
        _seenFrameDigests.add(digest);
        if (_seenFrameDigests.length > _kMaxSeenDigests) {
          _seenFrameDigests.remove(_seenFrameDigests.first);
        }
        _emitApplicationFrame(result.plaintext);
        plaintextTransferred = true;
      } finally {
        if (!plaintextTransferred) {
          result.plaintext.fillRange(0, result.plaintext.length, 0);
        }
        result.peerIdentity.fillRange(0, result.peerIdentity.length, 0);
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[EncryptedRelaySession] Decrypt-Fehler auf channel=${session.channelId} '
          '(ready=$_ready, closed=$_closed, cipherLen=${ciphertext.length}): <redacted>',
        );
      }
      final isIdentityMismatch = error is StateError &&
          error.message == 'Signal-Gegenstelle ist nicht verifiziert.';
      if (!_incomingController.isClosed) {
        _incomingController.addError(
          StateError(
            'Signal-Nachricht konnte nicht authentifiziert werden: $error',
          ),
          stackTrace,
        );
      }
      if (isIdentityMismatch) {
        _ready = false;
        Future<void>.microtask(close);
      }
    } finally {
      ciphertext.fillRange(0, ciphertext.length, 0);
    }
  }

  Future<void> sendEncryptedFrame(
    Uint8List plaintext, {
    bool rotate = false,
  }) async {
    if (!isSocketOpen) {
      throw StateError('Relay-WebSocket ist nicht mehr offen.');
    }
    final websocket = ws!;
    websocket.add(buildFramedPayload(plaintext, rotate: rotate));
  }

  Future<void>? _closeFuture;

  Future<void> close() {
    final existing = _closeFuture;
    if (existing != null) return existing;
    final future = _closeInternal();
    _closeFuture = future;
    return future;
  }

  Future<void> _closeInternal() async {
    if (kDebugMode) {
      _relayTrace('[EncryptedRelaySession] close() aufgerufen (cleanupComplete=$_cleanupComplete, closed=$_closed)');
    }
    if (_cleanupComplete) return;
    _closed = true;
    _ready = false;
    _disposePendingFrames();
    final completer = _handshakeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        StateError('Relay-Sitzung wurde vor dem Handshake geschlossen.'),
      );
    }
    try {
      await _channelSubscription?.cancel();
    } catch (_) {
    } finally {
      try {
        await ws?.close();
      } catch (_) {
      } finally {
        try {
          session.dispose();
        } finally {
          _cleanupComplete = true;
          try {
            _onClosed?.call();
          } catch (error) {
            if (kDebugMode) {
              debugPrint('[EncryptedRelaySession] onClosed-Fehler: <redacted>');
            }
          }
          if (!_incomingController.isClosed) {
            unawaited(_incomingController.close());
          }
        }
      }
    }
  }

  Stream<DecodedRelayFrame> get incomingFrames => _incomingController.stream;
}

// ---------------------------------------------------------------------------
// Relay client
// ---------------------------------------------------------------------------

class RelayClient {
  final String baseUrl;
  final RelayEndpointPool endpointPool;
  final http.Client? _httpClient;
  final Map<String, EphemeralChannelSession> _activeSessions = {};

  final FetchMode fetchMode;
  final MailboxFetcher? mailboxFetcher;

  Future<void> handleWakeSignal({Duration? maxJitter}) async {
    if (fetchMode != FetchMode.wakeOnly) return;
    await mailboxFetcher?.onWakeSignal(maxJitter: maxJitter);
  }

  RelayClient({
    String? baseUrl,
    RelayEndpointPool? endpointPool,
    http.Client? httpClient,
    this.fetchMode = FetchMode.erebosPoll,
    this.mailboxFetcher,
  })  : baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl()),
        _httpClient = httpClient,
        endpointPool = endpointPool ??
            RelayEndpointPool(
              origins: [
                if ((baseUrl ?? defaultBaseUrl()).isNotEmpty)
                  _normalizeBaseUrl(baseUrl ?? defaultBaseUrl()),
                ...defaultFallbackUrls(),
              ],
            );

  static String defaultBaseUrl() {
    const configuredUrl = String.fromEnvironment('SHADOWSPEAK_RELAY_URL');
    if (configuredUrl.isNotEmpty) return configuredUrl;
    if (kReleaseMode) return '';
    if (Platform.isAndroid) return 'http://10.0.2.2:8080';
    return 'http://127.0.0.1:8080';
  }

  static List<String> defaultFallbackUrls() {
    const raw = String.fromEnvironment(
      'SHADOWSPEAK_RELAY_FALLBACKS',
      defaultValue: '',
    );
    if (raw.trim().isEmpty) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final part in raw.split(',')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final normalized = RelayEndpointPool.normalizeOrigin(trimmed);
      if (normalized.isNotEmpty && seen.add(normalized)) {
        result.add(normalized);
      }
    }
    return List.unmodifiable(result);
  }

  static String _normalizeBaseUrl(String value) {
    if (value.isEmpty) return '';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(
        value,
        'baseUrl',
        'Relay URL must be an HTTP(S) origin without credentials or path.',
      );
    }
    return uri.origin;
  }

  /// Validiert einen Relay-Ursprung zentral.
  /// HTTP ist ausschließlich für lokale Debug-Relays zulässig.
  static String _validateRelayOrigin(String value) {
    final origin = _normalizeBaseUrl(value);
    if (origin.isEmpty) {
      throw const FormatException('Relay-Ursprung fehlt.');
    }

    final uri = Uri.parse(origin);
    if (uri.scheme == 'https') return origin;

    final host = uri.host.toLowerCase();
    const localDebugHosts = {
      'localhost',
      '127.0.0.1',
      '::1',
      '10.0.2.2',
    };

    if (uri.scheme == 'http' && kDebugMode && localDebugHosts.contains(host)) {
      return origin;
    }

    throw const FormatException(
      'Unsicherer Relay-Ursprung: HTTPS ist erforderlich. '
      'HTTP ist nur für lokale Debug-Relays erlaubt.',
    );
  }

  void _ensureRelayConfigured() {
    if (baseUrl.isEmpty) {
      throw StateError(
        'Kein Relay konfiguriert. Release-Builds benoetigen '
        '--dart-define=SHADOWSPEAK_RELAY_URL=https://relay.example.org.',
      );
    }
    _validateRelayOrigin(baseUrl);
  }

  EphemeralChannelSession buildSession({
    String? relayOrigin,
    required String channelId,
    required String joinSecret,
    required int ttlSeconds,
    required Uint8List signalBundle,
    required Uint8List expectedPeerIdentity,
    required SignalEndpoint signalEndpoint,
    required bool signalInvitationOwner,
  }) {
    if (relayOrigin == null) {
      _ensureRelayConfigured();
    }
    if (channelId.isEmpty ||
        channelId.length > _kMaxChannelIdLen ||
        channelId.contains('\u0000') ||
        joinSecret.length < 16 ||
        joinSecret.length > 256 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(joinSecret) ||
        ttlSeconds < 5 ||
        ttlSeconds > 3600 ||
        signalBundle.isEmpty ||
        signalBundle.length > _kSignalBundleMax ||
        expectedPeerIdentity.length != _kSignalIdentityLen) {
      throw ArgumentError('Ungültige Daten für Relay-Sitzung.');
    }
    final selectedOrigin = _validateRelayOrigin(relayOrigin ?? baseUrl);
    final parsedBase = Uri.parse(selectedOrigin);
    final wsScheme = parsedBase.scheme == 'https' ? 'wss' : 'ws';
    final wsBase = parsedBase
        .replace(scheme: wsScheme)
        .toString()
        .replaceFirst(RegExp(r'/$'), '');
    final uri = Uri.parse('$wsBase/ws/${Uri.encodeComponent(channelId)}');
    return EphemeralChannelSession(
      channelId: channelId,
      joinSecret: joinSecret,
      ttlSeconds: ttlSeconds,
      wsUri: uri,
      relayOrigin: selectedOrigin,
      signalBundle: signalBundle,
      expectedPeerIdentity: expectedPeerIdentity,
      signalEndpoint: signalEndpoint,
      signalInvitationOwner: signalInvitationOwner,
    );
  }

  Future<EphemeralChannelSession> createChannel({
    int ttlSeconds = 900,
    required String identitySeed,
    required Uint8List expectedPeerIdentity,
  }) async {
    _ensureRelayConfigured();

    if (ttlSeconds < 5 || ttlSeconds > 3600) {
      throw ArgumentError('TTL muss zwischen 5 und 3600 Sekunden liegen.');
    }
    if (expectedPeerIdentity.length != _kSignalIdentityLen) {
      throw ArgumentError(
        'Erforderlich ist eine verifizierte Signal-Identität.',
      );
    }

    // Die Session erhält ausschließlich eine eigene Kopie.
    final ownedPeerIdentity = Uint8List.fromList(expectedPeerIdentity);
    SignalEndpoint? endpoint;
    var ownershipTransferred = false;

    try {
      final createdEndpoint = SignalProtocol.create(identitySeed);
      endpoint = createdEndpoint;
      createdEndpoint.pinPeerIdentity(ownedPeerIdentity);

      final now = DateTime.now().toUtc();
      final candidates = endpointPool.origins.isNotEmpty
          ? endpointPool.orderedCandidates(now)
          : [baseUrl];

      http.Response? resp;
      String? successfulOrigin;
      Object? lastTransportError;

      for (final candidate in candidates) {
        final origin = _validateRelayOrigin(candidate);
        final uri = Uri.parse('$origin/channels');

        try {
          final client = _httpClient;
          final attempt = await (client != null
                  ? client.post(
                      uri,
                      headers: {'Content-Type': 'application/json'},
                      body: jsonEncode({'ttl_seconds': ttlSeconds}),
                    )
                  : http.post(
                      uri,
                      headers: {'Content-Type': 'application/json'},
                      body: jsonEncode({'ttl_seconds': ttlSeconds}),
                    ))
              .timeout(const Duration(seconds: 10));

          if (attempt.statusCode == 429 || attempt.statusCode >= 500) {
            endpointPool.recordFailure(origin, DateTime.now().toUtc());
            lastTransportError = Exception(
              'Kanal konnte nicht erstellt werden (HTTP ${attempt.statusCode})',
            );
            continue;
          }

          resp = attempt;
          successfulOrigin = origin;
          endpointPool.recordSuccess(origin);
          break;
        } on TimeoutException catch (e) {
          endpointPool.recordFailure(origin, DateTime.now().toUtc());
          lastTransportError = e;
        } on SocketException catch (e) {
          endpointPool.recordFailure(origin, DateTime.now().toUtc());
          lastTransportError = e;
        } on http.ClientException catch (e) {
          endpointPool.recordFailure(origin, DateTime.now().toUtc());
          lastTransportError = e;
        }
      }

      if (resp == null) {
        throw Exception(
          'Kanal konnte auf keinem Relay erstellt werden: $lastTransportError',
        );
      }

      if (resp.statusCode != 201) {
        final snippet = resp.body.length > 200
            ? '${resp.body.substring(0, 200)}…'
            : resp.body;
        throw Exception(
          'Kanal konnte nicht erstellt werden (HTTP ${resp.statusCode}): $snippet',
        );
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

      if (channelId.isEmpty ||
          channelId.length > _kMaxChannelIdLen ||
          joinSecret.isEmpty ||
          ttl < 5 ||
          ttl > 3600) {
        throw const FormatException(
          'Antwort beim Kanal-Aufbau enthält ungültige Daten.',
        );
      }

      final session = buildSession(
        relayOrigin: successfulOrigin ?? baseUrl,
        channelId: channelId,
        joinSecret: joinSecret,
        ttlSeconds: ttl,
        signalBundle: createdEndpoint.bundle,
        expectedPeerIdentity: ownedPeerIdentity,
        signalEndpoint: createdEndpoint,
        signalInvitationOwner: true,
      );

      // Ab hier besitzt die Session Endpoint und Identitätskopie.
      ownershipTransferred = true;
      return session;
    } finally {
      if (!ownershipTransferred) {
        try {
          endpoint?.dispose();
        } finally {
          ownedPeerIdentity.fillRange(
            0,
            ownedPeerIdentity.length,
            0,
          );
        }
      }
    }
  }

  /// Liest und validiert den Relay-Ursprung einer Einladung, ohne
  /// eine Signal-Sitzung anzulegen oder eine Netzwerkverbindung zu öffnen.
  static String inviteRelayOrigin(
    String rawPayload, {
    required String baseUrl,
  }) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Invite-Payload darf nicht leer sein.');
    }

    final dynamic decodedValue = jsonDecode(trimmed);
    if (decodedValue is! Map) {
      throw const FormatException('Ungültiges Invite-Format.');
    }

    final inviteVersion = decodedValue['v'];
    if (inviteVersion != 3 && inviteVersion != 4) {
      throw const FormatException(
        'Unbekannte oder ungültige Invite-Version.',
      );
    }

    try {
      final origin = inviteVersion == 4
          ? (decodedValue['relay_origin'] is String
              ? decodedValue['relay_origin'] as String
              : '')
          : baseUrl;

      return _validateRelayOrigin(origin);
    } on Object {
      throw const FormatException(
        'Invite enthält einen ungültigen Relay-Ursprung.',
      );
    }
  }

  EphemeralChannelSession joinFromInvite(
    String invitePayload, {
    required String identitySeed,
    required Uint8List expectedPeerIdentity,
  }) {
    return EphemeralChannelSession.fromInvitePayload(
      invitePayload,
      baseUrl: baseUrl,
      identitySeed: identitySeed,
      expectedPeerIdentity: expectedPeerIdentity,
    );
  }

  @visibleForTesting
  void registerSessionForTesting(EphemeralChannelSession session) {
    _activeSessions[session.channelId] = session;
  }

  void forgetSession(String channelId) {
    final session = _activeSessions.remove(channelId);
    session?.zeroize();
  }

  Future<void> closeChannel(String channelId) async {
    final session = _activeSessions[channelId];
    if (session == null) {
      throw StateError('Kanal besitzt kein verifiziertes Join-Secret.');
    }
    final uri = Uri.parse(
      '${session.relayOrigin}/channels/${Uri.encodeComponent(channelId)}/close',
    );
    final client = _httpClient;
    final resp = client != null
        ? await client.post(
            uri,
            headers: {
              'x-shadow-secret': session.joinSecret,
              'Content-Type': 'application/json',
            },
          )
        : await http.post(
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
    final removed = _activeSessions.remove(channelId);
    (removed ?? session).zeroize();
  }

  Future<EncryptedRelaySession> openEncryptedSession(
      EphemeralChannelSession session) async {
    if (kDebugMode) {
      _relayTrace('[openEncryptedSession] channelId=${session.channelId}, secretLen=${session.joinSecret.length}');
    }
    final ws = await WebSocket.connect(
      session.wsUri.toString(),
      headers: {
        'x-shadow-secret': session.joinSecret,
      },
      protocols: ['shadow-v1'],
      compression: const CompressionOptions(enabled: false),
    );
    _activeSessions[session.channelId] = session;
    ws.pingInterval = const Duration(seconds: 15);
    if (kDebugMode) {
      _relayTrace('[openEncryptedSession] WebSocket verbunden: readyState=${ws.readyState}, protocol=${ws.protocol}, pingInterval=${ws.pingInterval}');
    }
    return EncryptedRelaySession(
      session: session,
      ws: ws,
      onClosed: () {
        if (identical(_activeSessions[session.channelId], session)) {
          _activeSessions.remove(session.channelId);
        }
      },
    );
  }
}
