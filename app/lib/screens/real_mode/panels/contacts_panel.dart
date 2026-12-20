import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';

enum _ContactFilter { all, verified, unverified }

class ContactsPanel extends StatefulWidget {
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
  State<ContactsPanel> createState() => _ContactsPanelState();
}

class _ContactsPanelState extends State<ContactsPanel> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  _ContactFilter _filter = _ContactFilter.all;
  String _searchQuery = '';
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<VaultContact> get _visibleContacts {
    Iterable<VaultContact> result = widget.contacts;

    switch (_filter) {
      case _ContactFilter.verified:
        result = result.where(widget.isVerified);
      case _ContactFilter.unverified:
        result = result.where((c) => !widget.isVerified(c));
      case _ContactFilter.all:
        break;
    }

    final query = _searchQuery.trim().toLowerCase();
    if (query.isNotEmpty) {
      result = result.where((c) {
        return c.alias.toLowerCase().contains(query) ||
            c.safetyCode.toLowerCase().contains(query);
      });
    }

    final list = result.toList();
    list.sort((a, b) {
      final aVerified = widget.isVerified(a);
      final bVerified = widget.isVerified(b);
      if (aVerified != bVerified) return aVerified ? -1 : 1;
      return a.alias.toLowerCase().compareTo(b.alias.toLowerCase());
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleContacts;
    final verifiedCount =
        widget.contacts.where(widget.isVerified).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildProfileHeader(context),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: widget.busy ? null : widget.onShowAddContactSheet,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Neuen Kontakt hinzufügen'),
        ),
        const SizedBox(height: 16),
        if (widget.contacts.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: (value) {
                      _searchDebounce?.cancel();
                      _searchDebounce = Timer(
                        const Duration(milliseconds: 250),
                        () {
                          if (mounted) {
                            setState(() => _searchQuery = value);
                          }
                        },
                      );
                    },
                    onTapOutside: (_) => _searchFocus.unfocus(),
                    decoration: InputDecoration(
                      hintText: 'Kontakte durchsuchen…',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<_ContactFilter>(
                  tooltip: 'Filter',
                  icon: const Icon(Icons.filter_list_rounded),
                  initialValue: _filter,
                  onSelected: (value) {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = value);
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _ContactFilter.all,
                      child: Text('Alle'),
                    ),
                    PopupMenuItem(
                      value: _ContactFilter.verified,
                      child: Text('Verifiziert'),
                    ),
                    PopupMenuItem(
                      value: _ContactFilter.unverified,
                      child: Text('Nicht verifiziert'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '$verifiedCount von ${widget.contacts.length} verifiziert',
              style: TextStyle(
                fontSize: 12,
                color: MysticPalette.parchment.withValues(alpha: 0.6),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: visible.isEmpty
              ? _buildEmptyState()
              : ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) =>
                      _buildContactCard(context, visible[idx]),
                ),
        ),
      ],
    );
  }

  Widget _buildProfileHeader(BuildContext context) {
    final alias = widget.aliasController.text.trim();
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
                alias.isEmpty ? '?' : alias[0].toUpperCase(),
                style: const TextStyle(
                  fontSize: 24,
                  color: MysticPalette.astralCyan,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: widget.busy
                    ? null
                    : () => _showEditAliasDialog(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              alias.isEmpty ? 'Name festlegen' : alias,
                              style: Theme.of(context).textTheme.titleLarge,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.edit,
                            size: 18,
                            color: MysticPalette.mist,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Prüfcode: ${widget.mySafetyCode}',
                        style: const TextStyle(
                          color: MysticPalette.emberGold,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton.filled(
              onPressed: widget.busy ? null : widget.onShareProfile,
              icon: const Icon(Icons.share),
              tooltip: 'Profil teilen',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final hasContacts = widget.contacts.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasContacts
                  ? Icons.search_off_rounded
                  : Icons.people_outline,
              size: 48,
              color: MysticPalette.mist,
            ),
            const SizedBox(height: 12),
            Text(
              hasContacts
                  ? 'Keine Treffer in dieser Ansicht.'
                  : 'Noch keine Kontakte',
              style: const TextStyle(color: MysticPalette.mist),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              hasContacts
                  ? 'Passe Suche oder Filter an.'
                  : 'Füge deinen ersten Kontakt hinzu, um sicher zu chatten.',
              style: const TextStyle(fontSize: 12),
              textAlign: TextAlign.center,
            ),
            if (!hasContacts) ...[
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: widget.busy ? null : widget.onShowAddContactSheet,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Ersten Kontakt hinzufügen'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildContactCard(BuildContext context, VaultContact c) {
    final verified = widget.isVerified(c);
    return Semantics(
      label: '${c.alias}, ${verified ? "verifiziert" : "nicht verifiziert"}',
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: (widget.busy || !verified) ? null : () => widget.onOpenChat(c),
          onLongPress: widget.busy ? null : () => _showContactMenu(context, c),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            leading: CircleAvatar(
              backgroundColor: verified
                  ? MysticPalette.astralCyan.withValues(alpha: 0.2)
                  : MysticPalette.slateNight,
              child: Icon(
                verified ? Icons.verified_user : Icons.shield_outlined,
                color: verified
                    ? MysticPalette.astralCyan
                    : MysticPalette.emberGold,
              ),
            ),
            title: Text(
              c.alias,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'Prüfcode: ${c.safetyCode}',
              style: const TextStyle(fontSize: 11),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (verified)
                  IconButton(
                    icon: const Icon(
                      Icons.chat_bubble_outline,
                      color: MysticPalette.emberGold,
                    ),
                    tooltip: 'Chat öffnen',
                    onPressed:
                        widget.busy ? null : () => widget.onOpenChat(c),
                  )
                else
                  const IconButton(
                    icon: Icon(Icons.link_off, color: MysticPalette.mist),
                    tooltip: 'Schlüssel fehlt',
                    onPressed: null,
                  ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) {
                    switch (value) {
                      case 'verify':
                        widget.onUpdateVerification(c, !c.verified);
                      case 'delete':
                        widget.onRemoveContact(c);
                      case 'join':
                        if (c.lastChannelInvite != null) {
                          widget.onJoinChat(c);
                        }
                      case 'link':
                        widget.onShowInviteDialog();
                    }
                  },
                  itemBuilder: (context) => [
                    if (c.lastChannelInvite != null)
                      const PopupMenuItem(
                        value: 'join',
                        child: Text('Chat beitreten'),
                      ),
                    if (!verified)
                      const PopupMenuItem(
                        value: 'link',
                        child: Text('Mit Schlüssel verknüpfen'),
                      ),
                    PopupMenuItem(
                      value: 'verify',
                      child: Text(
                        c.verified
                            ? 'Verifizierung aufheben'
                            : 'Als verifiziert markieren',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Entfernen',
                        style: TextStyle(color: MysticPalette.crimsonRune),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showContactMenu(
      BuildContext context, VaultContact c) async {
    HapticFeedback.mediumImpact();
    final verified = widget.isVerified(c);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(verified
                    ? Icons.chat_bubble_outline
                    : Icons.link_off),
                title: Text(
                  verified ? 'Chat öffnen' : 'Schlüssel fehlt',
                ),
                enabled: verified && !widget.busy,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (verified) widget.onOpenChat(c);
                },
              ),
              ListTile(
                leading: Icon(
                  c.verified
                      ? Icons.verified_user_outlined
                      : Icons.verified_user,
                ),
                title: Text(
                  c.verified
                      ? 'Verifizierung aufheben'
                      : 'Als verifiziert markieren',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onUpdateVerification(c, !c.verified);
                },
              ),
              if (c.lastChannelInvite != null)
                ListTile(
                  leading: const Icon(Icons.login_rounded),
                  title: const Text('Chat beitreten'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onJoinChat(c);
                  },
                ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: MysticPalette.crimsonRune,
                ),
                title: const Text(
                  'Entfernen',
                  style: TextStyle(color: MysticPalette.crimsonRune),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onRemoveContact(c);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showEditAliasDialog(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) =>
          _EditAliasDialog(initialValue: widget.aliasController.text),
    );
    final trimmed = result?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed != widget.aliasController.text.trim()) {
      widget.onUpdateAlias(trimmed);
    }
  }
}

class _EditAliasDialog extends StatefulWidget {
  final String initialValue;

  const _EditAliasDialog({required this.initialValue});

  @override
  State<_EditAliasDialog> createState() => _EditAliasDialogState();
}

class _EditAliasDialogState extends State<_EditAliasDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Eigenen Namen festlegen'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 32,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: 'z. B. Marcel'),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}