import 'package:flutter/material.dart';

import '../theme/mystic_theme.dart';

enum ShadowMenuAction {
  newChannel,
  joinChannel,
  copyChannelInvite,
  openContacts,
  toggleEpochRotation,
  closeChannel,
  simulateScreenSaver,
  lockApp,
  panicWipe,
}

class ShadowAppBar extends StatelessWidget implements PreferredSizeWidget {
  static const String logoAssetPath = 'assets/images/shadowspeak_logo.png';

  final String title;
  final String? subtitle;
  final bool hasActiveChannel;
  final bool rotateOnSend;
  final bool busy;
  final bool showLogo;
  final ValueChanged<ShadowMenuAction> onAction;

  const ShadowAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.hasActiveChannel = false,
    this.rotateOnSend = true,
    this.busy = false,
    this.showLogo = false,
    required this.onAction,
  });

  double get _barHeight => subtitle != null ? 88.0 : 72.0;

  @override
  Size get preferredSize => Size.fromHeight(_barHeight);

  List<_ShadowMenuEntry> get _entries => [
        const _ShadowMenuEntry.action(
          action: ShadowMenuAction.newChannel,
          icon: Icons.add_comment_outlined,
          iconColor: MysticPalette.emberGold,
          label: 'Neuen geheimen Chat starten',
        ),
        const _ShadowMenuEntry.action(
          action: ShadowMenuAction.joinChannel,
          icon: Icons.login,
          iconColor: MysticPalette.astralCyan,
          label: 'Einladungscode annehmen',
        ),
        _ShadowMenuEntry.action(
          action: ShadowMenuAction.copyChannelInvite,
          icon: Icons.copy,
          iconColor: MysticPalette.astralCyan,
          label: 'Chat-Einladung kopieren',
          enabled: hasActiveChannel,
        ),
        const _ShadowMenuEntry.divider(height: 8),
        const _ShadowMenuEntry.action(
          action: ShadowMenuAction.openContacts,
          icon: Icons.people_outline,
          iconColor: MysticPalette.emberGold,
          label: 'Kontakte & Safety-Code',
        ),
        _ShadowMenuEntry.action(
          action: ShadowMenuAction.toggleEpochRotation,
          icon: rotateOnSend ? Icons.autorenew : Icons.sync_disabled,
          iconColor: MysticPalette.emberGold,
          label: rotateOnSend
              ? 'Schlüsselwechsel pro Nachricht: AN'
              : 'Schlüsselwechsel pro Nachricht: AUS',
          enabled: hasActiveChannel,
        ),
        _ShadowMenuEntry.action(
          action: ShadowMenuAction.closeChannel,
          icon: Icons.delete_forever,
          iconColor: MysticPalette.crimsonRune,
          label: 'Chat jetzt löschen',
          enabled: hasActiveChannel,
        ),
        const _ShadowMenuEntry.divider(height: 8),
        const _ShadowMenuEntry.action(
          action: ShadowMenuAction.simulateScreenSaver,
          icon: Icons.timer_off_outlined,
          iconColor: MysticPalette.crimsonRune,
          label: 'Bildschirmschoner testen',
        ),
        const _ShadowMenuEntry.action(
          action: ShadowMenuAction.lockApp,
          icon: Icons.lock_outline,
          iconColor: MysticPalette.emberGold,
          label: 'Tresor jetzt sperren',
        ),
        const _ShadowMenuEntry.divider(height: 10),
        const _ShadowMenuEntry.action(
          action: ShadowMenuAction.panicWipe,
          icon: Icons.warning_amber_rounded,
          iconColor: MysticPalette.crimsonRune,
          label: 'Panic-Wipe sofort',
          emphasized: true,
        ),
      ];

  List<PopupMenuEntry<ShadowMenuAction>> _buildMenuItems() {
    final items = <PopupMenuEntry<ShadowMenuAction>>[];
    for (final entry in _entries) {
      if (entry.isDivider) {
        items.add(PopupMenuDivider(height: entry.dividerHeight));
        continue;
      }
      items.add(
        PopupMenuItem<ShadowMenuAction>(
          value: entry.action!,
          enabled: entry.enabled,
          textStyle: const TextStyle(
            fontSize: 14,
            color: MysticPalette.parchment,
          ),
          child: _MenuEntryRow(
            icon: entry.icon!,
            iconColor: entry.iconColor!,
            label: entry.label!,
            enabled: entry.enabled,
            emphasized: entry.emphasized,
          ),
        ),
      );
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final menuIconColor = busy
        ? MysticPalette.mist.withValues(alpha: 0.4)
        : MysticPalette.emberGold;

    return AppBar(
      toolbarHeight: _barHeight,
      shape: Border(
        bottom: BorderSide(
          color: MysticPalette.emberGold.withValues(alpha: 0.25),
        ),
      ),
      title: Row(
        children: [
          if (showLogo) ...[
            const _ShadowAppBarLogo(),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        color: MysticPalette.parchment,
                        height: 1.1,
                      ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: MysticPalette.astralCyan,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      actions: [
        Semantics(
          label: 'Hauptmenü',
          button: true,
          enabled: !busy,
          child: PopupMenuButton<ShadowMenuAction>(
            enabled: !busy,
            color: MysticPalette.obsidian,
            surfaceTintColor: Colors.transparent,
            icon: Icon(Icons.menu, color: menuIconColor),
            tooltip: busy ? 'Vorgang läuft…' : 'Menü öffnen',
            onSelected: onAction,
            itemBuilder: (_) => _buildMenuItems(),
          ),
        ),
      ],
    );
  }
}

class _ShadowMenuEntry {
  final ShadowMenuAction? action;
  final IconData? icon;
  final Color? iconColor;
  final String? label;
  final bool enabled;
  final bool emphasized;
  final double dividerHeight;

  const _ShadowMenuEntry.action({
    required this.action,
    required this.icon,
    required this.iconColor,
    required this.label,
    this.enabled = true,
    this.emphasized = false,
  }) : dividerHeight = 0;

  const _ShadowMenuEntry.divider({required double height})
      : action = null,
        icon = null,
        iconColor = null,
        label = null,
        enabled = false,
        emphasized = false,
        dividerHeight = height;

  bool get isDivider => action == null;
}

class _ShadowAppBarLogo extends StatelessWidget {
  const _ShadowAppBarLogo();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: MysticPalette.emberGold.withValues(alpha: 0.55),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        ShadowAppBar.logoAssetPath,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(
          Icons.auto_awesome,
          size: 20,
          color: MysticPalette.emberGold,
        ),
      ),
    );
  }
}

class _MenuEntryRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final bool enabled;
  final bool emphasized;

  const _MenuEntryRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    this.enabled = true,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabledColor = MysticPalette.mist.withValues(alpha: 0.35);
    final effectiveIconColor = enabled ? iconColor : disabledColor;
    final effectiveTextColor = enabled
        ? (emphasized ? MysticPalette.parchment : MysticPalette.parchment)
        : disabledColor;

    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: emphasized
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
          : EdgeInsets.zero,
      decoration: emphasized && enabled
          ? BoxDecoration(
              color: MysticPalette.crimsonRune.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: MysticPalette.crimsonRune.withValues(alpha: 0.6),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: effectiveIconColor, size: 19),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: effectiveTextColor,
                fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}