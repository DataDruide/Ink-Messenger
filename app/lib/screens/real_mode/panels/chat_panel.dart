import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../models/conversation_models.dart';
import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';
import '../../../widgets/app_dialogs.dart';
import '../chat_helpers.dart';
import '../real_mode_controller.dart';

class ChatPanel extends StatelessWidget {
  static const Color _primaryOrange = Color(0xFFFF7A00);
  static const Color _brightOrange = Color(0xFFFF9500);
  static const Color _onOrangeDark = Color(0xFF1A0D00);

  final RealModeController controller;
  final bool hasSession;
  final bool isReady;
  final TextEditingController messageController;
  final bool rotateOnSend;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onOpenChannel;
  final VoidCallback onJoinChannel;
  final void Function(bool) onToggleRotation;
  final VoidCallback onCloseChannel;
  final List<ChatMessage> feedItems;
  final List<VaultContact> contacts;
  final bool Function(VaultContact) isVerifiedContact;
  final ValueChanged<VaultContact> onOpenContactChat;
  final List<GroupConversation> groups;
  final bool groupsReady;
  final String? groupStoreError;
  final Future<void> Function(String name, List<String> memberIds)
      onCreateGroup;

  const ChatPanel({
    super.key,
    required this.controller,
    required this.hasSession,
    required this.isReady,
    required this.messageController,
    required this.rotateOnSend,
    required this.busy,
    required this.onSend,
    required this.onOpenChannel,
    required this.onJoinChannel,
    required this.onToggleRotation,
    required this.onCloseChannel,
    required this.feedItems,
    required this.contacts,
    required this.isVerifiedContact,
    required this.onOpenContactChat,
    required this.groups,
    required this.groupsReady,
    required this.groupStoreError,
    required this.onCreateGroup,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildSessionHeader(context, hasSession, isReady),
        Expanded(
          child: hasSession
              ? _buildTimeline(context, isReady, feedItems)
              : _buildEmptyState(context),
        ),
        if (hasSession) _buildMessageComposer(context, isReady),
      ],
    );
  }

  // -----------------------------------------------------------------
  // HEADER
  // -----------------------------------------------------------------
  Widget _buildSessionHeader(
    BuildContext context,
    bool hasSession,
    bool isReady,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian,
        border: const Border(
          bottom: BorderSide(color: MysticPalette.slateNight, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 40),
          Expanded(
            child: Column(
              children: [
                Text(
                  hasSession ? 'Sicherer Chat' : 'Chat',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    letterSpacing: 0.2,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (hasSession) ...[
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StatusDot(
                        active: isReady,
                        color:
                            isReady ? _brightOrange : MysticPalette.emberGold,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isReady
                            ? (rotateOnSend
                                ? 'Verschlüsselt · Rotation aktiv'
                                : 'Verschlüsselt')
                            : 'Verbinde…',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color:
                              isReady ? _brightOrange : MysticPalette.emberGold,
                        ),
                      ),
                      if (hasSession && isReady && rotateOnSend) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _primaryOrange.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _primaryOrange.withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Text(
                            'AUTO',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: _brightOrange,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (hasSession)
            IconButton(
              tooltip: 'Kanal schließen',
              icon: const Icon(Icons.close_rounded, color: MysticPalette.mist),
              onPressed: busy
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onCloseChannel();
                    },
            )
          else
            const SizedBox(width: 40),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // EMPTY STATE
  // -----------------------------------------------------------------
  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) {
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * 12),
                  child: child,
                ),
              );
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: _primaryOrange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(
                      color: _primaryOrange.withValues(alpha: 0.35),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _primaryOrange.withValues(alpha: 0.18),
                        blurRadius: 24,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.forum_outlined,
                    size: 40,
                    color: _brightOrange,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Dein sicherer Raum',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Erstelle einen kurzlebigen Chat oder tritt mit einer Einladung bei. Nachrichten werden erst nach bestätigtem Handshake freigeschaltet.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        height: 1.4,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _FeatureChip(
                      icon: Icons.lock_outline_rounded,
                      label: 'Ende-zu-Ende',
                    ),
                    _FeatureChip(
                      icon: Icons.hourglass_bottom_rounded,
                      label: 'Kurzlebig',
                    ),
                    _FeatureChip(
                      icon: Icons.visibility_off_outlined,
                      label: 'Kein Tracking',
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _buildConversationShortcuts(context),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _primaryOrange,
                      foregroundColor: _onOrangeDark,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            onOpenChannel();
                          },
                    icon: const Icon(Icons.add_comment_outlined),
                    label: const Text(
                      'Chat starten',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _brightOrange,
                      side: BorderSide(
                        color: _primaryOrange.withValues(alpha: 0.65),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            onJoinChannel();
                          },
                    icon: const Icon(Icons.login),
                    label: const Text(
                      'Einladung einfügen',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // GESPRÄCHSEINSTIEGE
  // -----------------------------------------------------------------
  Widget _buildConversationShortcuts(BuildContext context) {
    final verifiedContacts = contacts.where(isVerifiedContact).toList()
      ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.forum_outlined,
              size: 18,
              color: MysticPalette.astralCyan,
            ),
            const SizedBox(width: 8),
            Text(
              'Unterhaltungen',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (verifiedContacts.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: MysticPalette.obsidian,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: MysticPalette.slateNight,
              ),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: MysticPalette.mist,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Noch keine verifizierten Kontakte. '
                    'Füge zuerst einen Kontakt hinzu und bestätige seinen Schlüssel.',
                  ),
                ),
              ],
            ),
          )
        else
          ...verifiedContacts.map(
            (contact) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: MysticPalette.obsidian,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: busy ? null : () => onOpenContactChat(contact),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: MysticPalette.astralCyan.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          radius: 20,
                          backgroundColor: MysticPalette.slateNight,
                          child: Icon(
                            Icons.verified_user_rounded,
                            color: MysticPalette.astralCyan,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                contact.alias,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              const Text(
                                'Verifizierter Kontakt',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: MysticPalette.mist,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: MysticPalette.astralCyan,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
        _buildGroupsSection(context, verifiedContacts),
      ],
    );
  }

  Widget _buildGroupsSection(
    BuildContext context,
    List<VaultContact> verifiedContacts,
  ) {
    final sortedGroups = [...groups]
      ..sort((a, b) => b.updatedAtUnixSecs.compareTo(a.updatedAtUnixSecs));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: MysticPalette.emberGold.withValues(alpha: 0.30),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.groups_2_outlined,
                color: MysticPalette.emberGold,
                size: 22,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Gruppen',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${sortedGroups.length}',
                style: const TextStyle(
                  color: MysticPalette.mist,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            groupStoreError ??
                (groupsReady
                    ? 'Gruppen werden lokal verschlüsselt gespeichert. '
                        'MLS-Nachrichten sind noch nicht freigeschaltet.'
                    : 'Der verschlüsselte Gruppenspeicher ist noch nicht verfügbar.'),
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: MysticPalette.mist,
            ),
          ),
          if (sortedGroups.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...sortedGroups.map(
              (group) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: MysticPalette.slateNight.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _showGroupDetails(context, group),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            radius: 19,
                            backgroundColor: MysticPalette.obsidian,
                            child: Icon(
                              Icons.groups_rounded,
                              color: MysticPalette.emberGold,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  group.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${group.memberContactIds.length + 1} Mitglieder · MLS ausstehend',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: MysticPalette.mist,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: MysticPalette.emberGold,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: !groupsReady || busy || verifiedContacts.length < 2
                ? null
                : () => _showCreateGroupDialog(context, verifiedContacts),
            icon: const Icon(Icons.group_add_outlined),
            label: const Text('Gruppe vorbereiten'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _brightOrange,
              side: BorderSide(
                color: _primaryOrange.withValues(alpha: 0.65),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          if (verifiedContacts.length < 2)
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text(
                'Für eine Gruppe benötigst du mindestens zwei verifizierte Kontakte.',
                style: TextStyle(
                  fontSize: 11,
                  color: MysticPalette.mist,
                ),
              ),
            ),
          const SizedBox(height: 8),
          const Row(
            children: [
              Icon(
                Icons.lock_clock_outlined,
                size: 14,
                color: MysticPalette.emberGold,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Gruppennachrichten bleiben bis zur vollständigen MLS-Integration gesperrt.',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: MysticPalette.emberGold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateGroupDialog(
    BuildContext context,
    List<VaultContact> verifiedContacts,
  ) async {
    final nameController = TextEditingController();
    final selectedIds = <String>{};

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final canCreate =
              nameController.text.trim().isNotEmpty && selectedIds.length >= 2;

          return AlertDialog(
            backgroundColor: MysticPalette.obsidian,
            title: const Text('Gruppe vorbereiten'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Gruppenname',
                      style: TextStyle(
                        color: MysticPalette.mist,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 7),
                    TextField(
                      controller: nameController,
                      maxLength: 48,
                      autofocus: true,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'z. B. Projektteam',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Verifizierte Mitglieder auswählen',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    ...verifiedContacts.map(
                      (contact) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: selectedIds.contains(contact.id),
                        activeColor: _primaryOrange,
                        title: Text(contact.alias),
                        subtitle: const Text('Schlüssel verifiziert'),
                        onChanged: (selected) {
                          setDialogState(() {
                            if (selected == true) {
                              selectedIds.add(contact.id);
                            } else {
                              selectedIds.remove(contact.id);
                            }
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${selectedIds.length} von mindestens 2 Mitgliedern ausgewählt',
                      style: const TextStyle(
                        fontSize: 12,
                        color: MysticPalette.mist,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: canCreate
                    ? () {
                        final name = nameController.text.trim();
                        final ids = selectedIds.toList(growable: false);
                        Navigator.pop(dialogContext);
                        onCreateGroup(name, ids);
                      }
                    : null,
                child: const Text('Gruppe speichern'),
              ),
            ],
          );
        },
      ),
    );

    nameController.dispose();
  }

  void _showGroupDetails(
    BuildContext context,
    GroupConversation group,
  ) {
    final members = group.memberContactIds.map((id) {
      for (final contact in contacts) {
        if (contact.id == id) return contact.alias;
      }
      return 'Unbekannter Kontakt';
    }).toList();

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: MysticPalette.obsidian,
        title: Row(
          children: [
            const Icon(
              Icons.groups_rounded,
              color: MysticPalette.emberGold,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                group.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mitglieder',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ...members.map(
                (name) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 17,
                        color: MysticPalette.astralCyan,
                      ),
                      const SizedBox(width: 9),
                      Expanded(child: Text(name)),
                    ],
                  ),
                ),
              ),
              const Divider(height: 24),
              const Row(
                children: [
                  Icon(
                    Icons.lock_clock_outlined,
                    color: MysticPalette.emberGold,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'MLS noch nicht aktiviert',
                      style: TextStyle(
                        color: MysticPalette.emberGold,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                'Epoch: ${group.mlsEpoch}\n'
                'Status: ${group.lifecycle.name}\n\n'
                'Diese Gruppe ist lokal gespeichert. '
                'Es werden noch keine Gruppennachrichten übertragen.',
                style: const TextStyle(
                  color: MysticPalette.mist,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // TIMELINE
  // -----------------------------------------------------------------
  Widget _buildTimeline(
    BuildContext context,
    bool isReady,
    List<ChatMessage> items,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isReady ? _brightOrange : MysticPalette.mist)
                      .withValues(alpha: 0.10),
                  border: Border.all(
                    color: (isReady ? _brightOrange : MysticPalette.mist)
                        .withValues(alpha: 0.30),
                  ),
                ),
                child: Icon(
                  isReady ? Icons.mark_chat_unread_outlined : Icons.lock_clock,
                  size: 30,
                  color: isReady ? _brightOrange : MysticPalette.mist,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isReady
                    ? 'Noch keine Nachrichten'
                    : 'Warte auf bestätigten Handshake',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                isReady
                    ? 'Deine Unterhaltung beginnt hier.'
                    : 'Der Composer wird nach der Bestätigung freigeschaltet.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      itemCount: items.length,
      itemBuilder: (_, index) {
        final message = items[index];
        final prev = index + 1 < items.length ? items[index + 1] : null;
        final isFirstInGroup =
            prev == null || prev.isOutgoing != message.isOutgoing;
        return _AnimatedMessageEntry(
          key: ValueKey('${message.hashCode}-$index'),
          child: _buildMessage(context, message, isFirstInGroup),
        );
      },
    );
  }

  Widget _buildMessage(
    BuildContext context,
    ChatMessage message,
    bool isFirstInGroup,
  ) {
    final alignment =
        message.isOutgoing ? Alignment.centerRight : Alignment.centerLeft;
    final bubbleColor = message.isOutgoing
        ? _primaryOrange.withValues(alpha: 0.18)
        : MysticPalette.slateNight;
    final accentColor =
        message.isOutgoing ? _brightOrange : MysticPalette.astralCyan;

    return Padding(
      padding: EdgeInsets.only(
        top: isFirstInGroup ? 10 : 3,
        bottom: 3,
        left: 2,
        right: 2,
      ),
      child: Align(
        alignment: alignment,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          child: GestureDetector(
            onLongPress: () {
              HapticFeedback.mediumImpact();
              Clipboard.setData(ClipboardData(text: message.text));
              AppDialogs.showSnackBar(
                context,
                message: 'Nachricht kopiert.',
                tone: AppDialogTone.info,
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(message.isOutgoing ? 16 : 4),
                  bottomRight: Radius.circular(message.isOutgoing ? 4 : 16),
                ),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.42),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isFirstInGroup)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          message.isOutgoing
                              ? Icons.north_east_rounded
                              : Icons.south_west_rounded,
                          size: 14,
                          color: accentColor,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          message.isOutgoing ? 'Du' : 'Gegenstelle',
                          style: TextStyle(
                            color: accentColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  if (isFirstInGroup) const SizedBox(height: 6),
                  SelectableText(
                    message.text,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                          height: 1.35,
                        ),
                  ),
                  if (controller.showTechnicalDetails) ...[
                    const SizedBox(height: 8),
                    Theme(
                      data: Theme.of(context).copyWith(
                        dividerColor: Colors.transparent,
                      ),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'Technische Details',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: MysticPalette.mist.withValues(alpha: 0.85),
                          ),
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SelectableText(
                              message.aad,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: MysticPalette.mist,
                                    fontSize: 10,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // EMOJI PICKER
  // -----------------------------------------------------------------
  void _openEmojiPicker(BuildContext context) {
    controller.touchActivity();
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: MysticPalette.obsidian,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: SizedBox(
          height: 340,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(
                  color: MysticPalette.mist.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: EmojiPicker(
                  onEmojiSelected: (_, emoji) {
                    HapticFeedback.lightImpact();
                    controller.touchActivity();
                    final current = messageController.value;
                    final text = current.text;
                    final start = current.selection.start >= 0
                        ? current.selection.start
                        : text.length;
                    final end = current.selection.end >= 0
                        ? current.selection.end
                        : text.length;
                    final updatedText =
                        text.replaceRange(start, end, emoji.emoji);
                    final nextOffset = start + emoji.emoji.length;
                    messageController.value = TextEditingValue(
                      text: updatedText,
                      selection: TextSelection.collapsed(offset: nextOffset),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // COMPOSER
  // -----------------------------------------------------------------
  Widget _buildMessageComposer(BuildContext context, bool isReady) {
    final canSend = isReady && !busy;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian,
        border: const Border(
          top: BorderSide(color: MysticPalette.slateNight, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Emoji einfügen',
              icon: Icon(
                Icons.emoji_emotions_outlined,
                color: isReady ? _brightOrange : MysticPalette.mist,
              ),
              onPressed: isReady ? () => _openEmojiPicker(context) : null,
            ),
            Expanded(
              child: _ComposerField(
                controller: messageController,
                enabled: canSend,
                onChanged: () => controller.touchActivity(),
                onSubmitted: () {
                  if (canSend) {
                    controller.touchActivity();
                    onSend();
                  }
                },
              ),
            ),
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconButton(
                  tooltip: 'Datei anhängen (bald)',
                  icon: const Icon(
                    Icons.attach_file,
                    color: MysticPalette.mist,
                  ),
                  onPressed: isReady
                      ? () {
                          HapticFeedback.selectionClick();
                          controller.touchActivity();
                          AppDialogs.showSnackBar(
                            context,
                            message: 'Datei-Anhang folgt bald.',
                            tone: AppDialogTone.info,
                          );
                        }
                      : null,
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: _primaryOrange,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'bald',
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        color: _onOrangeDark,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
            _SendButton(
              enabled: canSend,
              onPressed: () {
                controller.touchActivity();
                onSend();
              },
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================================
// HILFS-WIDGETS
// =====================================================================

class _StatusDot extends StatefulWidget {
  final bool active;
  final Color color;

  const _StatusDot({required this.active, required this.color});

  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.active) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _StatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _c.repeat(reverse: true);
    } else if (!widget.active && oldWidget.active) {
      _c.stop();
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final pulse = widget.active ? 0.6 + 0.4 * _c.value : 1.0;
        return Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: 0.55 * pulse),
                blurRadius: 6 + 4 * pulse,
                spreadRadius: 0.5,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FeatureChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _FeatureChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: MysticPalette.slateNight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: MysticPalette.astralCyan.withValues(alpha: 0.22),
        ),
        boxShadow: [
          // Weicher Tiefenschatten
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
          // Dezenter Cyan-Glow
          BoxShadow(
            color: MysticPalette.astralCyan.withValues(alpha: 0.10),
            blurRadius: 10,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: MysticPalette.astralCyan.withValues(alpha: 0.12),
              border: Border.all(
                color: MysticPalette.astralCyan.withValues(alpha: 0.30),
              ),
            ),
            child: Icon(
              icon,
              size: 11,
              color: MysticPalette.astralCyan,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: MysticPalette.parchment.withValues(alpha: 0.90),
              shadows: [
                Shadow(
                  color: MysticPalette.astralCyan.withValues(alpha: 0.30),
                  blurRadius: 4,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedMessageEntry extends StatefulWidget {
  final Widget child;

  const _AnimatedMessageEntry({super.key, required this.child});

  @override
  State<_AnimatedMessageEntry> createState() => _AnimatedMessageEntryState();
}

class _AnimatedMessageEntryState extends State<_AnimatedMessageEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _fade = CurvedAnimation(parent: _c, curve: Curves.easeOut);
    _slide = Tween(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

class _ComposerField extends StatefulWidget {
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  const _ComposerField({
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.onSubmitted,
  });

  @override
  State<_ComposerField> createState() => _ComposerFieldState();
}

class _ComposerFieldState extends State<_ComposerField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChange() => setState(() {});
  void _onTextChange() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final hasText = widget.controller.text.isNotEmpty;
    final len = widget.controller.text.length;
    final focused = _focus.hasFocus;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        TextField(
          controller: widget.controller,
          focusNode: _focus,
          enabled: widget.enabled,
          style: const TextStyle(color: Colors.white),
          minLines: 1,
          maxLines: 4,
          textInputAction: TextInputAction.send,
          onChanged: (_) => widget.onChanged(),
          onSubmitted: (_) => widget.onSubmitted(),
          decoration: InputDecoration(
            hintText: 'Nachricht schreiben…',
            filled: true,
            fillColor: MysticPalette.slateNight,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide(
                color: _primaryOrangeAlpha(0.25),
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide(
                color: _primaryOrangeAlpha(0.25),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide(
                color: focused ? _kOrange : _primaryOrangeAlpha(0.45),
                width: focused ? 1.6 : 1,
              ),
            ),
            suffixIcon: hasText
                ? Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.check_circle_outline_rounded,
                      size: 16,
                      color: _kOrangeBright.withValues(alpha: 0.7),
                    ),
                  )
                : null,
          ),
        ),
        if (len > 200)
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 12),
            child: Text(
              '$len Zeichen',
              style: TextStyle(
                fontSize: 10,
                color: MysticPalette.mist.withValues(alpha: 0.7),
              ),
            ),
          ),
      ],
    );
  }
}

const Color _kOrange = Color(0xFFFF7A00);
const Color _kOrangeBright = Color(0xFFFF9500);

Color _primaryOrangeAlpha(double a) => _kOrange.withValues(alpha: a);

class _SendButton extends StatefulWidget {
  final bool enabled;
  final VoidCallback onPressed;

  const _SendButton({required this.enabled, required this.onPressed});

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.enabled
          ? () {
              HapticFeedback.lightImpact();
              widget.onPressed();
            }
          : null,
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.enabled ? _kOrange : MysticPalette.slateNight,
            boxShadow: widget.enabled
                ? [
                    BoxShadow(
                      color: _kOrange.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 0.5,
                    ),
                  ]
                : null,
          ),
          child: Icon(
            Icons.send_rounded,
            color:
                widget.enabled ? const Color(0xFF1A0D00) : MysticPalette.mist,
            size: 20,
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// INVITE WAITING BANNER
// =====================================================================

class InviteWaitingBanner extends StatelessWidget {
  const InviteWaitingBanner({
    super.key,
    required this.isExpired,
    required this.onShare,
    required this.onCopy,
    required this.onRecreate,
  });

  final bool isExpired;
  final VoidCallback onShare;
  final VoidCallback onCopy;
  final VoidCallback onRecreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isExpired ? MysticPalette.crimsonRune : _kOrangeBright;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: color.withValues(alpha: 0.08),
            blurRadius: 14,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.12),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Icon(
              isExpired ? Icons.schedule : Icons.lock_clock,
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isExpired
                  ? 'Einladung abgelaufen – erstelle eine neue für den Chat.'
                  : 'Warte auf dein Gegenüber – Einladung ist kopiert.',
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.3),
            ),
          ),
          if (isExpired)
            FilledButton.tonal(
              onPressed: () {
                HapticFeedback.lightImpact();
                onRecreate();
              },
              style: FilledButton.styleFrom(
                backgroundColor: color.withValues(alpha: 0.18),
                foregroundColor: color,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Neu erstellen',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          else ...[
            IconButton(
              tooltip: 'Kopieren',
              onPressed: () {
                HapticFeedback.selectionClick();
                onCopy();
              },
              icon: Icon(Icons.copy_rounded, color: color),
            ),
            FilledButton.tonal(
              onPressed: () {
                HapticFeedback.lightImpact();
                onShare();
              },
              style: FilledButton.styleFrom(
                backgroundColor: color.withValues(alpha: 0.18),
                foregroundColor: color,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Teilen',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
