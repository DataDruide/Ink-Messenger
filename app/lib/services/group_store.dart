import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shadowspeak_app/models/conversation_models.dart';
import 'package:shadowspeak_app/services/contact_store.dart';

/// Verschlüsselter Speicher für lokale Gruppenmetadaten.
/// MLS-Schlüsselmaterial und Nachrichten gehören ausdrücklich nicht hierher.
class GroupStore {
  final String? customDir;
  final String? vaultPin;

  bool _unlocked = false;
  List<GroupConversation> _groups = [];

  GroupStore({this.customDir, this.vaultPin});

  bool get isUnlocked => _unlocked;

  List<GroupConversation> get groups =>
      _unlocked ? List.unmodifiable(_groups) : const [];

  String get _cryptoContext => customDir ?? 'shadowspeak-default-vault';

  Future<Directory> _realDir() async {
    final baseDir = customDir ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          'shadowspeak_vault',
        );
    final dir = Directory(p.join(baseDir, 'real_mode'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> _encryptedFile() async =>
      File(p.join((await _realDir()).path, 'groups.enc'));

  Future<void> unlockForRealMode() async {
    if (_unlocked) return;

    if (vaultPin == null || vaultPin!.trim().isEmpty) {
      throw StateError(
        'Gruppen benötigen einen gültigen Real-Vault-PIN. '
        'Unverschlüsselter Speicher ist nicht erlaubt.',
      );
    }

    _groups = [];
    final file = await _encryptedFile();

    if (await file.exists()) {
      try {
        final encrypted = await file.readAsBytes();
        final plaintext = VaultCrypto.decrypt(
          pin: vaultPin!,
          context: _cryptoContext,
          aad: VaultCrypto.groupStoreAad,
          ciphertext: Uint8List.fromList(encrypted),
        );
        _hydrate(utf8.decode(plaintext));
      } catch (_) {
        _groups = [];
        throw StateError(
          'Gruppen konnten nicht authentifiziert oder geladen werden.',
        );
      }
    }

    _unlocked = true;
  }

  void _hydrate(String raw) {
    final decoded = jsonDecode(raw);

    if (decoded is! Map<String, dynamic> || decoded['v'] != 1) {
      throw const FormatException('Ungültiges Gruppenformat.');
    }

    final entries = decoded['groups'];
    if (entries is! List) {
      throw const FormatException('Gruppenliste fehlt.');
    }

    final loaded = entries.map((entry) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException('Ungültiger Gruppeneintrag.');
      }

      final lifecycle = GroupLifecycle.values.where(
        (value) => value.name == entry['lifecycle'],
      );
      if (lifecycle.isEmpty) {
        throw const FormatException('Ungültiger Gruppenstatus.');
      }

      final members = entry['member_contact_ids'];
      if (members is! List || members.any((id) => id is! String)) {
        throw const FormatException('Ungültige Gruppenmitglieder.');
      }

      return GroupConversation(
        id: entry['id'] as String,
        name: entry['name'] as String,
        memberContactIds: members.cast<String>(),
        createdAtUnixSecs: entry['created_at'] as int,
        updatedAtUnixSecs: entry['updated_at'] as int,
        mlsEpoch: entry['mls_epoch'] as int,
        lifecycle: lifecycle.first,
      );
    }).toList(growable: false);

    if (loaded.map((group) => group.id).toSet().length != loaded.length) {
      throw const FormatException('Doppelte Gruppen-IDs.');
    }

    _groups = loaded;
  }

  Future<void> addOrUpdate(GroupConversation group) async {
    _requireUnlocked();

    final updated = [..._groups];
    final index = updated.indexWhere((item) => item.id == group.id);

    if (index < 0) {
      updated.add(group);
    } else {
      updated[index] = group;
    }

    await _persist(updated);
    _requireUnlocked();
    _groups = updated;
  }

  Future<void> remove(String groupId) async {
    _requireUnlocked();

    final updated =
        _groups.where((group) => group.id != groupId).toList(growable: false);

    await _persist(updated);
    _requireUnlocked();
    _groups = updated;
  }

  GroupConversation? findById(String groupId) {
    _requireUnlocked();
    for (final group in _groups) {
      if (group.id == groupId) return group;
    }
    return null;
  }

  void lock() {
    _unlocked = false;
    _groups = [];
  }

  void _requireUnlocked() {
    if (!_unlocked) {
      throw StateError('Gruppen sind im gesperrten Zustand nicht verfügbar.');
    }
  }

  Future<void> _persist([List<GroupConversation>? snapshot]) async {
    _requireUnlocked();
    final baseDir = customDir ??
        (await getApplicationSupportDirectory()).path;
    await VaultCrypto.cacheVaultSalt(baseDir);
    final groupsToPersist = snapshot ?? _groups;

    final payload = jsonEncode({
      'v': 1,
      'groups': groupsToPersist
          .map((group) => {
                'id': group.id,
                'name': group.name,
                'member_contact_ids': group.memberContactIds,
                'created_at': group.createdAtUnixSecs,
                'updated_at': group.updatedAtUnixSecs,
                'mls_epoch': group.mlsEpoch,
                'lifecycle': group.lifecycle.name,
              })
          .toList(),
    });

    final encrypted = VaultCrypto.encrypt(
      pin: vaultPin!,
      context: _cryptoContext,
      aad: VaultCrypto.groupStoreAad,
      plaintext: Uint8List.fromList(utf8.encode(payload)),
    );

    final target = await _encryptedFile();
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsBytes(encrypted, flush: true);

    if (Platform.isLinux || Platform.isMacOS) {
      try {
        await Process.run('chmod', ['600', temporary.path]);
      } catch (_) {}
    }

    // Auf macOS ersetzt rename() das vorhandene Ziel atomar.
    // Die bisherige Datei bleibt erhalten, falls das Schreiben
    // der temporären Datei vorher fehlschlägt.
    await temporary.rename(target.path);
  }
}
