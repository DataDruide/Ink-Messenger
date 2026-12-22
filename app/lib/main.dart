import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

import 'screens/onboarding_screen.dart';
import 'screens/pin_gate_screen.dart';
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

class ShadowSpeakApp extends StatefulWidget {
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
  State<ShadowSpeakApp> createState() => _ShadowSpeakAppState();
}

class _ShadowSpeakAppState extends State<ShadowSpeakApp> {
  late VaultController _controller;
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    _initController(widget.controller);
  }

  @override
  void didUpdateWidget(covariant ShadowSpeakApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _disposeOwnedControllerIfNeeded();
      _initController(widget.controller);
    }
  }

  @override
  void dispose() {
    _disposeOwnedControllerIfNeeded();
    super.dispose();
  }

  void _initController(VaultController? provided) {
    if (provided != null) {
      _controller = provided;
      _ownsController = false;
    } else {
      _controller = VaultBridge();
      _ownsController = true;
    }
  }

  void _disposeOwnedControllerIfNeeded() {
    if (_ownsController && _controller is ChangeNotifier) {
      (_controller as ChangeNotifier).dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = buildMysticDarkTheme();
    return MaterialApp(
      title: 'INK',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      home: StartupScreen(
        controller: _controller,
        onStartupComplete: widget.onStartupComplete,
        minimumSplashDuration: widget.minimumSplashDuration,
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
  bool _isChecking = false;
  bool _splashRemoved = false;
  int _initGeneration = 0;
  VaultFormat _vaultFormat = VaultFormat.none;
  bool _showPinGate = false;
  Object? _startupError;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  @override
  void didUpdateWidget(covariant StartupScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _showPinGate = false;
      unawaited(_initialize(waitForSplash: false));
    }
  }

  Future<void> _initialize({bool waitForSplash = true}) async {
    final generation = ++_initGeneration;
    final minimumDuration = waitForSplash
        ? Future<void>.delayed(widget.minimumSplashDuration)
        : Future<void>.value();

    VaultFormat resolvedFormat = VaultFormat.corrupt;
    Object? startupError;

    setState(() {
      _isReady = false;
      _isChecking = true;
      _startupError = null;
    });

    try {
      resolvedFormat = await widget.controller.vaultStatus();
    } catch (error) {
      startupError = error;
    }

    await minimumDuration;
    if (!mounted || generation != _initGeneration) return;

    setState(() {
      _isReady = true;
      _isChecking = false;
      _vaultFormat = resolvedFormat;
      _startupError = startupError;
    });

    if (!_splashRemoved) {
      _splashRemoved = true;
      widget.onStartupComplete?.call();
    }
  }

  void _retry({bool withHaptic = false}) {
    if (_isChecking) return;
    if (withHaptic) {
      HapticFeedback.lightImpact();
    }
    unawaited(_initialize(waitForSplash: false));
  }

  void _openPinGate() {
    setState(() => _showPinGate = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isReady) {
      return const ColoredBox(color: MysticPalette.abyss);
    }

    if (_startupError case final error?) {
      return _StartupErrorScreen(
        error: error,
        isRetrying: _isChecking,
        onRetry: () => _retry(withHaptic: true),
      );
    }

    if (_vaultFormat == VaultFormat.corrupt) {
      return _CorruptVaultScreen(
        isRetrying: _isChecking,
        onRetry: () => _retry(withHaptic: true),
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
}

class _StartupErrorScreen extends StatelessWidget {
  final Object error;
  final bool isRetrying;
  final VoidCallback onRetry;

  const _StartupErrorScreen({
    required this.error,
    required this.isRetrying,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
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
                        onPressed: isRetrying ? null : onRetry,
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
}

class _CorruptVaultScreen extends StatelessWidget {
  final bool isRetrying;
  final VoidCallback onRetry;

  const _CorruptVaultScreen({
    required this.isRetrying,
    required this.onRetry,
  });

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
                    onPressed: isRetrying ? null : onRetry,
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