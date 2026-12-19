import 'package:flutter/material.dart';

import '../../theme/mystic_theme.dart';

class SettingsScreen extends StatelessWidget {
  static const Color _kAccentOrange = Color(0xFFFF7A00);
  static const Color _kAccentOrangeBright = Color(0xFFFF9500);

  final bool busy;
  final bool rotateOnSend;
  final bool showTechnicalDetails;
  final ValueChanged<bool> onRotateOnSendChanged;
  final ValueChanged<bool> onShowTechnicalDetailsChanged;
  final VoidCallback onLockVault;

  const SettingsScreen({
    super.key,
    required this.busy,
    required this.rotateOnSend,
    required this.showTechnicalDetails,
    required this.onRotateOnSendChanged,
    required this.onShowTechnicalDetailsChanged,
    required this.onLockVault,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Text(
          'Einstellungen',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: MatrixPalette.parchment,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Sicherheit, Sitzungsverhalten und Diagnose für deinen Schatten-Raum.',
          style: textTheme.bodyMedium?.copyWith(
            color: MatrixPalette.parchment.withValues(alpha: 0.72),
          ),
        ),
        const SizedBox(height: 20),
        const _SectionLabel(label: 'SICHERHEIT & KRYPTOGRAFIE'),
        const SizedBox(height: 8),
        Card(
          color: MatrixPalette.slateNight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: _kAccentOrange.withValues(alpha: 0.3),
            ),
          ),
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
        const SizedBox(height: 18),
        const _SectionLabel(label: 'ANZEIGE & DIAGNOSE'),
        const SizedBox(height: 8),
        Card(
          color: MatrixPalette.slateNight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: _kAccentOrange.withValues(alpha: 0.3),
            ),
          ),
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
            subtitle: const Text('Zusätzliche Protokoll- und Kanalinfos anzeigen'),
            value: showTechnicalDetails,
            onChanged: busy ? null : onShowTechnicalDetailsChanged,
          ),
        ),
        const SizedBox(height: 18),
        const _SectionLabel(label: 'SITZUNG'),
        const SizedBox(height: 8),
        Card(
          color: MatrixPalette.slateNight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: _kAccentOrange.withValues(alpha: 0.4),
            ),
          ),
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
      ],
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
