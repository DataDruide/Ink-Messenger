import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';
import '../chat_helpers.dart';

class DashboardPanel extends StatelessWidget {
  final bool hasSession;

  /// true bedeutet: Der PQXDH-Handshake wurde erfolgreich abgeschlossen.
  final bool isReady;

  final List<VaultContact> contacts;

  /// Aus Kompatibilitätsgründen vorhanden.
  /// Die Dashboard-Anzeige berechnet den Schlüsselstatus selbst.
  final int verifiedCount;

  /// Konfiguriertes Zeitlimit, keine Aussage über die tatsächliche
  /// Ausführung eines Hintergrund- oder Lifecycle-Timers.
  final int inactivityThresholdSecs;

  /// Diese Einstellung wird derzeit nicht in buildFramedPayload umgesetzt.
  final bool rotateOnSend;

  final bool busy;
  final ValueChanged<VaultContact> onOpenChat;

  final VoidCallback? onAddContact;
  final VoidCallback? onShareProfile;
  final VoidCallback? onLockVault;
  final ValueChanged<bool>? onRotateOnSendChanged;

  /// Prüft die lokale Chat-Berechtigung für einen Kontakt.
  /// Das Ergebnis ist ausdrücklich kein Nachweis eines persönlichen
  /// Sicherheitscode-Abgleichs.
  final bool Function(VaultContact)? isVerified;

  const DashboardPanel({
    super.key,
    required this.hasSession,
    required this.isReady,
    required this.contacts,
    required this.verifiedCount,
    required this.inactivityThresholdSecs,
    required this.rotateOnSend,
    required this.busy,
    required this.onOpenChat,
    this.onAddContact,
    this.onShareProfile,
    this.onLockVault,
    this.onRotateOnSendChanged,
    this.isVerified,
  });

  bool _hasUsableSignalKey(VaultContact contact) {
    return contact.verified &&
        RegExp(r'^[A-Fa-f0-9]{66}$').hasMatch(contact.signalIdentityKey);
  }

  bool _canOpenChat(VaultContact contact) {
    return isVerified?.call(contact) ?? _hasUsableSignalKey(contact);
  }

  int get _signalKeyCount {
    return contacts.where(_canOpenChat).length;
  }

  String get _connectionStatus {
    if (isReady) return 'Handshake bestätigt';
    if (hasSession) return 'Verbindung wird geprüft';
    return 'Kein aktiver Chat-Kanal';
  }

  IconData get _connectionIcon {
    if (isReady) return Icons.verified_user_rounded;
    if (hasSession) return Icons.sync_rounded;
    return Icons.link_off_rounded;
  }

  Color get _connectionColor {
    if (isReady) return MysticPalette.astralCyan;
    if (hasSession) return MysticPalette.mist;
    return MysticPalette.emberGold;
  }

  @override
  Widget build(BuildContext context) {
    final signalKeyCount = _signalKeyCount;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _ConnectionOverviewCard(
          status: _connectionStatus,
          icon: _connectionIcon,
          accent: _connectionColor,
          isReady: isReady,
          hasSession: hasSession,
        ),
        const SizedBox(height: 12),

        // Aktuelle Verbindungs- und Kontaktübersicht
        Row(
          children: [
            Expanded(
              child: DashboardStatusCard(
                icon: _connectionIcon,
                label: 'Chat',
                value: isReady
                    ? 'Bereit'
                    : hasSession
                        ? 'Prüfung'
                        : 'Getrennt',
                accent: _connectionColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DashboardStatusCard(
                icon: Icons.key_rounded,
                label: 'Signal-Schlüssel',
                value: '$signalKeyCount/${contacts.length}',
                accent: MysticPalette.astralCyan,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Bestehende Schnellaktionen
        _QuickActionsRow(
          busy: busy,
          onAddContact: onAddContact,
          onShareProfile: onShareProfile,
          onLockVault: onLockVault,
        ),
        const SizedBox(height: 12),

        // Tatsächliche Zustände statt künstlichem Sicherheits-Score
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Aktueller Schutzstatus',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 14),
                ProtectionRow(
                  icon: Icons.lock_outline_rounded,
                  label: 'PQXDH-Handshake',
                  value: isReady
                      ? 'Bestätigt'
                      : hasSession
                          ? 'Noch nicht bestätigt'
                          : 'Keine aktive Sitzung',
                ),
                const SizedBox(height: 8),
                ProtectionRow(
                  icon: Icons.enhanced_encryption_outlined,
                  label: 'Nachrichtenverschlüsselung',
                  value: isReady
                      ? 'Signal-Sitzung bereit'
                      : 'Keine sendebereite Sitzung',
                ),
                const SizedBox(height: 8),
                ProtectionRow(
                  icon: Icons.timer_outlined,
                  label: 'Bildschirmschoner-Zeitlimit',
                  value: inactivityThresholdSecs > 0
                      ? '${inactivityThresholdSecs}s konfiguriert'
                      : 'Deaktiviert',
                ),
                const SizedBox(height: 8),
                ProtectionRow(
                  icon: Icons.people_outline_rounded,
                  label: 'Kontakte mit nutzbarem Signal-Schlüssel',
                  value: '$signalKeyCount von ${contacts.length}',
                ),
                const SizedBox(height: 8),
                ProtectionRow(
                  icon: Icons.autorenew_rounded,
                  label: 'Zusätzliche manuelle Rotation',
                  value: rotateOnSend
                      ? 'Eingeschaltet, derzeit ohne Wirkung'
                      : 'Ausgeschaltet',
                ),
                const Divider(height: 24),
                _CheckRow(
                  label: 'PQXDH-Handshake erfolgreich',
                  ok: isReady,
                ),
                _CheckRow(
                  label: 'Aktive Signal-Sitzung vorhanden',
                  ok: hasSession && isReady,
                ),
                _CheckRow(
                  label: 'Mindestens ein nutzbarer Signal-Schlüssel',
                  ok: signalKeyCount > 0,
                ),
                _CheckRow(
                  label: 'Automatisches Zeitlimit konfiguriert',
                  ok: inactivityThresholdSecs > 0,
                ),
                const SizedBox(height: 10),
                Text(
                  'Hinweis: Diese Übersicht zeigt den bekannten '
                  'Konfigurations- und Verbindungsstatus. Sie ist kein '
                  'unabhängiger Sicherheitsaudit und ersetzt keine '
                  'Prüfung des Geräts oder der Implementierung.',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: MysticPalette.parchment.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Kontaktvorschau
        if (contacts.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kontakte',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ein gespeicherter Schlüssel ist noch kein '
                    'persönlicher Sicherheitscode-Abgleich.',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: MysticPalette.parchment.withValues(alpha: 0.62),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...contacts.take(3).map((contact) {
                    final canOpenChat = _canOpenChat(contact);

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: CircleAvatar(
                        radius: 17,
                        backgroundColor: canOpenChat
                            ? MysticPalette.astralCyan.withValues(alpha: 0.16)
                            : MysticPalette.slateNight,
                        child: Icon(
                          canOpenChat
                              ? Icons.key_rounded
                              : Icons.person_outline_rounded,
                          size: 17,
                          color: canOpenChat
                              ? MysticPalette.astralCyan
                              : MysticPalette.mist,
                        ),
                      ),
                      title: Text(
                        contact.alias,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        canOpenChat
                            ? 'Signal-Schlüssel vorhanden'
                            : 'Kein nutzbarer Signal-Schlüssel hinterlegt',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: canOpenChat
                          ? IconButton(
                              tooltip: 'Chat öffnen',
                              icon: const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 19,
                                color: MysticPalette.astralCyan,
                              ),
                              onPressed: busy || !isReady
                                  ? null
                                  : () => onOpenChat(contact),
                            )
                          : null,
                    );
                  }),
                  if (contacts.length > 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '+${contacts.length - 3} weitere Kontakte',
                        style: TextStyle(
                          fontSize: 12,
                          color: MysticPalette.parchment.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Echte Statusübersicht statt fingiertem Aktivitäts-Feed
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Systemstatus',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                _StatusLine(
                  icon: _connectionIcon,
                  color: _connectionColor,
                  label: _connectionStatus,
                ),
                _StatusLine(
                  icon: Icons.people_outline_rounded,
                  color: MysticPalette.astralCyan,
                  label: '$signalKeyCount von ${contacts.length} '
                      'Kontakten mit nutzbarem Signal-Schlüssel',
                ),
                _StatusLine(
                  icon: Icons.timer_outlined,
                  color: inactivityThresholdSecs > 0
                      ? MysticPalette.astralCyan
                      : MysticPalette.mist,
                  label: inactivityThresholdSecs > 0
                      ? 'Zeitlimit: $inactivityThresholdSecs Sekunden'
                      : 'Automatisches Zeitlimit deaktiviert',
                ),
                const _StatusLine(
                  icon: Icons.autorenew_rounded,
                  color: MysticPalette.mist,
                  label: 'Signal-Ratchet wird durch das Signal-Protokoll '
                      'verwaltet',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _ConnectionOverviewCard extends StatelessWidget {
  final String status;
  final IconData icon;
  final Color accent;
  final bool isReady;
  final bool hasSession;

  const _ConnectionOverviewCard({
    required this.status,
    required this.icon,
    required this.accent,
    required this.isReady,
    required this.hasSession,
  });

  @override
  Widget build(BuildContext context) {
    final description = isReady
        ? 'Die Gegenstelle wurde im PQXDH-Handshake bestätigt. '
            'Die Signal-Sitzung ist sendebereit.'
        : hasSession
            ? 'Eine Sitzung ist vorhanden. Der Handshake ist noch '
                'nicht erfolgreich abgeschlossen.'
            : 'Es besteht derzeit keine aktive Chat-Sitzung.';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.13),
              border: Border.all(
                color: accent.withValues(alpha: 0.35),
              ),
            ),
            child: Icon(icon, color: accent, size: 25),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Verbindungsstatus',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  status,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  description,
                  style: TextStyle(
                    color: MysticPalette.parchment.withValues(alpha: 0.68),
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;

  const _StatusLine({
    required this.icon,
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionsRow extends StatelessWidget {
  final bool busy;
  final VoidCallback? onAddContact;
  final VoidCallback? onShareProfile;
  final VoidCallback? onLockVault;

  const _QuickActionsRow({
    required this.busy,
    this.onAddContact,
    this.onShareProfile,
    this.onLockVault,
  });

  @override
  Widget build(BuildContext context) {
    final actions = <_QuickAction>[
      if (onAddContact != null)
        _QuickAction(
          icon: Icons.person_add_alt_1,
          label: 'Kontakt',
          onTap: onAddContact!,
        ),
      if (onShareProfile != null)
        _QuickAction(
          icon: Icons.share_outlined,
          label: 'Teilen',
          onTap: onShareProfile!,
        ),
      if (onLockVault != null)
        _QuickAction(
          icon: Icons.lock_outline,
          label: 'Sperren',
          onTap: onLockVault!,
          destructive: true,
        ),
    ];

    if (actions.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: actions.map((action) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: Icon(
                action.icon,
                size: 18,
                color: action.destructive
                    ? MysticPalette.crimsonRune
                    : MysticPalette.astralCyan,
              ),
              label: Text(action.label),
              onPressed: busy
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      action.onTap();
                    },
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _QuickAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });
}

class _CheckRow extends StatelessWidget {
  final String label;
  final bool ok;

  const _CheckRow({
    required this.label,
    required this.ok,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.info_outline_rounded,
            size: 18,
            color: ok ? MysticPalette.astralCyan : MysticPalette.mist,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: MysticPalette.parchment.withValues(
                  alpha: ok ? 0.95 : 0.65,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
