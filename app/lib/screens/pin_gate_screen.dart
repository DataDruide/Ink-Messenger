import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';
import 'decoy_mode_screen.dart';
import 'onboarding_screen.dart';
import 'real_mode_screen.dart';
import 'setup_vault_screen.dart';

const Color _kAccentOrange = Color(0xFFFF7A00);
const Color _kAccentOrangeBright = Color(0xFFFF9500);
const Color _kDangerRed = Color(0xFFE5484D);

class PinGateScreen extends StatefulWidget {
  final VaultController controller;

  const PinGateScreen({super.key, required this.controller});

  @override
  State<PinGateScreen> createState() => _PinGateScreenState();
}

class _PinGateScreenState extends State<PinGateScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _pinController = TextEditingController();
  final FocusNode _pinFocus = FocusNode();

  String? _errorText;
  String? _infoBanner;
  bool _hasVault = false;
  bool _isChecking = false;
  bool _welcomeShown = false;
  bool _obscurePin = true;

  late final AnimationController _logoPulse;

  @override
  void initState() {
    super.initState();
    _logoPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    unawaited(_refreshVaultState());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showWelcomeDialog();
    });
  }

  @override
  void dispose() {
    _logoPulse.dispose();
    _pinController.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Color _resolvePrimaryAccent(ThemeData theme) {
    final primary = theme.colorScheme.primary;
    return primary == Colors.transparent ? _kAccentOrange : primary;
  }

  Color _resolveBrightAccent(ThemeData theme) {
    final primary = _resolvePrimaryAccent(theme);
    return primary == _kAccentOrange ? _kAccentOrangeBright : primary;
  }

  Color _resolveOnPrimary(ThemeData theme) {
    final primary = _resolvePrimaryAccent(theme);
    return primary == _kAccentOrange
        ? const Color(0xFF1A0D00)
        : theme.colorScheme.onPrimary;
  }

  Color _resolveDangerColor(ThemeData theme) {
    final error = theme.colorScheme.error;
    return error == Colors.transparent ? _kDangerRed : error;
  }

  // ---------------------------------------------------------------
  // Willkommens-Dialog
  // ---------------------------------------------------------------
  Future<void> _showWelcomeDialog() async {
    if (_welcomeShown || !mounted) return;
    _welcomeShown = true;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final textTheme = theme.textTheme;
        final accent = _resolvePrimaryAccent(theme);
        final onAccent = _resolveOnPrimary(theme);
        final surface =
            theme.dialogTheme.backgroundColor ?? MysticPalette.obsidian;
        final onSurface = theme.colorScheme.onSurface == Colors.transparent
            ? MysticPalette.parchment
            : theme.colorScheme.onSurface;
        final maxWidth = MediaQuery.of(dialogContext).size.width * 0.92;

        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth.clamp(320, 560)),
            child: Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: accent.withValues(alpha: 0.55),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.22),
                    blurRadius: 32,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header mit Logo
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                    child: Row(
                      children: [
                        AnimatedBuilder(
                          animation: _logoPulse,
                          builder: (context, child) {
                            final glow = 0.16 + 0.14 * _logoPulse.value;
                            return Container(
                              width: 56,
                              height: 56,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: MysticPalette.abyss,
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.55),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: glow),
                                    blurRadius: 18,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: child,
                            );
                          },
                          child: ClipOval(
                            child: Image.asset(
                              'assets/images/logo_neu.png',
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.auto_awesome,
                                color: MysticPalette.emberGold,
                                size: 26,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Willkommen bei Epoka',
                                style: textTheme.titleLarge?.copyWith(
                                      color: onSurface,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 20,
                                    ) ??
                                    TextStyle(
                                      color: onSurface,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 20,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Dein privater Messenger',
                                style: textTheme.bodySmall?.copyWith(
                                      color: onSurface.withValues(alpha: 0.7),
                                      fontSize: 13,
                                    ) ??
                                    TextStyle(
                                      color: onSurface.withValues(alpha: 0.7),
                                      fontSize: 13,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Einleitung
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                    child: Text(
                      'Schön, dass du da bist. Epoka ist verschlüsselt, '
                      'minimalistisch und ohne Ballast – du behältst die '
                      'Kontrolle über deine Daten.',
                      style: textTheme.bodyMedium?.copyWith(
                            color: onSurface.withValues(alpha: 0.85),
                            fontSize: 14,
                            height: 1.45,
                          ) ??
                          TextStyle(
                            color: onSurface.withValues(alpha: 0.85),
                            fontSize: 14,
                            height: 1.45,
                          ),
                    ),
                  ),

                  // Verbots-Kacheln
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        _NoTrackerTile(
                          icon: Icons.location_off_rounded,
                          title: 'Kein GPS',
                          subtitle: 'Keine Standortdaten',
                        ),
                        SizedBox(height: 10),
                        _NoTrackerTile(
                          icon: Icons.bluetooth_disabled_rounded,
                          title: 'Kein Bluetooth',
                          subtitle: 'Keine Geräte-Kopplung',
                        ),
                        SizedBox(height: 10),
                        _NoTrackerTile(
                          icon: Icons.track_changes_rounded,
                          title: 'Keine Tracker',
                          subtitle: 'Kein Tracking, keine Werbe-ID',
                        ),
                      ],
                    ),
                  ),

                  // Fußzeile
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: MysticPalette.astralCyan,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Datenschutz by Design – keine Standort- oder '
                            'Bewegungsdaten.',
                            style: textTheme.bodySmall?.copyWith(
                                  color: MysticPalette.astralCyan
                                      .withValues(alpha: 0.9),
                                  fontSize: 12,
                                  height: 1.35,
                                ) ??
                                TextStyle(
                                  color: MysticPalette.astralCyan
                                      .withValues(alpha: 0.9),
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Aktion
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          Navigator.of(dialogContext).pop();
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.check_circle_rounded),
                        label: Text(
                          'Verstanden',
                          style: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: onAccent,
                              ) ??
                              TextStyle(
                                fontWeight: FontWeight.w700,
                                color: onAccent,
                              ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------
  // Vault-State
  // ---------------------------------------------------------------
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

  // ---------------------------------------------------------------
  // PIN prüfen
  // ---------------------------------------------------------------
  Future<void> _submitPin() async {
    if (_isChecking) return;

    final submittedPin = _pinController.text.trim();
    if (submittedPin.isEmpty) {
      HapticFeedback.heavyImpact();
      setState(() => _errorText = 'Bitte eine PIN eingeben.');
      _pinFocus.requestFocus();
      return;
    }

    HapticFeedback.lightImpact();
    setState(() {
      _isChecking = true;
      _errorText = null;
    });

    try {
      final vaultFormat = await widget.controller.vaultStatus();
      if (vaultFormat == VaultFormat.v3) {
        await _submitV3Pin(submittedPin);
        return;
      }

      // V2 und Legacy behalten ihren bisherigen PIN-Prüfpfad.
      final mode = await widget.controller.verifyPin(submittedPin);
      _pinController.clear();
      if (!mounted) return;

      setState(() => _isChecking = false);

      if (mode == PinMode.real) {
        HapticFeedback.mediumImpact();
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
                'Decoy-Modus geöffnet – der echte Vault bleibt unverändert.';
          });
        }
      } else {
        HapticFeedback.heavyImpact();
        setState(
          () => _errorText = 'Ungültige PIN oder Vault nicht vorhanden.',
        );
        _pinFocus.requestFocus();
      }
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _isChecking = false;
        _errorText = '$e';
      });
    }
  }

  Future<void> _submitV3Pin(String submittedPin) async {
    final controller = widget.controller;

    if (controller is! VaultV3Unlocker) {
      throw StateError(
        'Der Controller unterstützt den sicheren V3-Unlock nicht.',
      );
    }

    final unlocker = controller as VaultV3Unlocker;
    final result = await unlocker.unlockV3Vault(submittedPin);

    _pinController.clear();
    if (!mounted) {
      final session = result.session;
      if (session != null) {
        if (controller is VaultV3SessionCloser) {
          final closer = controller as VaultV3SessionCloser;
          await closer.closeV3Session(session);
        } else {
          throw StateError(
            'V3-Session kann nach dem Schließen des PIN-Gates '
            'nicht sicher geschlossen werden.',
          );
        }
      }
      return;
    }

    setState(() => _isChecking = false);

    if (result.status == VaultV3UnlockStatus.decoyTriggered) {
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
              'Decoy-Modus geöffnet – der echte Vault bleibt unverändert.';
        });
      }
      return;
    }

    final session = result.session;
    if (session == null || session.isClosed) {
      throw StateError(
        'Der V3-Unlock lieferte keine gültige Session.',
      );
    }

    HapticFeedback.mediumImpact();

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RealModeScreen(
          controller: controller,
          realPin: null,
          v3Session: session,
          onLock: () => Navigator.of(context).pop(),
        ),
      ),
    );

    await _refreshVaultState();
  }

  // ---------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final onAccent = _resolveOnPrimary(theme);
    final onSurface = theme.colorScheme.onSurface == Colors.transparent
        ? MysticPalette.parchment
        : theme.colorScheme.onSurface;
    final inputTheme = theme.inputDecorationTheme;

    final statusColor = _hasVault
        ? MysticPalette.astralCyan
        : const Color.fromARGB(255, 29, 148, 8);
    final pinLength = _pinController.text.length;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              MysticPalette.arcaneIndigo,
              accent.withValues(alpha: 0.08),
              MysticPalette.abyss,
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight > 48
                        ? constraints.maxHeight - 48
                        : 0,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Logo mit sanftem Puls
                      Center(
                        child: AnimatedBuilder(
                          animation: _logoPulse,
                          builder: (context, child) {
                            final glow = 0.16 + 0.14 * _logoPulse.value;
                            return Container(
                              width: 112,
                              height: 112,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: MysticPalette.obsidian,
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: glow),
                                    blurRadius: 24,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: child,
                            );
                          },
                          child: Image.asset(
                            'assets/images/logo_neu.png',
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
                      const SizedBox(height: 14),
                      Text(
                        'Epoka Messenger',
                        style: textTheme.headlineMedium?.copyWith(
                              fontSize: 32,
                              fontWeight: FontWeight.w600,
                              color: onSurface,
                            ) ??
                            TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w600,
                              color: onSurface,
                            ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),

                      // Status-Badge
                      Center(
                        child: Semantics(
                          label: _hasVault
                              ? 'Status: Vault aktiv'
                              : 'Status: Kein aktiver Vault',
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _hasVault
                                      ? Icons.shield_rounded
                                      : Icons.shield_outlined,
                                  size: 16,
                                  color: statusColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _hasVault
                                      ? 'Vault aktiv'
                                      : 'Kein aktiver Vault',
                                  style: textTheme.labelLarge?.copyWith(
                                        color: statusColor,
                                        fontWeight: FontWeight.w600,
                                      ) ??
                                      TextStyle(
                                        color: statusColor,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Info-Banner
                      if (_infoBanner != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: accentBright,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _infoBanner!,
                                  style: textTheme.bodyMedium?.copyWith(
                                        color: onSurface,
                                      ) ??
                                      TextStyle(color: onSurface),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),

                      // PIN-Feld
                      TextField(
                        key: const ValueKey('pin-gate-input'),
                        controller: _pinController,
                        focusNode: _pinFocus,
                        obscureText: _obscurePin,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: const [AutofillHints.password],
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        maxLength: 8,
                        enabled: !_isChecking,
                        cursorColor: accent,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (_) {
                          setState(() {
                            if (_errorText != null) _errorText = null;
                          });
                        },
                        onSubmitted: (_) => _submitPin(),
                        decoration: InputDecoration(
                          labelText: 'PIN',
                          counterText: '',
                          filled: inputTheme.filled,
                          fillColor: inputTheme.fillColor,
                          border: inputTheme.border,
                          enabledBorder: inputTheme.enabledBorder,
                          focusedBorder: inputTheme.focusedBorder ??
                              OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: accentBright,
                                  width: 1.5,
                                ),
                              ),
                          prefixIcon: Icon(
                            Icons.lock_outline_rounded,
                            color: accentBright,
                          ),
                          suffixIcon: IconButton(
                            tooltip:
                                _obscurePin ? 'PIN anzeigen' : 'PIN verbergen',
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() => _obscurePin = !_obscurePin);
                            },
                            icon: Icon(
                              _obscurePin
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                          errorText: _errorText,
                        ),
                      ),

                      // PIN-Punkte-Anzeige
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(8, (i) {
                          final filled = i < pinLength;
                          return Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: filled
                                  ? accent
                                  : onSurface.withValues(alpha: 0.18),
                            ),
                          );
                        }),
                      ),

                      const SizedBox(height: 16),

                      // Anmelden-Button
                      FilledButton(
                        onPressed: _isChecking ? null : _submitPin,
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: _isChecking
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        onAccent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'Prüfe…',
                                    style: textTheme.labelLarge?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: onAccent,
                                        ) ??
                                        TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: onAccent,
                                        ),
                                  ),
                                ],
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.login_rounded, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Anmelden',
                                    style: textTheme.labelLarge?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: onAccent,
                                        ) ??
                                        TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: onAccent,
                                        ),
                                  ),
                                ],
                              ),
                      ),

                      const SizedBox(height: 12),

                      // Vault einrichten
                      OutlinedButton.icon(
                        onPressed: _isChecking ? null : _openSetup,
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(
                            color: accent.withValues(alpha: 0.5),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: Icon(
                          _hasVault
                              ? Icons.restart_alt_rounded
                              : Icons.vpn_key_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _hasVault
                              ? 'Vault neu initialisieren'
                              : 'Vault einrichten',
                        ),
                      ),

                      const SizedBox(height: 8),

                      // Onboarding
                      TextButton.icon(
                        onPressed: _isChecking ? null : _openOnboarding,
                        icon: const Icon(
                          Icons.terminal,
                          size: 18,
                          color: MysticPalette.astralCyan,
                        ),
                        label: Text(
                          'Zum Onboarding',
                          style: textTheme.labelLarge?.copyWith(
                                color: MysticPalette.astralCyan,
                              ) ??
                              const TextStyle(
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
      ),
    );
  }
}

// ---------------------------------------------------------------
// Kachel für „Kein GPS / Bluetooth / Tracker"
// ---------------------------------------------------------------
class _NoTrackerTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _NoTrackerTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final state = context.findAncestorStateOfType<_PinGateScreenState>();
    final danger = state?._resolveDangerColor(theme) ?? _kDangerRed;
    final onSurface = theme.colorScheme.onSurface == Colors.transparent
        ? MysticPalette.parchment
        : theme.colorScheme.onSurface;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: danger.withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        children: [
          // Verbotszeichen: Icon mit Schrägstrich-Overlay
          SizedBox(
            width: 38,
            height: 38,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: danger.withValues(alpha: 0.12),
                    border: Border.all(
                      color: danger.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: danger,
                  ),
                ),
                // Schrägstrich (Verbotszeichen)
                Transform.rotate(
                  angle: -0.785398, // -45°
                  child: Container(
                    width: 46,
                    height: 2,
                    color: danger.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.bodyMedium?.copyWith(
                        color: onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ) ??
                      TextStyle(
                        color: onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: textTheme.bodySmall?.copyWith(
                        color: onSurface.withValues(alpha: 0.68),
                        fontSize: 12,
                      ) ??
                      TextStyle(
                        color: onSurface.withValues(alpha: 0.68),
                        fontSize: 12,
                      ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.block_rounded,
            size: 18,
            color: danger,
          ),
        ],
      ),
    );
  }
}
