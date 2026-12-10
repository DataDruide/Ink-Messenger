import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/relay_client.dart';

class RealModeScreen extends StatefulWidget {
  final VoidCallback onLock;
  final RelayClient? relayClient;

  const RealModeScreen({
    super.key,
    required this.onLock,
    this.relayClient,
  });

  @override
  State<RealModeScreen> createState() => _RealModeScreenState();
}

class _RealModeScreenState extends State<RealModeScreen> {
  late final RelayClient _relay;
  EncryptedRelaySession? _encryptedSession;
  String _statusMessage = 'Bereit für ephemeren Relay-Kanal (RAM-only, TTL-gesteuert).';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _relay = widget.relayClient ?? RelayClient();
  }

  Future<void> _openAndProbeChannel() async {
    setState(() {
      _busy = true;
      _statusMessage = 'Erstelle ephemeren Kanal am Relay...';
    });

    try {
      final session = await _relay.createChannel(ttlSeconds: 30);
      final encSession = _relay.openEncryptedSession(session);
      await encSession.sendEncryptedFrame(
        Uint8List.fromList('shadow-frame-0'.codeUnits),
        rotate: false,
      );
      await encSession.sendEncryptedFrame(
        Uint8List.fromList('shadow-frame-1'.codeUnits),
        rotate: true,
      );
      await encSession.close();

      if (!mounted) return;
      setState(() {
        _encryptedSession = encSession;
        _statusMessage =
            'Kanal ${session.channelId.substring(0, 8)}… aktiv (TTL ${session.ttlSeconds}s, Epoch ${encSession.frameCounter})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Relay-Check Hinweis: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _closeActiveChannel() async {
    final current = _encryptedSession;
    if (current == null) return;

    setState(() => _busy = true);
    await _relay.closeChannel(current.session.channelId);
    if (!mounted) return;

    setState(() {
      _encryptedSession = null;
      _busy = false;
      _statusMessage = 'Kanal geschlossen und aus Relay-RAM entfernt.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ShadowSpeak · Real Mode'),
        actions: [
          IconButton(
            onPressed: widget.onLock,
            icon: const Icon(Icons.lock_outline),
            tooltip: 'Sperren',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Card(
              child: ListTile(
                leading: Icon(Icons.verified_user),
                title: Text('Hybrid PQ + AEAD Session bereit'),
                subtitle: Text('X25519 + ML-KEM-1024 · ChaCha20-Poly1305 · Key Rotation'),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.memory),
                title: const Text('RAM-Only Ephemeral Relay'),
                subtitle: Text(_statusMessage),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _openAndProbeChannel,
              icon: const Icon(Icons.sync),
              label: const Text('Ephemere Relay-Session prüfen'),
            ),
            if (_encryptedSession != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _closeActiveChannel,
                icon: const Icon(Icons.delete_forever),
                label: const Text('Kanal sofort schließen'),
              ),
            ],
            const Spacer(),
            OutlinedButton.icon(
              onPressed: widget.onLock,
              icon: const Icon(Icons.lock),
              label: const Text('Session sperren'),
            ),
          ],
        ),
      ),
    );
  }
}
