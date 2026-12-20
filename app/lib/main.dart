import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

import 'screens/decoy_mode_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/real_mode_screen.dart';
import 'screens/setup_vault_screen.dart';
import 'services/privacy_bridge.dart';
import 'services/vault_bridge.dart';
import 'theme/mystic_theme.dart';

const Color _kAccentOrange = Color(0xFFFF7A00);
const Color _kAccentOrangeBright = Color(0xFFFF9500);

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
      title: '',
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
    unawaited(_initialize());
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
        backgroundColor: MysticPalette.abyss,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: MysticPalette.obsidian,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: MysticPalette.crimsonRune.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 36,
                        color: MysticPalette.crimsonRune,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'INK konnte nicht gestartet werden.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: MysticPalette.parchment,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        '$error',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: MysticPalette.parchment.withValues(alpha: 0.78),
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            setState(() {
                              _isReady = false;
                              _startupError = null;
                            });
                            unawaited(_initialize(waitForSplash: false));
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: _kAccentOrange,
                            foregroundColor: const Color(0xFF1A0D00),
                          ),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Erneut versuchen'),
                        ),
                      ),
                    ],
                  ),
                ),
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
    unawaited(_refreshVaultState());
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
    HapticFeedback.lightImpact();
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
    HapticFeedback.lightImpact();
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
    if (_isChecking) return;
    HapticFeedback.lightImpact();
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
                'Decoy-Modus ausgelöst – Vault wurde per Shredding entfernt.';
          });
        }
      } else {
        setState(
          () => _errorText = 'Ungültige PIN oder Vault nicht vorhanden.',
        );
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
    final statusColor = _hasVault
        ? const Color.fromARGB(255, 23, 162, 79)
        : const Color.fromARGB(255, 29, 148, 8);

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              MysticPalette.arcaneIndigo,
              _kAccentOrange.withValues(alpha: 0.08),
              MysticPalette.abyss,
            ],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      constraints.maxHeight > 48 ? constraints.maxHeight - 48 : 0,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Semantics(
                        label: 'INK Messenger Logo',
                        image: true,
                        child: Container(
                          width: 112,
                          height: 112,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: MysticPalette.obsidian,
                            border: Border.all(
                              color: _kAccentOrange.withValues(alpha: 0.45),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _kAccentOrange.withValues(alpha: 0.2),
                                blurRadius: 24,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/images/shadowspeak_logo.png',
                            width: 100,
                            height: 100,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.auto_awesome,
                              size: 36,
                              color: MysticPalette.emberGold,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'INK Messenger',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        color: MysticPalette.parchment,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Semantics(
                        label: _hasVault
                            ? 'Status: Vault aktiv'
                            : 'Status: Kein aktiver Vault',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: statusColor.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            _hasVault
                                ? 'Status: Vault aktiv'
                                : 'Status: Kein aktiver Vault',
                            style: TextStyle(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                    if (_infoBanner != null) ...[
                      const SizedBox(height: 12),
                      Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: _kAccentOrange.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: _kAccentOrangeBright,
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(_infoBanner!)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('pin-gate-input'),
                      controller: _pinController,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      maxLength: 8,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      onChanged: (_) {
                        if (_errorText != null) {
                          setState(() => _errorText = null);
                        }
                      },
                      onSubmitted: (_) => _submitPin(),
                      decoration: InputDecoration(
                        labelText: 'PIN',
                        counterText: '',
                        prefixIcon: const Icon(
                          Icons.lock_outline_rounded,
                          color: _kAccentOrangeBright,
                        ),
                        errorText: _errorText,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _isChecking ? null : _submitPin,
                      style: FilledButton.styleFrom(
                        backgroundColor: _kAccentOrange,
                        foregroundColor: const Color(0xFF1A0D00),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _isChecking
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Color(0xFF1A0D00),
                                ),
                              ),
                            )
                          : const Text(
                              'Anmelden',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _openSetup,
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: _kAccentOrange.withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      child: Text(
                        _hasVault
                            ? 'Vault neu initialisieren'
                            : 'Vault einrichten',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _openOnboarding,
                      icon: const Icon(
                        Icons.terminal,
                        size: 18,
                        color: MysticPalette.astralCyan,
                      ),
                      label: const Text(
                        'Zum Onboarding',
                        style: TextStyle(
                          color: MysticPalette.astralCyan,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}