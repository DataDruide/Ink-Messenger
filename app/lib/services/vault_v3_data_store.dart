import 'dart:typed_data';

import 'vault_bridge.dart';

/// Persistiert ausschließlich V3-verschlüsselte Nutzdaten.
///
/// Kryptografie und native Speicherung sind getrennte Schnittstellen.
/// Dateisystemoperationen werden ausschließlich vom Rust-Datenspeicher
/// ausgeführt; Dart verwaltet Session-Lifecycle und Schreibreihenfolgen.
class VaultV3DataStore {
  final String vaultDirectory;
  final VaultV3DataAccess crypto;
  final VaultV3StorageAccess storage;

  VaultV3Session? _session;
  int _generation = 0;
  bool _locked = true;

  final Map<VaultV3DataDomain, Future<void>> _writeTails = {};

  VaultV3DataStore({
    required this.vaultDirectory,
    required this.crypto,
    required this.storage,
  });

  static const int _maxPlaintextBytes = 16 * 1024 * 1024;
  static const int _aeadOverheadBytes = 28;
  static const int _maxEncryptedBytes = _maxPlaintextBytes + _aeadOverheadBytes;

  void unlock(VaultV3Session session) {
    if (session.isClosed) {
      throw StateError(
        'Eine geschlossene V3-Session kann nicht verwendet werden.',
      );
    }

    _generation++;
    _session = session;
    _locked = false;
  }

  void lock() {
    _generation++;
    _locked = true;
    _session = null;
  }

  ({VaultV3Session session, int generation}) _captureSession() {
    final session = _session;

    if (_locked || session == null || session.isClosed) {
      throw StateError('V3-Datenspeicher ist gesperrt.');
    }

    return (session: session, generation: _generation);
  }

  void _ensureCurrent(VaultV3Session session, int generation) {
    if (_locked ||
        generation != _generation ||
        !identical(session, _session) ||
        session.isClosed) {
      throw StateError(
        'V3-Datenzugriff wurde durch eine Lifecycle-Änderung abgebrochen.',
      );
    }
  }

  /// Liest Chiffrat ausschließlich über den nativen Rust-Datenspeicher.
  /// null bedeutet, dass der Datensatz nicht existiert.
  Future<Uint8List?> read(VaultV3DataDomain domain) async {
    final captured = _captureSession();

    Uint8List? encrypted;
    Uint8List? decryptInput;
    Uint8List? plaintext;

    try {
      encrypted = await storage.readV3StoredData(
        baseDirectory: vaultDirectory,
        session: captured.session,
        domain: domain,
      );

      _ensureCurrent(captured.session, captured.generation);

      if (encrypted == null) return null;

      if (encrypted.length < _aeadOverheadBytes ||
          encrypted.length > _maxEncryptedBytes) {
        throw StateError('V3-Datensatz hat eine ungültige Größe.');
      }

      decryptInput = Uint8List.fromList(encrypted);

      plaintext = await crypto.decryptV3Data(
        captured.session,
        domain,
        decryptInput,
      );

      _ensureCurrent(captured.session, captured.generation);

      if (plaintext.length > _maxPlaintextBytes) {
        throw StateError(
          'Entschlüsselte V3-Daten überschreiten die erlaubte Größe.',
        );
      }

      final result = plaintext;
      plaintext = null;
      return result;
    } finally {
      plaintext?.fillRange(0, plaintext.length, 0);
      decryptInput?.fillRange(0, decryptInput.length, 0);
      encrypted?.fillRange(0, encrypted.length, 0);
    }
  }

  /// Verschlüsselt vor dem nativen atomaren Schreiben.
  ///
  /// Die Session-Generation wird bereits beim API-Aufruf erfasst.
  Future<void> write(
    VaultV3DataDomain domain,
    Uint8List plaintext,
  ) async {
    final captured = _captureSession();

    if (plaintext.length > _maxPlaintextBytes) {
      throw ArgumentError.value(
        plaintext.length,
        'plaintext',
        'V3-Nutzdaten überschreiten die erlaubte Größe.',
      );
    }

    // Eigene Kopie bereits beim API-Aufruf erstellen. Der Aufrufer
    // darf seinen ursprünglichen Puffer unabhängig davon verändern.
    final ownedPlaintext = Uint8List.fromList(plaintext);
    final previous = _writeTails[domain] ?? Future<void>.value();

    final operation = previous.then<void>(
      (_) => _writeCaptured(
        domain,
        ownedPlaintext,
        captured.session,
        captured.generation,
      ),
      onError: (Object _, StackTrace __) => _writeCaptured(
        domain,
        ownedPlaintext,
        captured.session,
        captured.generation,
      ),
    );

    _writeTails[domain] = operation;

    try {
      await operation;
    } finally {
      ownedPlaintext.fillRange(0, ownedPlaintext.length, 0);

      if (identical(_writeTails[domain], operation)) {
        _writeTails.remove(domain);
      }
    }
  }

  Future<void> _writeCaptured(
    VaultV3DataDomain domain,
    Uint8List plaintext,
    VaultV3Session session,
    int generation,
  ) async {
    _ensureCurrent(session, generation);

    final encrypted = await crypto.encryptV3Data(
      session,
      domain,
      plaintext,
    );

    try {
      _ensureCurrent(session, generation);

      if (encrypted.length < _aeadOverheadBytes ||
          encrypted.length > _maxEncryptedBytes) {
        throw StateError(
          'V3-Verschlüsselung lieferte eine ungültige Größe.',
        );
      }

      await storage.writeV3StoredData(
        baseDirectory: vaultDirectory,
        session: session,
        domain: domain,
        encrypted: encrypted,
      );

      _ensureCurrent(session, generation);
    } finally {
      encrypted.fillRange(0, encrypted.length, 0);
    }
  }

  /// Löscht ausschließlich den angegebenen Datensatz über Rust.
  Future<void> delete(VaultV3DataDomain domain) async {
    final captured = _captureSession();

    await storage.deleteV3StoredData(
      baseDirectory: vaultDirectory,
      session: captured.session,
      domain: domain,
    );

    _ensureCurrent(captured.session, captured.generation);
  }
}
