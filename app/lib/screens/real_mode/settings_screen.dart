import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/mystic_theme.dart';

void _noopVoid() {}
void _noopBool(bool _) {}
void _noopInt(int _) {}

class SettingsScreen extends StatelessWidget {
  static const Color _kAccentOrange = Color(0xFFFF7A00);
  static const Color _kAccentOrangeBright = Color(0xFFFF9500);

  final bool busy;
  final String backendRegistrationStatus;
  final bool backendRegistrationInProgress;
  final VoidCallback onRegisterBackendDevice;
  final bool rotateOnSend;
  final bool showTechnicalDetails;

  // Privacy-Features
  final int selfDestructSeconds;
  final int screensaverTimeoutSeconds;
  final bool biometricUnlock;
  final bool screenshotProtection;
  final bool disableLinkPreviews;
  final bool readReceipts;
  final bool typingIndicators;
  final bool hideOnlineStatus;
  final bool minimizeMetadata;

  final ValueChanged<bool> onRotateOnSendChanged;
  final ValueChanged<bool> onShowTechnicalDetailsChanged;
  final ValueChanged<int> onSelfDestructChanged;
  final ValueChanged<int> onScreensaverTimeoutChanged;
  final ValueChanged<bool> onBiometricUnlockChanged;
  final ValueChanged<bool> onScreenshotProtectionChanged;
  final ValueChanged<bool> onDisableLinkPreviewsChanged;
  final ValueChanged<bool> onReadReceiptsChanged;
  final ValueChanged<bool> onTypingIndicatorsChanged;
  final ValueChanged<bool> onHideOnlineStatusChanged;
  final ValueChanged<bool> onMinimizeMetadataChanged;

  final VoidCallback onLockVault;
  final VoidCallback onChangePin;
  final VoidCallback onPanicWipe;
  final VoidCallback onExportBackup;
  final VoidCallback onImportBackup;
  final VoidCallback onClearDebugLogs;

  const SettingsScreen({
    super.key,
    required this.busy,
    this.backendRegistrationStatus = 'Noch nicht registriert',
    this.backendRegistrationInProgress = false,
    this.onRegisterBackendDevice = _noopVoid,
    required this.rotateOnSend,
    required this.showTechnicalDetails,
    required this.onRotateOnSendChanged,
    required this.onShowTechnicalDetailsChanged,
    this.selfDestructSeconds = 0,
    this.screensaverTimeoutSeconds = 60,
    this.biometricUnlock = false,
    this.screenshotProtection = true,
    this.disableLinkPreviews = true,
    this.readReceipts = false,
    this.typingIndicators = false,
    this.hideOnlineStatus = true,
    this.minimizeMetadata = true,
    this.onSelfDestructChanged = _noopInt,
    this.onScreensaverTimeoutChanged = _noopInt,
    this.onBiometricUnlockChanged = _noopBool,
    this.onScreenshotProtectionChanged = _noopBool,
    this.onDisableLinkPreviewsChanged = _noopBool,
    this.onReadReceiptsChanged = _noopBool,
    this.onTypingIndicatorsChanged = _noopBool,
    this.onHideOnlineStatusChanged = _noopBool,
    this.onMinimizeMetadataChanged = _noopBool,
    required this.onLockVault,
    this.onChangePin = _noopVoid,
    this.onPanicWipe = _noopVoid,
    this.onExportBackup = _noopVoid,
    this.onImportBackup = _noopVoid,
    this.onClearDebugLogs = _noopVoid,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const SizedBox(height: 6),
        Text(
          'Sicherheit, Sitzungsverhalten und Diagnose für deinen Schatten-Raum.',
          style: textTheme.bodyMedium?.copyWith(
            color: MysticPalette.parchment.withValues(alpha: 0.72),
          ),
        ),
        const SizedBox(height: 16),

        // Sicherheitsstatus-Banner
        const _SecurityStatusBanner(),
        const SizedBox(height: 20),

        const _SectionLabel(label: 'SICHERHEIT & KRYPTOGRAFIE'),
        const SizedBox(height: 8),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.autorenew_rounded,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Epoch-Rotation',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Schlüsselwechsel vor jeder Nachricht'),
            value: rotateOnSend,
            onChanged: busy ? null : onRotateOnSendChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.password_rounded,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'PIN ändern',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Real-PIN neu setzen'),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: busy ? null : onChangePin,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.fingerprint_rounded,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Biometrie-Entsperrung',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Fingerabdruck/Gesicht statt PIN (Fallback bleibt PIN)',
            ),
            value: biometricUnlock,
            onChanged: busy ? null : onBiometricUnlockChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.screenshot_monitor_rounded,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Screenshot-Schutz',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'App-Inhalt in Task-Switcher und Screenshots verbergen',
            ),
            value: screenshotProtection,
            onChanged: busy ? null : onScreenshotProtectionChanged,
          ),
        ),
        const SizedBox(height: 10),
        const _SettingsCard(
          child: ListTile(
            leading: Icon(
              Icons.theater_comedy_outlined,
              color: _kAccentOrangeBright,
            ),
            title: Text(
              'Decoy-PIN',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Der separate Decoy-PIN öffnet den Tarnmodus, ohne den echten Vault zu löschen.',
            ),
          ),
        ),
        const SizedBox(height: 18),

        const _SectionLabel(label: 'NACHRICHTEN & PRIVATSPHÄRE'),
        const SizedBox(height: 8),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.timer_outlined,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Selbstzerstörung',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(_selfDestructLabel(selfDestructSeconds)),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: busy
                ? null
                : () => _showChoiceSheet<int>(
                      context: context,
                      title: 'Selbstzerstörung',
                      current: selfDestructSeconds,
                      options: const {
                        0: 'Aus',
                        30: '30 Sekunden',
                        300: '5 Minuten',
                        3600: '1 Stunde',
                        86400: '24 Stunden',
                      },
                      onSelected: onSelfDestructChanged,
                    ),
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.link_off_rounded,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Link-Vorschau deaktivieren',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Keine externen Requests beim Empfang von Links',
            ),
            value: disableLinkPreviews,
            onChanged: busy ? null : onDisableLinkPreviewsChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.done_all_rounded,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Lesebestätigungen',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Partner sieht, wenn du gelesen hast'),
            value: readReceipts,
            onChanged: busy ? null : onReadReceiptsChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.keyboard_alt_outlined,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Tipp-Indikator',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Partner sieht, wenn du schreibst'),
            value: typingIndicators,
            onChanged: busy ? null : onTypingIndicatorsChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.visibility_off_outlined,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Online-Status verbergen',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Kein „zuletzt online" für Kontakte'),
            value: hideOnlineStatus,
            onChanged: busy ? null : onHideOnlineStatusChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.fingerprint_outlined,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Metadaten minimieren',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Zeitstempel runden, Geräteinfos reduzieren',
            ),
            value: minimizeMetadata,
            onChanged: busy ? null : onMinimizeMetadataChanged,
          ),
        ),
        const SizedBox(height: 18),

        const _SectionLabel(label: 'SITZUNG & GERÄT'),
        const SizedBox(height: 8),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.hourglass_empty_rounded,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Bildschirmschoner-Timeout',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(_timeoutLabel(screensaverTimeoutSeconds)),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: busy
                ? null
                : () => _showChoiceSheet<int>(
                      context: context,
                      title: 'Bildschirmschoner-Timeout',
                      current: screensaverTimeoutSeconds,
                      options: const {
                        0: 'Aus',
                        30: '30 Sekunden',
                        60: '1 Minute',
                        300: '5 Minuten',
                        900: '15 Minuten',
                      },
                      onSelected: onScreensaverTimeoutChanged,
                    ),
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.phonelink_lock_rounded,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Backend-Gerätesitzung verwalten',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(backendRegistrationStatus),
            trailing: backendRegistrationInProgress
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.chevron_right_rounded,
                    color: _kAccentOrangeBright,
                  ),
            onTap: busy || backendRegistrationInProgress
                ? null
                : onRegisterBackendDevice,
          ),
        ),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.lock_outline_rounded,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Tresor sperren',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Aktive Verbindung beenden und in den Sperrzustand wechseln',
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: busy ? null : onLockVault,
          ),
        ),
        const SizedBox(height: 18),

        const _SectionLabel(label: 'DATEN & DIAGNOSE'),
        const SizedBox(height: 8),
        _SettingsCard(
          child: SwitchListTile(
            secondary: const Icon(
              Icons.code_rounded,
              color: _kAccentOrangeBright,
            ),
            activeTrackColor: _kAccentOrange,
            title: const Text(
              'Technische Details',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Zusätzliche Protokoll- und Kanalinfos anzeigen',
            ),
            value: showTechnicalDetails,
            onChanged: busy ? null : onShowTechnicalDetailsChanged,
          ),
        ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.backup_outlined,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Verschlüsseltes Backup exportieren',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Vault als passwortgeschützte Datei sichern'),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: busy ? null : onExportBackup,
          ),
        ),
          const SizedBox(height: 10),
          _SettingsCard(
            child: ListTile(
              leading: const Icon(
                Icons.restore_outlined,
                color: _kAccentOrangeBright,
              ),
              title: const Text(
                'Verschlüsseltes Backup importieren',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('EPKB-Container entschlüsseln und prüfen'),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                color: _kAccentOrangeBright,
              ),
              onTap: busy ? null : onImportBackup,
            ),
          ),
        const SizedBox(height: 10),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.delete_sweep_outlined,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Debug-Protokolle löschen',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Lokale Diagnosedaten entfernen'),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: busy ? null : onClearDebugLogs,
          ),
        ),
        const SizedBox(height: 18),

        const _SectionLabel(label: 'GEFAHRENZONE'),
        const SizedBox(height: 8),
        _SettingsCard(
          borderColor: MysticPalette.crimsonRune.withValues(alpha: 0.45),
          child: ListTile(
            leading: const Icon(
              Icons.warning_amber_rounded,
              color: MysticPalette.crimsonRune,
            ),
            title: const Text(
              'Panic-Wipe',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: MysticPalette.crimsonRune,
              ),
            ),
            subtitle: const Text(
              'Vault, Schlüssel und lokale Daten sofort unwiderruflich löschen',
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: MysticPalette.crimsonRune,
            ),
            onTap: busy ? null : () => _confirmPanicWipe(context),
          ),
        ),
        const SizedBox(height: 18),

        const _SectionLabel(label: 'ÜBER'),
        const SizedBox(height: 8),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(
              Icons.info_outline_rounded,
              color: _kAccentOrangeBright,
            ),
            title: const Text(
              'Über INK',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Version, Lizenzen und Datenschutz'),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: _kAccentOrangeBright,
            ),
            onTap: () => _showAbout(context),
          ),
        ),
      ],
    );
  }

  String _selfDestructLabel(int seconds) {
    switch (seconds) {
      case 0:
        return 'Aus – Nachrichten bleiben';
      case 30:
        return 'Nach 30 Sekunden';
      case 300:
        return 'Nach 5 Minuten';
      case 3600:
        return 'Nach 1 Stunde';
      case 86400:
        return 'Nach 24 Stunden';
      default:
        return 'Nach $seconds Sekunden';
    }
  }

  String _timeoutLabel(int seconds) {
    switch (seconds) {
      case 0:
        return 'Aus – kein automatischer Schutz';
      case 30:
        return 'Nach 30 Sekunden';
      case 60:
        return 'Nach 1 Minute';
      case 300:
        return 'Nach 5 Minuten';
      case 900:
        return 'Nach 15 Minuten';
      default:
        return 'Nach $seconds Sekunden';
    }
  }

  Future<void> _showChoiceSheet<T>({
    required BuildContext context,
    required String title,
    required T current,
    required Map<T, String> options,
    required ValueChanged<T> onSelected,
  }) async {
    HapticFeedback.selectionClick();
    final selected = await showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  title,
                  style: Theme.of(sheetContext)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              for (final entry in options.entries)
                ListTile(
                  title: Text(entry.value),
                  trailing: entry.key == current
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(entry.key),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (selected != null && selected != current) {
      onSelected(selected);
    }
  }

  Future<void> _confirmPanicWipe(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Panic-Wipe bestätigen'),
        content: const Text(
          'Alle Vault-Daten, Schlüssel und lokalen Einstellungen werden '
          'unwiderruflich gelöscht. Dies kann nicht rückgängig gemacht werden.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: MysticPalette.crimsonRune,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Endgültig löschen'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      HapticFeedback.heavyImpact();
      onPanicWipe();
    }
  }

  void _showAbout(BuildContext context) {
    showAboutDialog(
      context: context,
      applicationName: 'Epoka',
      applicationVersion: '1.0.0',
      applicationLegalese: 'Ende-zu-Ende-verschlüsselt · Kein Tracking',
      children: const [
        SizedBox(height: 12),
        Text(
          'Epoka ist ein privater Messenger mit lokalem Vault, '
          'Epoch-Rotation und Decoy-Modus. Es werden keine Metadaten '
          'an Dritte gesendet.',
        ),
      ],
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final Widget child;
  final Color? borderColor;

  const _SettingsCard({
    required this.child,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: MysticPalette.slateNight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: borderColor ?? const Color(0xFFFF7A00).withValues(alpha: 0.3),
        ),
      ),
      child: child,
    );
  }
}

class _SecurityStatusBanner extends StatelessWidget {
  const _SecurityStatusBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFF9500).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.verified_user_outlined,
            color: Color(0xFFFF9500),
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Vault verschlüsselt · E2E aktiv',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: MysticPalette.parchment,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Keine Cloud-Synchronisation · Kein Tracking',
                  style: TextStyle(
                    fontSize: 12,
                    color: MysticPalette.parchment.withValues(alpha: 0.7),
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

class _SectionLabel extends StatelessWidget {
  final String label;

  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        fontFamily: 'monospace',
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: Color(0xFFFF9500),
      ),
    );
  }
}
