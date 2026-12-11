import 'package:flutter/material.dart';

import '../theme/mystic_theme.dart';

enum ShadowMenuAction {
  newChannel,
  joinChannel,
  copyChannelInvite,
  openContacts,
  toggleEpochRotation,
  closeChannel,
  simulateInactivityWipe,
  lockApp,
}

class _MenuEntryRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final bool enabled;

  const _MenuEntryRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = enabled ? iconColor : Colors.white38;
    final textColor = enabled ? null : Colors.white38;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: effectiveColor, size: 18),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: textColor),
            ),
          ),
        ],
      ),
    );
  }
}

class ShadowAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final bool hasActiveChannel;
  final bool rotateOnSend;
  final bool busy;
  final ValueChanged<ShadowMenuAction> onAction;

  const ShadowAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.hasActiveChannel = false,
    this.rotateOnSend = true,
    this.busy = false,
    required this.onAction,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(subtitle != null ? 64 : kToolbarHeight);

  PopupMenuItem<ShadowMenuAction> _buildItem({
    required ShadowMenuAction value,
    required IconData icon,
    required Color iconColor,
    required String label,
    bool enabled = true,
  }) {
    return PopupMenuItem<ShadowMenuAction>(
      value: value,
      textStyle: const TextStyle(fontSize: 14, color: MysticPalette.parchment),
      enabled: enabled,
      child: _MenuEntryRow(
        icon: icon,
        iconColor: iconColor,
        label: label,
        enabled: enabled,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppBar(
      shape: Border(
          bottom: BorderSide(
              color: MysticPalette.emberGold.withValues(alpha: 0.25))),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            overflow: TextOverflow.ellipsis,
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: MysticPalette.astralCyan,
                  ),
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      actions: [
        PopupMenuButton<ShadowMenuAction>(
          enabled: !busy,
          icon: const Icon(Icons.menu, color: MysticPalette.emberGold),
          tooltip: 'Menü öffnen',
          onSelected: onAction,
          itemBuilder: (context) => [
            _buildItem(
              value: ShadowMenuAction.newChannel,
              icon: Icons.add_comment_outlined,
              iconColor: MysticPalette.emberGold,
              label: 'Neuen geheimen Chat starten',
            ),
            _buildItem(
              value: ShadowMenuAction.joinChannel,
              icon: Icons.login,
              iconColor: MysticPalette.astralCyan,
              label: 'Einladungscode annehmen',
            ),
            _buildItem(
              value: ShadowMenuAction.copyChannelInvite,
              icon: Icons.copy,
              iconColor: MysticPalette.astralCyan,
              label: 'Chat-Einladung kopieren',
              enabled: hasActiveChannel,
            ),
            const PopupMenuDivider(height: 8),
            _buildItem(
              value: ShadowMenuAction.openContacts,
              icon: Icons.people_outline,
              iconColor: MysticPalette.emberGold,
              label: 'Kontakte & Safety-Code',
            ),
            _buildItem(
              value: ShadowMenuAction.toggleEpochRotation,
              icon: rotateOnSend ? Icons.autorenew : Icons.sync_disabled,
              iconColor: MysticPalette.emberGold,
              label: rotateOnSend
                  ? 'Schlüsselwechsel pro Nachricht: AN'
                  : 'Schlüsselwechsel pro Nachricht: AUS',
              enabled: hasActiveChannel,
            ),
            _buildItem(
              value: ShadowMenuAction.closeChannel,
              icon: Icons.delete_forever,
              iconColor: MysticPalette.crimsonRune,
              label: 'Chat jetzt löschen',
              enabled: hasActiveChannel,
            ),
            const PopupMenuDivider(height: 8),
            _buildItem(
              value: ShadowMenuAction.simulateInactivityWipe,
              icon: Icons.timer_off_outlined,
              iconColor: MysticPalette.crimsonRune,
              label: 'Inaktivitäts-Schutz testen',
            ),
            _buildItem(
              value: ShadowMenuAction.lockApp,
              icon: Icons.lock_outline,
              iconColor: MysticPalette.emberGold,
              label: 'Tresor jetzt sperren',
            ),
          ],
        ),
      ],
    );
  }
}
