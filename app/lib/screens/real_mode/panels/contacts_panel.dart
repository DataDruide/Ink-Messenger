import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';
import '../../../widgets/app_dialogs.dart';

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
  static const Color _kOrange = Color(0xFFFF7A00);
  static const Color _kOrangeBright = Color(0xFFFF9500);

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

  int get _verifiedCount => widget.contacts.where(widget.isVerified).length;
  int get _unverifiedCount => widget.contacts.length - _verifiedCount;

  @override
  Widget build(BuildContext context) {
    final visible = _visibleContacts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildProfileHeader(context),
        const SizedBox(height: 16),
        _buildPrimaryAction(),
        const SizedBox(height: 16),
        if (widget.contacts.isNotEmpty) ...[
          _buildSearchAndFilter(context),
          const SizedBox(height: 10),
          _buildFilterChips(),
          const SizedBox(height: 10),
          _buildVerificationSummary(),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: visible.isEmpty
              ? _buildEmptyState()
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) => _ContactCardEntry(
                    key: ValueKey(visible[idx].safetyCode),
                    child: _buildContactCard(context, visible[idx]),
                  ),
                ),
        ),
      ],
    );
  }

  // -----------------------------------------------------------------
  // Profil-Header
  // -----------------------------------------------------------------
  Widget _buildProfileHeader(BuildContext context) {
    final alias = widget.aliasController.text.trim();
    final initial = alias.isEmpty ? '?' : alias[0].toUpperCase();

    return Container(
      decoration: BoxDecoration(
        color: MysticPalette.slateNight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: MysticPalette.astralCyan.withValues(alpha: 0.18),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          // Avatar mit Gradient-Ring
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  MysticPalette.astralCyan.withValues(alpha: 0.8),
                  _kOrange.withValues(alpha: 0.8),
                  MysticPalette.astralCyan.withValues(alpha: 0.8),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: MysticPalette.astralCyan.withValues(alpha: 0.25),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ],
            ),
            padding: const EdgeInsets.all(2.5),
            child: Container(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: MysticPalette.obsidian,
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: MysticPalette.astralCyan,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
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
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Namen bearbeiten',
                          child: Icon(
                            Icons.edit_rounded,
                            size: 17,
                            color: MysticPalette.mist.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Prüfcode: ${widget.mySafetyCode}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: MysticPalette.emberGold,
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Clipboard.setData(
                              ClipboardData(text: widget.mySafetyCode),
                            );
                            AppDialogs.showSnackBar(
                              context,
                              message: 'Prüfcode kopiert.',
                              tone: AppDialogTone.info,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: MysticPalette.mist.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton.filled(
            onPressed: widget.busy
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    widget.onShareProfile();
                  },
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Profil teilen',
            style: IconButton.styleFrom(
              backgroundColor: _kOrange.withValues(alpha: 0.2),
              foregroundColor: _kOrangeBright,
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Primäre Aktion
  // -----------------------------------------------------------------
  Widget _buildPrimaryAction() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: _kOrange.withValues(alpha: 0.30),
            blurRadius: 14,
            spreadRadius: 0.5,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: FilledButton.icon(
        onPressed: widget.busy
            ? null
            : () {
                HapticFeedback.lightImpact();
                widget.onShowAddContactSheet();
              },
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text(
          'Neuen Kontakt hinzufügen',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: _kOrange,
          foregroundColor: const Color(0xFF1A0D00),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Suche + Filter
  // -----------------------------------------------------------------
  Widget _buildSearchAndFilter(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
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
                filled: true,
                fillColor: MysticPalette.slateNight,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Suche leeren',
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: MysticPalette.mist.withValues(alpha: 0.18),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: MysticPalette.mist.withValues(alpha: 0.18),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _kOrange.withValues(alpha: 0.7),
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Popup-Filter bleibt erhalten (zusätzlich zu den Chips)
          PopupMenuButton<_ContactFilter>(
            tooltip: 'Filter',
            icon: const Icon(Icons.filter_list_rounded),
            initialValue: _filter,
            onSelected: (value) {
              HapticFeedback.selectionClick();
              setState(() => _filter = value);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: _ContactFilter.all, child: Text('Alle')),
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
    );
  }

  Widget _buildFilterChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          _FilterChip(
            label: 'Alle',
            count: widget.contacts.length,
            active: _filter == _ContactFilter.all,
            onTap: () => _setFilter(_ContactFilter.all),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            label: 'Verifiziert',
            count: _verifiedCount,
            active: _filter == _ContactFilter.verified,
            icon: Icons.verified_user_rounded,
            color: MysticPalette.astralCyan,
            onTap: () => _setFilter(_ContactFilter.verified),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            label: 'Nicht verifiziert',
            count: _unverifiedCount,
            active: _filter == _ContactFilter.unverified,
            icon: Icons.shield_outlined,
            color: MysticPalette.emberGold,
            onTap: () => _setFilter(_ContactFilter.unverified),
          ),
        ],
      ),
    );
  }

  void _setFilter(_ContactFilter f) {
    HapticFeedback.selectionClick();
    setState(() => _filter = f);
  }

  Widget _buildVerificationSummary() {
    final total = widget.contacts.length;
    final ratio = total == 0 ? 0.0 : _verifiedCount / total;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_rounded,
                size: 14,
                color: MysticPalette.astralCyan.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 6),
              Text(
                '$_verifiedCount von $total verifiziert',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: MysticPalette.parchment.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 4,
              backgroundColor: MysticPalette.abyss,
              valueColor: AlwaysStoppedAnimation<Color>(
                MysticPalette.astralCyan.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Empty State
  // -----------------------------------------------------------------
  Widget _buildEmptyState() {
    final hasContacts = widget.contacts.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: MysticPalette.mist.withValues(alpha: 0.08),
                border: Border.all(
                  color: MysticPalette.mist.withValues(alpha: 0.25),
                ),
              ),
              child: Icon(
                hasContacts
                    ? Icons.search_off_rounded
                    : Icons.people_outline_rounded,
                size: 34,
                color: MysticPalette.mist,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasContacts
                  ? 'Keine Treffer in dieser Ansicht.'
                  : 'Noch keine Kontakte',
              style: const TextStyle(
                color: MysticPalette.mist,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              hasContacts
                  ? 'Passe Suche oder Filter an.'
                  : 'Füge deinen ersten Kontakt hinzu, um sicher zu chatten.',
              style: TextStyle(
                fontSize: 12,
                color: MysticPalette.parchment.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
            ),
            if (!hasContacts) ...[
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: widget.busy
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        widget.onShowAddContactSheet();
                      },
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Ersten Kontakt hinzufügen'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Kontaktkarte
  // -----------------------------------------------------------------
  Widget _buildContactCard(BuildContext context, VaultContact c) {
    final verified = widget.isVerified(c);

    return Semantics(
      label: '${c.alias}, ${verified ? "verifiziert" : "nicht verifiziert"}',
      child: Dismissible(
        key: ValueKey('dismiss-${c.safetyCode}'),
        direction: widget.busy
            ? DismissDirection.none
            : DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: MysticPalette.crimsonRune.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: Colors.white,
            size: 26,
          ),
        ),
        confirmDismiss: (_) async {
          return await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Kontakt entfernen?'),
                  content: Text(
                    'Möchtest du "${c.alias}" wirklich entfernen?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Abbrechen'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: MysticPalette.crimsonRune,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Entfernen'),
                    ),
                  ],
                ),
              ) ??
              false;
        },
        onDismissed: (_) {
          HapticFeedback.mediumImpact();
          widget.onRemoveContact(c);
        },
        child: Container(
          decoration: BoxDecoration(
            color: MysticPalette.obsidian,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: verified
                  ? MysticPalette.astralCyan.withValues(alpha: 0.28)
                  : MysticPalette.emberGold.withValues(alpha: 0.20),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: (widget.busy || !verified)
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      widget.onOpenChat(c);
                    },
              onLongPress: widget.busy
                  ? null
                  : () {
                      HapticFeedback.mediumImpact();
                      _showContactMenu(context, c);
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    // Avatar
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: verified
                            ? MysticPalette.astralCyan.withValues(alpha: 0.16)
                            : MysticPalette.slateNight,
                        border: Border.all(
                          color: verified
                              ? MysticPalette.astralCyan
                                  .withValues(alpha: 0.45)
                              : MysticPalette.emberGold
                                  .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        verified
                            ? Icons.verified_user_rounded
                            : Icons.shield_outlined,
                        size: 22,
                        color: verified
                            ? MysticPalette.astralCyan
                            : MysticPalette.emberGold,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  c.alias,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (verified)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: MysticPalette.astralCyan
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'VERIFIZIERT',
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.6,
                                      color: MysticPalette.astralCyan,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Prüfcode: ${c.safetyCode}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: MysticPalette.parchment
                                  .withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Trailing-Aktionen
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (verified)
                          IconButton(
                            icon: const Icon(
                              Icons.chat_bubble_outline_rounded,
                              color: MysticPalette.emberGold,
                            ),
                            tooltip: 'Chat öffnen',
                            onPressed: widget.busy
                                ? null
                                : () {
                                    HapticFeedback.selectionClick();
                                    widget.onOpenChat(c);
                                  },
                          )
                        else
                          const Tooltip(
                            message: 'Schlüssel fehlt',
                            child: Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                Icons.link_off,
                                color: MysticPalette.mist,
                                size: 20,
                              ),
                            ),
                          ),
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert),
                          tooltip: 'Aktionen',
                          onSelected: (value) {
                            switch (value) {
                              case 'verify':
                                HapticFeedback.selectionClick();
                                widget.onUpdateVerification(c, !c.verified);
                              case 'delete':
                                HapticFeedback.mediumImpact();
                                widget.onRemoveContact(c);
                              case 'join':
                                if (c.lastChannelInvite != null) {
                                  HapticFeedback.selectionClick();
                                  widget.onJoinChat(c);
                                }
                              case 'link':
                                HapticFeedback.selectionClick();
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
                                style: TextStyle(
                                  color: MysticPalette.crimsonRune,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Long-Press-Menü (bleibt erhalten)
  // -----------------------------------------------------------------
  Future<void> _showContactMenu(
    BuildContext context,
    VaultContact c,
  ) async {
    final verified = widget.isVerified(c);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: MysticPalette.obsidian,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: verified
                            ? MysticPalette.astralCyan.withValues(alpha: 0.16)
                            : MysticPalette.emberGold.withValues(alpha: 0.16),
                      ),
                      child: Icon(
                        verified
                            ? Icons.verified_user_rounded
                            : Icons.shield_outlined,
                        color: verified
                            ? MysticPalette.astralCyan
                            : MysticPalette.emberGold,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.alias,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'Prüfcode: ${c.safetyCode}',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: MysticPalette.parchment
                                  .withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(
                  verified
                      ? Icons.chat_bubble_outline
                      : Icons.link_off,
                ),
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
                      : Icons.verified_user_rounded,
                ),
                title: Text(
                  c.verified
                      ? 'Verifizierung aufheben'
                      : 'Als verifiziert markieren',
                ),
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(sheetContext).pop();
                  widget.onUpdateVerification(c, !c.verified);
                },
              ),
              if (c.lastChannelInvite != null)
                ListTile(
                  leading: const Icon(Icons.login_rounded),
                  title: const Text('Chat beitreten'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(sheetContext).pop();
                    widget.onJoinChat(c);
                  },
                ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: MysticPalette.crimsonRune,
                ),
                title: const Text(
                  'Entfernen',
                  style: TextStyle(color: MysticPalette.crimsonRune),
                ),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  Navigator.of(sheetContext).pop();
                  widget.onRemoveContact(c);
                },
              ),
              const SizedBox(height: 8),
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

// =====================================================================
// HILFS-WIDGETS
// =====================================================================

class _FilterChip extends StatelessWidget {
  final String label;
  final int count;
  final bool active;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  const _FilterChip({
    required this.label,
    required this.count,
    required this.active,
    required this.onTap,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? const Color(0xFFFF9500);
    return Semantics(
      button: true,
      selected: active,
      label: '$label, $count',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: active
                  ? effectiveColor.withValues(alpha: 0.16)
                  : MysticPalette.slateNight,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: active
                    ? effectiveColor.withValues(alpha: 0.6)
                    : MysticPalette.mist.withValues(alpha: 0.18),
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: effectiveColor.withValues(alpha: 0.20),
                        blurRadius: 10,
                        spreadRadius: 0.5,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 14,
                    color: active
                        ? effectiveColor
                        : MysticPalette.parchment.withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: active
                        ? effectiveColor
                        : MysticPalette.parchment.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? effectiveColor.withValues(alpha: 0.25)
                        : MysticPalette.obsidian,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: active
                          ? effectiveColor
                          : MysticPalette.parchment.withValues(alpha: 0.7),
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
}

class _ContactCardEntry extends StatefulWidget {
  final Widget child;

  const _ContactCardEntry({super.key, required this.child});

  @override
  State<_ContactCardEntry> createState() => _ContactCardEntryState();
}

class _ContactCardEntryState extends State<_ContactCardEntry>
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
      begin: const Offset(0, 0.08),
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
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _controller.text.trim();
    final canSave = value.isNotEmpty;

    return AlertDialog(
      title: const Text('Eigenen Namen festlegen'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 32,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: 'z. B. Marcel',
          prefixIcon: const Icon(Icons.badge_outlined, size: 20),
          counterText: '${_controller.text.length}/32',
        ),
        onSubmitted: (v) {
          final t = v.trim();
          if (t.isNotEmpty) Navigator.of(context).pop(t);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton.icon(
          onPressed: canSave
              ? () {
                  HapticFeedback.lightImpact();
                  Navigator.of(context).pop(value);
                }
              : null,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Speichern'),
        ),
      ],
    );
  }
}