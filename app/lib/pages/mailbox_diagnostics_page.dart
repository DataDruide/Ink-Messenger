import 'package:flutter/material.dart';
import '../mailbox/mailbox_coordinator_service.dart';
import '../mailbox/mailbox_fetch_layer.dart';
import 'mailbox_settings_page.dart';

class MailboxDiagnosticsPage extends StatelessWidget {
  const MailboxDiagnosticsPage({super.key, required this.coordinator});
  final MailboxCoordinatorService coordinator;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mailbox Diagnostics'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MailboxSettingsPage(coordinator: coordinator),
              ),
            ),
          ),
        ],
      ),
      body: ValueListenableBuilder<MailboxTelemetry>(
        valueListenable: coordinator.telemetry,
        builder: (context, t, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                title: Text('Mode: ${t.mode.name}'),
                subtitle: Text(t.running ? 'Active' : 'Stopped'),
                trailing: SegmentedButton<FetchMode>(
                  segments: const [
                    ButtonSegment(
                        value: FetchMode.wakeOnly, label: Text('Wake')),
                    ButtonSegment(
                        value: FetchMode.erebosPoll, label: Text('Poll')),
                  ],
                  selected: {t.mode},
                  onSelectionChanged: (s) => coordinator.setMode(s.first),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(label: Text('Fetches: ${t.fetches}')),
                Chip(label: Text('Errors: ${t.errors}')),
                Chip(label: Text('Dummies dropped: ${t.dummiesDropped}')),
                Chip(label: Text('Duplicates: ${t.duplicatesDropped}')),
                Chip(label: Text('Dedupe cache: ${t.dedupeCacheSize}')),
              ],
            ),
            if (t.lastError != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Last error: ${t.lastError}'),
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => coordinator.triggerWakeSignal(),
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Simulate Wake Signal'),
            ),
          ],
        ),
      ),
    );
  }
}
