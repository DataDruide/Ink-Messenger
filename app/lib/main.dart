import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

import 'screens/decoy_mode_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/real_mode_screen.dart';
import 'screens/setup_vault_screen.dart';
import 'services/vault_bridge.dart';
import 'services/privacy_bridge.dart';
import 'theme/mystic_theme.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: binding);
  runApp(
    const ShadowSpeakApp(
      onStartupComplete: FlutterNativeSplash.remove,
    ),
  );
}

class ShadowSpeakApp extends StatelessWidget {
  final VaultController? controller;
  final VoidCallback? onStartupComplete;
  final Duration minimumSplashDuration;

  const ShadowSpeakApp({
    super.key,
    this.controller,
    this.onStartupComplete,
    this.minimumSplashDuration = const Duration(milliseconds: 900),
  });

  @override
  Widget build(BuildContext context) {
    final resolvedController = controller ?? VaultBridge();
    return MaterialApp(
      title: 'ShadowSpeak',
      debugShowCheckedModeBanner: false,
      theme: buildMysticDarkTheme(),
      darkTheme: buildMysticDarkTheme(),
      themeMode: ThemeMode.dark,
      home: StartupScreen(
        controller: resolvedController,
        onStartupComplete: onStartupComplete,
        minimumSplashDuration: minimumSplashDuration,
      ),
    );
  }
}

class StartupScreen extends StatefulWidget {
  final VaultController controller;
  final VoidCallback? onStartupComplete;
  final Duration minimumSplashDuration;

  const StartupScreen({
    super.key,
    required this.controller,
    required this.onStartupComplete,
    required this.minimumSplashDuration,
  });

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  bool _isReady = false;
  bool _hasVault = false;
  bool _showPinGate = false;
  Object? _startupError;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize({bool waitForSplash = true}) async {
    final minimumDuration = waitForSplash
        ? Future<void>.delayed(widget.minimumSplashDuration)
        : Future<void>.value();
    bool? hasVault;
    Object? startupError;

    try {
      hasVault = await widget.controller.vaultExists();
    } catch (error) {
      startupError = error;
    }

    await minimumDuration;
    if (!mounted) return;

    setState(() {
      _isReady = true;
      _hasVault = hasVault ?? false;
      _startupError = startupError;
    });
    widget.onStartupComplete?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isReady) {
      return const ColoredBox(color: MysticPalette.abyss);
    }

    if (_startupError case final error?) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('ShadowSpeak konnte nicht gestartet werden.'),
                  const SizedBox(height: 8),
                  Text('$error'),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () {
                      setState(() {
                        _isReady = false;
                        _startupError = null;
                      });
                      _initialize(waitForSplash: false);
                    },
                    child: const Text('Erneut versuchen'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_hasVault || _showPinGate) {
      return PinGateScreen(controller: widget.controller);
    }

    return OnboardingScreen(
      controller: widget.controller,
      onComplete: _openPinGate,
      onSkip: _openPinGate,
    );
  }

  void _openPinGate() {
    setState(() => _showPinGate = true);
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
        await widget.controller.deleteScreenSaverVerifier();
        await PrivacyBridge.deleteIdentitySeed();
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
                key: const ValueKey('pin-gate-input'),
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
