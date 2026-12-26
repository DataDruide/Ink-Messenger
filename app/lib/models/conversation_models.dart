// Gemeinsame Typen für die spätere Unterhaltungsübersicht.
//
// Enthält ausschließlich Metadaten, niemals kryptografische Schlüssel
// oder unverschlüsselte Nachrichteninhalte.

enum ConversationType {
  direct,
  group,
}

enum GroupLifecycle {
  draft,
  awaitingMls,
  active,
  unavailable,
}

// Einheitlicher Eintrag für Einzel- und Gruppenunterhaltungen.
class ConversationEntry {
  final String id;
  final ConversationType type;
  final String title;
  final int updatedAtUnixSecs;
  final int unreadCount;

  const ConversationEntry({
    required this.id,
    required this.type,
    required this.title,
    required this.updatedAtUnixSecs,
    this.unreadCount = 0,
  })  : assert(id != ''),
        assert(title != ''),
        assert(updatedAtUnixSecs >= 0),
        assert(unreadCount >= 0);
}

// Lokale Gruppenmetadaten.
//
// memberContactIds referenziert ausschließlich Kontakte aus dem Real-Vault.
// MLS-Schlüsselmaterial und Welcome-Nachrichten gehören ausdrücklich
// nicht in dieses UI-Modell.
class GroupConversation {
  final String id;
  final String name;
  final List<String> memberContactIds;
  final int createdAtUnixSecs;
  final int updatedAtUnixSecs;
  final int mlsEpoch;
  final GroupLifecycle lifecycle;

  GroupConversation({
    required this.id,
    required this.name,
    required List<String> memberContactIds,
    required this.createdAtUnixSecs,
    required this.updatedAtUnixSecs,
    this.mlsEpoch = 0,
    this.lifecycle = GroupLifecycle.draft,
  }) : memberContactIds = List.unmodifiable(memberContactIds) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Darf nicht leer sein.');
    }
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Darf nicht leer sein.');
    }
    if (createdAtUnixSecs < 0 || updatedAtUnixSecs < 0) {
      throw ArgumentError('Zeitstempel dürfen nicht negativ sein.');
    }
    if (mlsEpoch < 0) {
      throw ArgumentError.value(mlsEpoch, 'mlsEpoch');
    }
    if (this.memberContactIds.any((id) => id.trim().isEmpty)) {
      throw ArgumentError('Mitglieder-IDs dürfen nicht leer sein.');
    }
    if (this.memberContactIds.toSet().length != this.memberContactIds.length) {
      throw ArgumentError('Doppelte Mitglieder sind nicht erlaubt.');
    }
  }

  ConversationEntry toEntry() {
    return ConversationEntry(
      id: id,
      type: ConversationType.group,
      title: name,
      updatedAtUnixSecs: updatedAtUnixSecs,
    );
  }

  GroupConversation copyWith({
    String? name,
    List<String>? memberContactIds,
    int? updatedAtUnixSecs,
    int? mlsEpoch,
    GroupLifecycle? lifecycle,
  }) {
    return GroupConversation(
      id: id,
      name: name ?? this.name,
      memberContactIds: memberContactIds ?? this.memberContactIds,
      createdAtUnixSecs: createdAtUnixSecs,
      updatedAtUnixSecs: updatedAtUnixSecs ?? this.updatedAtUnixSecs,
      mlsEpoch: mlsEpoch ?? this.mlsEpoch,
      lifecycle: lifecycle ?? this.lifecycle,
    );
  }
}
