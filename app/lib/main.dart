import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

import 'screens/onboarding_screen.dart';
import 'screens/pin_gate_screen.dart';
import 'screens/vault_migration_screen.dart';
import 'services/vault_bridge.dart';
import 'theme/mystic_theme.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: binding);
  runApp(
    const EpokaApp(
      onStartupComplete: FlutterNativeSplash.remove,
    ),
  );
}

class EpokaApp extends StatefulWidget {
  final VaultController? controller;
  final VoidCallback? onStartupComplete;
  final Duration minimumSplashDuration;

  const EpokaApp({
    super.key,
    this.controller,
    this.onStartupComplete,
    this.minimumSplashDuration = const Duration(milliseconds: 900),
  });

  @override
  State<EpokaApp> createState() => _EpokaAppState();
}

class _EpokaAppState extends State<EpokaApp> {
  late VaultController _controller;
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    _initController(widget.controller);
  }

  @override
  void didUpdateWidget(covariant EpokaApp oldWidget) {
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
      title: 'Epoka',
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
      return _StartupDiagnosticScaffold(
        icon: Icons.error_outline_rounded,
        title: 'Epoka konnte nicht gestartet werden.',
        message: '$error',
        selectableMessage: true,
        actionLabel: 'Erneut versuchen',
        isRetrying: _isChecking,
        onRetry: () => _retry(withHaptic: true),
      );
    }

    if (_vaultFormat == VaultFormat.corrupt) {
      return _StartupDiagnosticScaffold(
        icon: Icons.warning_amber_rounded,
        title: 'Tresor kann nicht eindeutig gelesen werden',
        message: 'Die gespeicherten Tresordateien weisen einen '
            'widersprüchlichen oder beschädigten Zustand auf. '
            'Aus Sicherheitsgründen wird kein neuer Tresor angelegt '
            'und es werden keine vorhandenen Dateien überschrieben.',
        actionLabel: 'Erneut prüfen',
        isRetrying: _isChecking,
        onRetry: () => _retry(withHaptic: true),
      );
    }

    if (_vaultFormat == VaultFormat.v3) {
      return PinGateScreen(controller: widget.controller);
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

class _StartupDiagnosticScaffold extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final bool selectableMessage;
  final String actionLabel;
  final bool isRetrying;
  final VoidCallback onRetry;

  const _StartupDiagnosticScaffold({
    required this.icon,
    required this.title,
    required this.message,
    this.selectableMessage = false,
    required this.actionLabel,
    required this.isRetrying,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final accent = colorScheme.primary;
    final borderColor = MysticPalette.crimsonRune.withValues(alpha: 0.45);

    final bodyStyle = textTheme.bodyMedium?.copyWith(
          color: MysticPalette.parchment.withValues(alpha: 0.8),
          height: 1.5,
        ) ??
        TextStyle(
          fontSize: 13,
          color: MysticPalette.parchment.withValues(alpha: 0.8),
          height: 1.5,
        );

    return Scaffold(
      backgroundColor: MysticPalette.abyss,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: MysticPalette.obsidian,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: MysticPalette.abyss.withValues(alpha: 0.55),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: MysticPalette.slateNight,
                          shape: BoxShape.circle,
                          border: Border.all(color: borderColor),
                        ),
                        child: Icon(
                          icon,
                          size: 34,
                          color: MysticPalette.crimsonRune,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: MysticPalette.parchment,
                            ) ??
                            const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: MysticPalette.parchment,
                            ),
                      ),
                      const SizedBox(height: 10),
                      selectableMessage
                          ? SelectableText(
                              message,
                              textAlign: TextAlign.center,
                              style: bodyStyle,
                            )
                          : Text(
                              message,
                              textAlign: TextAlign.center,
                              style: bodyStyle,
                            ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: isRetrying ? null : onRetry,
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: colorScheme.onPrimary,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: isRetrying
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colorScheme.onPrimary,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded),
                          label: Text(actionLabel),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
