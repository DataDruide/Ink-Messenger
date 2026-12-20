
import 'package:flutter/material.dart';
import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';

class ContactsPanel extends StatelessWidget {
  final List<VaultContact> contacts;
  final String mySafetyCode;
  final TextEditingController aliasController;
  final ValueChanged<String> onUpdateAlias;
  final bool busy;
  final VoidCallback onShareProfile;
  final VoidCallback onShowAddContactSheet;
  final void Function(VaultContact, bool) onUpdateVerification;
  final void Function(VaultContact) onRemoveContact;
  final void Function(VaultContact) onOpenChat;
  final void Function(VaultContact) onJoinChat;
  final VoidCallback onShowInviteDialog;
  final bool Function(VaultContact) isVerified;

  const ContactsPanel({
    super.key,
    required this.contacts,
    required this.mySafetyCode,
    required this.aliasController,
    required this.onUpdateAlias,
    required this.busy,
    required this.onShareProfile,
    required this.onShowAddContactSheet,
    required this.onUpdateVerification,
    required this.onRemoveContact,
    required this.onOpenChat,
    required this.onJoinChat,
    required this.onShowInviteDialog,
    required this.isVerified,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildProfileHeader(context),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: busy ? null : onShowAddContactSheet,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Neuen Kontakt hinzufügen'),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: contacts.isEmpty
              ? _buildEmptyState()
              : ListView.separated(
                  itemCount: contacts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) => _buildContactCard(context, contacts[idx]),
                ),
        ),
      ],
    );
  }

  Widget _buildProfileHeader(BuildContext context) {
    return Card(
      color: MysticPalette.slateNight,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: MysticPalette.astralCyan.withValues(alpha: 0.2),
              child: Text(
                aliasController.text.isEmpty ? '?' : aliasController.text[0].toUpperCase(),
                style: const TextStyle(fontSize: 24, color: MysticPalette.astralCyan, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 16),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: busy ? null : () => _showEditAliasDialog(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                aliasController.text.trim().isEmpty ? 'Name festlegen' : aliasController.text.trim(),
                                style: Theme.of(context).textTheme.titleLarge,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.edit, size: 18, color: MysticPalette.mist),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('Prüfcode: $mySafetyCode', style: const TextStyle(color: MysticPalette.emberGold, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
            IconButton.filled(onPressed: busy ? null : onShareProfile, icon: const Icon(Icons.share), tooltip: 'Profil teilen'),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.people_outline, size: 48, color: MysticPalette.mist),
          SizedBox(height: 12),
          Text('Noch keine Kontakte', style: TextStyle(color: MysticPalette.mist)),
          Text('Füge deinen ersten Kontakt hinzu, um sicher zu chatten.', style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildContactCard(BuildContext context, VaultContact c) {
    final verified = isVerified(c);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: verified ? MysticPalette.astralCyan.withValues(alpha: 0.2) : MysticPalette.slateNight,
          child: Icon(verified ? Icons.verified_user : Icons.shield_outlined, color: verified ? MysticPalette.astralCyan : MysticPalette.emberGold),
        ),
        title: Text(c.alias, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('Prüfcode: ${c.safetyCode}', style: const TextStyle(fontSize: 11)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (verified)
              IconButton(icon: const Icon(Icons.chat_bubble_outline, color: MysticPalette.emberGold), tooltip: 'Chat öffnen', onPressed: busy ? null : () => onOpenChat(c))
            else
              const IconButton(icon: Icon(Icons.link_off, color: MysticPalette.mist), tooltip: 'Schlüssel fehlt', onPressed: null),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'verify') {
                  onUpdateVerification(c, !c.verified);
                } else if (value == 'delete') {
                  onRemoveContact(c);
                } else if (value == 'join' && c.lastChannelInvite != null) {
                  onJoinChat(c);
                } else if (value == 'link') {
                  onShowInviteDialog();
                }
              },
              itemBuilder: (context) => [
                if (c.lastChannelInvite != null) const PopupMenuItem(value: 'join', child: Text('Chat beitreten')),
                if (!verified) const PopupMenuItem(value: 'link', child: Text('Mit Schlüssel verknüpfen')),
                PopupMenuItem(value: 'verify', child: Text(c.verified ? 'Verifizierung aufheben' : 'Als verifiziert markieren')),
                const PopupMenuItem(value: 'delete', child: Text('Entfernen', style: TextStyle(color: MysticPalette.crimsonRune))),
              ],
            ),
          ],
        ),
        onTap: (busy || !verified) ? null : () => onOpenChat(c),
      ),
    );
  }

  Future<void> _showEditAliasDialog(BuildContext context) async {
    final controller = TextEditingController(text: aliasController.text);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eigenen Namen festlegen'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 32,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: 'z. B. Marcel'),
          onSubmitted: (value) => Navigator.of(ctx).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null && result.isNotEmpty) {
      onUpdateAlias(result);
    }
  }
}
