import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/models/conversation_models.dart';

void main() {
  group('GroupConversation', () {
    test('erstellt eine Gruppe mit sicheren Standardwerten', () {
      final group = GroupConversation(
        id: 'group-1',
        name: 'Projektgruppe',
        memberContactIds: ['contact-a', 'contact-b'],
        createdAtUnixSecs: 100,
        updatedAtUnixSecs: 100,
      );

      expect(group.id, 'group-1');
      expect(group.name, 'Projektgruppe');
      expect(group.mlsEpoch, 0);
      expect(group.lifecycle, GroupLifecycle.draft);
      expect(group.memberContactIds, ['contact-a', 'contact-b']);
    });

    test('Mitgliederliste ist unveränderlich', () {
      final group = GroupConversation(
        id: 'group-1',
        name: 'Team',
        memberContactIds: ['contact-a'],
        createdAtUnixSecs: 100,
        updatedAtUnixSecs: 100,
      );

      expect(
        () => group.memberContactIds.add('contact-b'),
        throwsUnsupportedError,
      );
    });

    test('weist doppelte Mitglieder zurück', () {
      expect(
        () => GroupConversation(
          id: 'group-1',
          name: 'Team',
          memberContactIds: ['contact-a', 'contact-a'],
          createdAtUnixSecs: 100,
          updatedAtUnixSecs: 100,
        ),
        throwsArgumentError,
      );
    });

    test('weist ungültige Gruppenmetadaten zurück', () {
      expect(
        () => GroupConversation(
          id: 'group-1',
          name: ' ',
          memberContactIds: [],
          createdAtUnixSecs: 100,
          updatedAtUnixSecs: 100,
        ),
        throwsArgumentError,
      );

      expect(
        () => GroupConversation(
          id: 'group-1',
          name: 'Team',
          memberContactIds: [],
          createdAtUnixSecs: 100,
          updatedAtUnixSecs: 100,
          mlsEpoch: -1,
        ),
        throwsArgumentError,
      );
    });

    test('copyWith aktualisiert Mitglieder und MLS-Epoch', () {
      final original = GroupConversation(
        id: 'group-1',
        name: 'Team',
        memberContactIds: ['contact-a'],
        createdAtUnixSecs: 100,
        updatedAtUnixSecs: 100,
      );

      final updated = original.copyWith(
        memberContactIds: ['contact-a', 'contact-b'],
        mlsEpoch: 2,
        lifecycle: GroupLifecycle.awaitingMls,
        updatedAtUnixSecs: 200,
      );

      expect(updated.id, original.id);
      expect(updated.memberContactIds.length, 2);
      expect(updated.mlsEpoch, 2);
      expect(updated.lifecycle, GroupLifecycle.awaitingMls);
      expect(updated.updatedAtUnixSecs, 200);
      expect(original.memberContactIds.length, 1);
      expect(original.mlsEpoch, 0);
    });

    test('erzeugt einen einheitlichen Gruppen-Unterhaltungseintrag', () {
      final group = GroupConversation(
        id: 'group-1',
        name: 'Entwicklung',
        memberContactIds: ['contact-a'],
        createdAtUnixSecs: 100,
        updatedAtUnixSecs: 200,
      );

      final entry = group.toEntry();

      expect(entry.id, 'group-1');
      expect(entry.type, ConversationType.group);
      expect(entry.title, 'Entwicklung');
      expect(entry.updatedAtUnixSecs, 200);
    });
  });
}
