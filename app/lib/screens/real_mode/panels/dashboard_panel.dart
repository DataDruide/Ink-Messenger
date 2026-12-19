
import 'package:flutter/material.dart';
import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';
import '../chat_helpers.dart';

class DashboardPanel extends StatelessWidget {
  final bool hasSession;
  final List<VaultContact> contacts;
  final int verifiedCount;
  final int inactivityThresholdSecs;
  final bool rotateOnSend;
  final bool busy;
  final VoidCallback onOpenChat;

  const DashboardPanel({
    super.key,
    required this.hasSession,
    required this.contacts,
    required this.verifiedCount,
    required this.inactivityThresholdSecs,
    required this.rotateOnSend,
    required this.busy,
    required this.onOpenChat,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
      
        Row(
          children: [
            Expanded(
              child: DashboardStatusCard(
                icon: hasSession ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                label: 'Chat',
                value: hasSession ? 'Aktiv' : 'Bereit',
                accent: hasSession ? MysticPalette.astralCyan : MysticPalette.emberGold,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DashboardStatusCard(
                icon: Icons.people_outline_rounded,
                label: 'Kontakte',
                value: '$verifiedCount/${contacts.length}',
                accent: MysticPalette.emberGold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Aktueller Schutz', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                const ProtectionRow(icon: Icons.shield_outlined, label: 'Hybrid-Verschlüsselung', value: 'Aktiv'),
                const SizedBox(height: 8),
                ProtectionRow(icon: Icons.timer_outlined, label: 'Bildschirmschoner', value: '${inactivityThresholdSecs}s'),
                const SizedBox(height: 8),
                ProtectionRow(icon: Icons.autorenew_rounded, label: 'Epoch-Rotation', value: rotateOnSend ? 'Aktiv' : 'Aus'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy ? null : onOpenChat,
          icon: const Icon(Icons.add_comment_rounded),
          label: const Text('Geschützten Chat öffnen'),
        ),
      ],
    );
  }
}
