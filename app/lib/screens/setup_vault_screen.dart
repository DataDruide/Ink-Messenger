import 'package:flutter/material.dart';

import '../services/vault_bridge.dart';

class SetupVaultScreen extends StatefulWidget {
  final VaultController controller;

  const SetupVaultScreen({super.key, required this.controller});

  @override
  State<SetupVaultScreen> createState() => _SetupVaultScreenState();
}

class _SetupVaultScreenState extends State<SetupVaultScreen> {
  final TextEditingController _realPinController = TextEditingController();
  final TextEditingController _fakePinController = TextEditingController();
  String? _errorText;
  bool _saving = false;

  Future<void> _savePins() async {
    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();

    if (realPin.length < 4 || fakePin.length < 4) {
      setState(() =>
          _errorText = 'Bitte beide PINs mit mindestens 4 Zeichen angeben.');
      return;
    }
    if (realPin == fakePin) {
      setState(() =>
          _errorText = 'Real-PIN und Fake-PIN müssen unterschiedlich sein.');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    final ok =
        await widget.controller.initVault(realPin: realPin, fakePin: fakePin);
    if (!mounted) return;

    setState(() => _saving = false);

    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _errorText = 'Vault konnte nicht initialisiert werden.');
    }
  }

  @override
  void dispose() {
    _realPinController.dispose();
    _fakePinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ShadowSpeak · Vault Setup')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Dual-PIN konfigurieren',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text(
              'Die Real-PIN öffnet den geschützten Modus. Die Fake-PIN löst sofort Crypto-Shredding aus und öffnet die Decoy-Ansicht.',
            ),
            const SizedBox(height: 20),
            TextField(
              key: const ValueKey('real-pin-input'),
              controller: _realPinController,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Real-PIN',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('fake-pin-input'),
              controller: _fakePinController,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Fake-PIN (Decoy + Shred)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(_errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const Spacer(),
            FilledButton(
              onPressed: _saving ? null : _savePins,
              child: const Text('Vault initialisieren'),
            ),
          ],
        ),
      ),
    );
  }
}
