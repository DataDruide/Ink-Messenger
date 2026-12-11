import 'package:flutter/material.dart';

import 'screens/decoy_mode_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/real_mode_screen.dart';
import 'screens/setup_vault_screen.dart';
import 'services/vault_bridge.dart';
import 'services/privacy_bridge.dart';
import 'theme/mystic_theme.dart';

void main() {
  runApp(const ShadowSpeakApp());
}

class ShadowSpeakApp extends StatelessWidget {
  final VaultController? controller;

  const ShadowSpeakApp({super.key, this.controller});

  @override
  Widget build(BuildContext context) {
    final resolvedController = controller ?? VaultBridge();
    return MaterialApp(
      title: 'ShadowSpeak',
      debugShowCheckedModeBanner: false,
      theme: buildMysticDarkTheme(),
      darkTheme: buildMysticDarkTheme(),
      themeMode: ThemeMode.dark,
      home: PinGateScreen(controller: resolvedController),
    );
  }
}

class PinGateScreen extends StatefulWidget {
  final VaultController controller;

  const PinGateScreen({super.key, required this.controller});

  @override
  State<PinGateScreen> createState() => _PinGateScreenState();
}

class _PinGateScreenState extends State<PinGateScreen> {
  final TextEditingController _pinController = TextEditingController();
  String? _errorText;
  String? _infoBanner;
  bool _hasVault = false;
  bool _isChecking = false;

  @override
  void initState() {
    super.initState();
    _refreshVaultState();
  }

  Future<void> _refreshVaultState() async {
    try {
      final exists = await widget.controller.vaultExists();
      if (!mounted) return;
      setState(() => _hasVault = exists);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = '$e');
    }
  }

  Future<void> _openOnboarding() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => OnboardingScreen(controller: widget.controller),
      ),
    );
    if (created == true && mounted) {
      setState(() {
        _infoBanner =
            'Vault initialisiert. Bitte Real-PIN oder Fake-PIN eingeben.';
        _errorText = null;
      });
      await _refreshVaultState();
    }
  }

  Future<void> _openSetup() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SetupVaultScreen(controller: widget.controller),
      ),
    );
    if (created == true && mounted) {
      setState(() {
        _infoBanner =
            'Vault initialisiert. Bitte Real-PIN oder Fake-PIN eingeben.';
        _errorText = null;
      });
      await _refreshVaultState();
    }
  }

  Future<void> _submitPin() async {
    setState(() {
      _isChecking = true;
      _errorText = null;
    });

    try {
      final submittedPin = _pinController.text;
      final mode = await widget.controller.verifyPin(submittedPin);
      _pinController.clear();
      if (!mounted) return;

      setState(() => _isChecking = false);

      if (mode == PinMode.real) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RealModeScreen(
              controller: widget.controller,
              realPin: submittedPin,
              onLock: () => Navigator.of(context).pop(),
            ),
          ),
        );
        await _refreshVaultState();
      } else if (mode == PinMode.decoy) {
        PrivacyBridge.deleteIdentitySeed();
        await _refreshVaultState();
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => DecoyModeScreen(
              onExit: () => Navigator.of(context).pop(),
            ),
          ),
        );
        if (mounted) {
          setState(() {
            _infoBanner =
                'Decoy-Modus ausgelöst – Vault wurde per Crypto-Shredding entfernt.';
          });
        }
      } else {
        setState(
            () => _errorText = 'Ungültige PIN oder Vault nicht vorhanden.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _errorText = '$e';
      });
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ShadowSpeak'),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              MysticPalette.arcaneIndigo,
              MysticPalette.abyss,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.auto_awesome,
                size: 36,
                color: MysticPalette.emberGold,
              ),
              const SizedBox(height: 10),
              const Text(
                'PIN eingeben',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: MysticPalette.parchment,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _hasVault
                    ? 'Status: Vault aktiv'
                    : 'Status: Kein aktiver Vault',
                style: TextStyle(
                  color:
                      _hasVault ? MysticPalette.astralCyan : MysticPalette.mist,
                ),
                textAlign: TextAlign.center,
              ),
              if (_infoBanner != null) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_infoBanner!),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _pinController,
                obscureText: true,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _submitPin(),
                decoration: InputDecoration(
                  labelText: 'PIN',
                  errorText: _errorText,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _isChecking ? null : _submitPin,
                child: const Text('Entsperren'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _openSetup,
                child: Text(_hasVault
                    ? 'Vault neu initialisieren'
                    : 'Vault einrichten'),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _openOnboarding,
                icon: const Icon(Icons.terminal,
                    size: 18, color: MysticPalette.astralCyan),
                label: const Text(
                  'Onboarding (3 Schritte)',
                  style: TextStyle(
                    color: MysticPalette.astralCyan,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
