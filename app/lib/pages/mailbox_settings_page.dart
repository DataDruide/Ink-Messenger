import 'package:flutter/material.dart';
import '../mailbox/mailbox_coordinator_service.dart';
import '../mailbox/mailbox_fetch_layer.dart';

class MailboxSettingsPage extends StatefulWidget {
  const MailboxSettingsPage({super.key, required this.coordinator});
  final MailboxCoordinatorService coordinator;

  @override
  State<MailboxSettingsPage> createState() => _MailboxSettingsPageState();
}

class _MailboxSettingsPageState extends State<MailboxSettingsPage> {
  int _intervalSeconds = 20;
  int _jitterSeconds = 5;
  int _blockBytes = MailboxPadding.bucketMedium;
  int _dummyCount = 2;

  Future<void> _apply() async {
    await widget.coordinator.setMode(
      widget.coordinator.telemetry.value.mode,
      baseInterval: Duration(seconds: _intervalSeconds),
      jitterWindow: Duration(seconds: _jitterSeconds),
      blockBytes: _blockBytes,
      dummyCount: _dummyCount,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mailbox Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Poll interval: $_intervalSeconds s'),
          Slider(
            min: 5,
            max: 120,
            divisions: 23,
            value: _intervalSeconds.toDouble(),
            onChanged: (v) => setState(() => _intervalSeconds = v.round()),
          ),
          Text('Jitter window: $_jitterSeconds s'),
          Slider(
            min: 0,
            max: 30,
            divisions: 30,
            value: _jitterSeconds.toDouble(),
            onChanged: (v) => setState(() => _jitterSeconds = v.round()),
          ),
          DropdownButtonFormField<int>(
            initialValue: _blockBytes,
            decoration: const InputDecoration(labelText: 'Bucket size'),
            items: const [
              DropdownMenuItem(
                  value: MailboxPadding.bucketSmall,
                  child: Text('1024 B (Small)')),
              DropdownMenuItem(
                  value: MailboxPadding.bucketMedium,
                  child: Text('4096 B (Medium)')),
              DropdownMenuItem(
                  value: MailboxPadding.bucketLarge,
                  child: Text('16384 B (Large)')),
            ],
            onChanged: (v) => setState(() => _blockBytes = v ?? _blockBytes),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _dummyCount,
            decoration:
                const InputDecoration(labelText: 'Dummy frames per query'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1')),
              DropdownMenuItem(value: 2, child: Text('2')),
              DropdownMenuItem(value: 4, child: Text('4')),
            ],
            onChanged: (v) => setState(() => _dummyCount = v ?? _dummyCount),
          ),
          const SizedBox(height: 24),
          FilledButton(
              onPressed: _apply, child: const Text('Apply & Restart Fetcher')),
        ],
      ),
    );
  }
}
