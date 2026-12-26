import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

typedef _PublicNative = Int32 Function(
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
);
typedef _PublicDart = int Function(
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
);

typedef _SignNative = Int32 Function(
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
);
typedef _SignDart = int Function(
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
);

typedef _VerifyNative = Int32 Function(
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
);
typedef _VerifyDart = int Function(
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint8>,
  int,
);

/// Ed25519-Geräteidentität auf Basis von shadowspeak-core.
/// Der Identity-Seed wird als Base64-kodierte Folge von 32 Bytes übergeben.
class DeviceIdentity {
  DeviceIdentity._();

  static const int _seedLength = 32;
  static const int _publicLength = 32;
  static const int _signatureLength = 64;
  static const int _maxMessageLength = 64 * 1024;

  static DynamicLibrary? _library;
  static _PublicDart? _public;
  static _SignDart? _sign;
  static _VerifyDart? _verify;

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
          candidate.lookup<NativeFunction<_PublicNative>>(
            'shadowspeak_device_identity_public',
          );
          loaded = candidate;
          break;
        } catch (_) {}
      }
    } else {
      // EPOKA_HARDENING_PATCH_V2
      final overrideLib = Platform.environment['EPOKA_FFI_LIB'];
      final paths = <String>[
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
      for (final path in paths) {
        if (File(path).existsSync()) {
          loaded = DynamicLibrary.open(path);
          break;
        }
      }
    }

    if (loaded == null) {
      throw StateError('shadowspeak-core konnte nicht geladen werden.');
    }

    _public = loaded.lookupFunction<_PublicNative, _PublicDart>(
      'shadowspeak_device_identity_public',
    );
    _sign = loaded.lookupFunction<_SignNative, _SignDart>(
      'shadowspeak_device_identity_sign',
    );
    _verify = loaded.lookupFunction<_VerifyNative, _VerifyDart>(
      'shadowspeak_device_identity_verify',
    );
    _library = loaded;
  }

  static Uint8List _decodeSeed(String encodedSeed) {
    if (encodedSeed.trim().isEmpty) {
      throw ArgumentError('Identity-Seed darf nicht leer sein.');
    }

    late final Uint8List bytes;
    try {
      bytes = Uint8List.fromList(base64Decode(encodedSeed));
    } on FormatException {
      throw ArgumentError('Identity-Seed ist kein gültiger Base64-Wert.');
    }

    if (bytes.length != _seedLength) {
      bytes.fillRange(0, bytes.length, 0);
      throw ArgumentError('Identity-Seed muss genau 32 Bytes enthalten.');
    }
    return bytes;
  }

  static void _checkMessage(Uint8List message) {
    if (message.isEmpty || message.length > _maxMessageLength) {
      throw ArgumentError('Ungültige Nachrichtenlänge.');
    }
  }

  static Uint8List publicKey(String encodedSeed) {
    final seed = _decodeSeed(encodedSeed);
    try {
      _open();
      final seedPtr = calloc<Uint8>(_seedLength);
      final outputPtr = calloc<Uint8>(_publicLength);
      try {
        seedPtr.asTypedList(_seedLength).setAll(0, seed);
        if (_public!(
              seedPtr,
              _seedLength,
              outputPtr,
              _publicLength,
            ) !=
            1) {
          throw StateError('Geräte-Public-Key konnte nicht abgeleitet werden.');
        }
        return Uint8List.fromList(outputPtr.asTypedList(_publicLength));
      } finally {
        seedPtr.asTypedList(_seedLength).fillRange(0, _seedLength, 0);
        outputPtr.asTypedList(_publicLength).fillRange(0, _publicLength, 0);
        calloc.free(seedPtr);
        calloc.free(outputPtr);
      }
    } finally {
      seed.fillRange(0, seed.length, 0);
    }
  }

  static Uint8List sign(String encodedSeed, Uint8List message) {
    _checkMessage(message);
    final seed = _decodeSeed(encodedSeed);
    try {
      _open();
      final seedPtr = calloc<Uint8>(_seedLength);
      final messagePtr = calloc<Uint8>(message.length);
      final outputPtr = calloc<Uint8>(_signatureLength);
      try {
        seedPtr.asTypedList(_seedLength).setAll(0, seed);
        messagePtr.asTypedList(message.length).setAll(0, message);

        if (_sign!(
              seedPtr,
              _seedLength,
              messagePtr,
              message.length,
              outputPtr,
              _signatureLength,
            ) !=
            1) {
          throw StateError('Gerätenachricht konnte nicht signiert werden.');
        }
        return Uint8List.fromList(
          outputPtr.asTypedList(_signatureLength),
        );
      } finally {
        seedPtr.asTypedList(_seedLength).fillRange(0, _seedLength, 0);
        messagePtr.asTypedList(message.length).fillRange(
              0,
              message.length,
              0,
            );
        outputPtr.asTypedList(_signatureLength).fillRange(
              0,
              _signatureLength,
              0,
            );
        calloc.free(seedPtr);
        calloc.free(messagePtr);
        calloc.free(outputPtr);
      }
    } finally {
      seed.fillRange(0, seed.length, 0);
    }
  }

  static bool verify({
    required Uint8List publicKey,
    required Uint8List signature,
    required Uint8List message,
  }) {
    if (publicKey.length != _publicLength ||
        signature.length != _signatureLength) {
      return false;
    }
    _checkMessage(message);
    _open();

    final publicPtr = calloc<Uint8>(_publicLength);
    final signaturePtr = calloc<Uint8>(_signatureLength);
    final messagePtr = calloc<Uint8>(message.length);
    try {
      publicPtr.asTypedList(_publicLength).setAll(0, publicKey);
      signaturePtr.asTypedList(_signatureLength).setAll(0, signature);
      messagePtr.asTypedList(message.length).setAll(0, message);

      return _verify!(
            publicPtr,
            _publicLength,
            signaturePtr,
            _signatureLength,
            messagePtr,
            message.length,
          ) ==
          1;
    } finally {
      publicPtr.asTypedList(_publicLength).fillRange(0, _publicLength, 0);
      signaturePtr.asTypedList(_signatureLength).fillRange(
            0,
            _signatureLength,
            0,
          );
      messagePtr.asTypedList(message.length).fillRange(
            0,
            message.length,
            0,
          );
      calloc.free(publicPtr);
      calloc.free(signaturePtr);
      calloc.free(messagePtr);
    }
  }
}
