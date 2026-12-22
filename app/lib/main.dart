import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

import 'screens/onboarding_screen.dart';
import 'screens/pin_gate_screen.dart'; // NEU: separate PinGateScreen
import 'screens/vault_migration_screen.dart';
import 'services/vault_bridge.dart';
import 'theme/mystic_theme.dart';

const Color _kAccentOrange = Color(0xFFFF7A00);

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
  VaultFormat _vaultFormat = VaultFormat.none;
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
    VaultFormat? vaultFormat;
    Object? startupError;

    try {
      vaultFormat = await widget.controller.vaultStatus();
    } catch (error) {
      startupError = error;
    }

    await minimumDuration;
    if (!mounted) return;

    setState(() {
      _isReady = true;
      _vaultFormat = vaultFormat ?? VaultFormat.corrupt;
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
                          color:
                              MysticPalette.parchment.withValues(alpha: 0.78),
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

    if (_vaultFormat == VaultFormat.corrupt) {
      return _CorruptVaultScreen(
        onRetry: () {
          setState(() {
            _isReady = false;
            _startupError = null;
          });
          unawaited(_initialize(waitForSplash: false));
        },
      );
    }

    if (_vaultFormat == VaultFormat.legacy) {
      return VaultMigrationScreen(
        controller: widget.controller,
        onMigrated: () {
          setState(() {
            _vaultFormat = VaultFormat.v2;
            _showPinGate = true;
          });
        },
      );
    }

    if (_vaultFormat == VaultFormat.v2 || _showPinGate) {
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

class _CorruptVaultScreen extends StatelessWidget {
  final VoidCallback onRetry;

  const _CorruptVaultScreen({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MysticPalette.abyss,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 54,
                    color: MysticPalette.crimsonRune,
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Tresor kann nicht eindeutig gelesen werden',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: MysticPalette.parchment,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Die gespeicherten Tresordateien weisen einen '
                    'widersprüchlichen oder beschädigten Zustand auf. '
                    'Aus Sicherheitsgründen wird kein neuer Tresor angelegt '
                    'und es werden keine vorhandenen Dateien überschrieben.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: MysticPalette.parchment.withValues(alpha: 0.8),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Erneut prüfen'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
