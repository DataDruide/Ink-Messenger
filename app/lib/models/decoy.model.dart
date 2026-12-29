import 'package:flutter/foundation.dart';

/// Datenmodell für eine Notiz im Decoy-Modus.
///
/// Bewusst schlank gehalten (kein Code-Gen), analog zu [VaultContact].
/// Serialisierung ist manuell, damit das JSON-Schema explizit und
/// versionierbar bleibt.
@immutable
class DecoyNote {
  /// Aktuelle Schema-Version für Persistenz.
  /// Bei Breaking Changes erhöhen und in [fromJson] migrieren.
  static const int schemaVersion = 1;

  final String id;
  final String title;
  final String subtitle;
  final String category;
  final bool done;
  final DateTime createdAt;
  final DateTime updatedAt;

  const DecoyNote({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.done,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Erzeugt eine neue Notiz mit frischer ID und Zeitstempeln.
  factory DecoyNote.create({
    required String title,
    required String subtitle,
    required String category,
    bool done = false,
  }) {
    final now = DateTime.now().toUtc();
    return DecoyNote(
      id: _generateId(),
      title: title,
      subtitle: subtitle,
      category: category,
      done: done,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Kollisionsfreie ID: Zeitstempel + Zufallsanteil.
  static String _generateId() {
    final micros = DateTime.now().toUtc().microsecondsSinceEpoch;
    final rand = DateTime.now().microsecondsSinceEpoch % 100000;
    return 'note_${micros}_$rand';
  }

  DecoyNote copyWith({
    String? id,
    String? title,
    String? subtitle,
    String? category,
    bool? done,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DecoyNote(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      category: category ?? this.category,
      done: done ?? this.done,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Robustes Parsing: fehlende/falsche Felder werden mit Defaults
  /// aufgefüllt, statt eine Exception zu werfen.
  factory DecoyNote.fromJson(Map<String, dynamic> map) {
    final now = DateTime.now().toUtc();
    final createdAtRaw = map['createdAt'];
    final updatedAtRaw = map['updatedAt'];
    final createdAt = createdAtRaw is String
        ? DateTime.tryParse(createdAtRaw)?.toUtc() ?? now
        : now;
    final updatedAt = updatedAtRaw is String
        ? DateTime.tryParse(updatedAtRaw)?.toUtc() ?? createdAt
        : createdAt;

    return DecoyNote(
      id: (map['id'] as String?)?.trim().isNotEmpty == true
          ? (map['id'] as String).trim()
          : _generateId(),
      title: (map['title'] as String?)?.trim() ?? '',
      subtitle: (map['subtitle'] as String?)?.trim() ?? '',
      category: (map['category'] as String?)?.trim().isNotEmpty == true
          ? (map['category'] as String).trim()
          : 'Haushalt',
      done: map['done'] is bool ? map['done'] as bool : false,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'category': category,
        'done': done,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  /// Für Persistenz-Wrapper (Liste von Notizen).
  static Map<String, dynamic> envelope(List<DecoyNote> notes) =>
      <String, dynamic>{
        'schemaVersion': schemaVersion,
        'notes': notes.map((n) => n.toJson()).toList(growable: false),
      };

  /// Liest Envelope oder Legacy-Liste (nur Array).
  static List<DecoyNote> listFromEnvelope(dynamic decoded) {
    final List<dynamic> rawList;
    if (decoded is Map<String, dynamic>) {
      final notes = decoded['notes'];
      rawList = notes is List ? notes : const <dynamic>[];
    } else if (decoded is List) {
      rawList = decoded;
    } else {
      return const <DecoyNote>[];
    }
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(DecoyNote.fromJson)
        .where((n) => n.title.isNotEmpty)
        .toList(growable: false);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DecoyNote &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          subtitle == other.subtitle &&
          category == other.category &&
          done == other.done &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        subtitle,
        category,
        done,
        createdAt,
        updatedAt,
      );

  @override
  String toString() =>
      'DecoyNote(id: $id, title: $title, category: $category, done: $done)';
}
