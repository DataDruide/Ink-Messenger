import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:shadowspeak_app/models/decoy_note.dart';

/// Persistenz für Decoy-Notizen als JSON-Datei im App-Documents-Verzeichnis.
///
/// Bewusst kein Vault/FFI: Der Decoy-Modus ist Tarnung – eine plausible
/// Klartext-JSON-Datei simuliert eine normale Notiz-App.
class DecoyNoteStore {
  static const String _fileName = 'decoy_notes.json';
  static const String _backupFileName = 'decoy_notes.json.bak';

  final Future<Directory> Function() _directoryProvider;

  DecoyNoteStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  Future<File> _file() async {
    final dir = await _directoryProvider();
    return File(p.join(dir.path, _fileName));
  }

  Future<File> _backupFile() async {
    final dir = await _directoryProvider();
    return File(p.join(dir.path, _backupFileName));
  }

  Future<List<DecoyNote>> load() async {
    final primary = await _file();
    final fromPrimary = await _tryRead(primary);
    if (fromPrimary != null) return fromPrimary;

    final backup = await _backupFile();
    final fromBackup = await _tryRead(backup);
    if (fromBackup != null) {
      try {
        await primary.writeAsString(
          jsonEncode(DecoyNote.envelope(fromBackup)),
          flush: true,
        );
      } catch (_) {}
      return fromBackup;
    }
    return const <DecoyNote>[];
  }

  Future<List<DecoyNote>?> _tryRead(File file) async {
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const <DecoyNote>[];
      final decoded = jsonDecode(raw);
      return DecoyNote.listFromEnvelope(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(List<DecoyNote> notes) async {
    final file = await _file();
    final backup = await _backupFile();
    try {
      if (await file.exists()) {
        await file.copy(backup.path);
      }
      final payload = jsonEncode(DecoyNote.envelope(notes));
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }

  Future<void> clear() async {
    for (final f in [await _file(), await _backupFile()]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
