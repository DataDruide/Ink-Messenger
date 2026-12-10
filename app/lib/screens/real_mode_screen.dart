import 'dart:async';
import 'dart:convert';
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
  final TextEditingController _messageController = TextEditingController();
  final List<String> _feedItems = [];
  StreamSubscription<DecodedRelayFrame>? _frameSub;
  EncryptedRelaySession? _encryptedSession;
  String _statusMessage = 'Bereit für ephemeren Relay-Kanal (RAM-only, TTL-gesteuert).';
  bool _busy = false;
  bool _rotateOnSend = true;

  @override
  void initState() {
    super.initState();
    _relay = widget.relayClient ?? RelayClient();
  }

  @override
  void dispose() {
    _frameSub?.cancel();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _openChannel() async {
    setState(() {
      _busy = true;
      _statusMessage = 'Erstelle ephemeren Kanal am Relay...';
    });

    try {
      await _frameSub?.cancel();
      await _encryptedSession?.close();

      final session = await _relay.createChannel(ttlSeconds: 30);
      final encSession = _relay.openEncryptedSession(session);

      _frameSub = encSession.incomingFrames.listen((frame) {
        if (!mounted) return;
        setState(() {
          _feedItems.insert(0, '[${frame.aad}] ${frame.payloadAsText}');
        });
      });

      if (!mounted) return;
      setState(() {
        _encryptedSession = encSession;
        _feedItems.clear();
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

  Future<void> _sendMessage() async {
    final enc = _encryptedSession;
    final text = _messageController.text.trim();
    if (enc == null || text.isEmpty) return;

    setState(() => _busy = true);
    try {
      await enc.sendEncryptedFrame(
        Uint8List.fromList(utf8.encode(text)),
        rotate: _rotateOnSend,
      );
      _messageController.clear();
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Kanal ${enc.session.channelId.substring(0, 8)}… aktiv (TTL ${enc.session.ttlSeconds}s, Epoch ${enc.frameCounter})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Senden fehlgeschlagen: $e';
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
    await _frameSub?.cancel();
    await current.close();
    await _relay.closeChannel(current.session.channelId);
    if (!mounted) return;

    setState(() {
      _frameSub = null;
      _encryptedSession = null;
      _busy = false;
      _statusMessage = 'Kanal geschlossen und aus Relay-RAM entfernt.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasSession = _encryptedSession != null;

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
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.memory),
                title: const Text('RAM-Only Ephemeral Relay'),
                subtitle: Text(_statusMessage),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _openChannel,
                    icon: const Icon(Icons.sync),
                    label: Text(hasSession ? 'Neuer Kanal' : 'Kanal öffnen'),
                  ),
                ),
                if (hasSession) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _closeActiveChannel,
                    icon: const Icon(Icons.delete_forever),
                    label: const Text('Schließen'),
                  ),
                ],
              ],
            ),
            if (hasSession) ...[
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Epoch-Rotation bei jedem Senden'),
                value: _rotateOnSend,
                onChanged: _busy ? null : (val) => setState(() => _rotateOnSend = val),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        labelText: 'Nachricht in Kanal senden',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : _sendMessage,
                    child: const Text('Senden'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _feedItems.isEmpty
                    ? const Center(child: Text('Noch keine empfangenen Frames im Kanal.'))
                    : ListView.builder(
                        itemCount: _feedItems.length,
                        itemBuilder: (_, idx) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.mark_chat_read_outlined),
                          title: Text(_feedItems[idx]),
                        ),
                      ),
              ),
            ] else ...[
              const Spacer(),
            ],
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
