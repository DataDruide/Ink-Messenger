import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';

class SetupVaultScreen extends StatefulWidget {
  final VaultController controller;

  const SetupVaultScreen({super.key, required this.controller});

  @override
  State<SetupVaultScreen> createState() => _SetupVaultScreenState();
}

class _SetupVaultScreenState extends State<SetupVaultScreen> {
  final TextEditingController _realPinController = TextEditingController();
  final TextEditingController _fakePinController = TextEditingController();
  final FocusNode _realPinFocus = FocusNode();
  final FocusNode _fakePinFocus = FocusNode();

  String? _errorText;
  bool _saving = false;
  bool _obscurePins = true;
  String _setupStatusText = 'Tresor wird eingerichtet…';

  bool _realPinInvalid = false;
  bool _fakePinInvalid = false;

  static const List<String> _weakPins = [
    '0000', '1111', '2222', '3333', '4444', '5555', '6666', '7777',
    '8888', '9999', '1234', '4321', '0123', '3210', '1122', '1212',
  ];

  void _clearErrorOnInput() {
    if (_errorText != null || _realPinInvalid || _fakePinInvalid) {
      setState(() {
        _errorText = null;
        _realPinInvalid = false;
        _fakePinInvalid = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _realPinController.addListener(_clearErrorOnInput);
    _fakePinController.addListener(_clearErrorOnInput);
  }

  // --- Theme-Helfer --------------------------------------------------------
  Color _accent(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  Color _accentBright(BuildContext context) {
    final primary = _accent(context);
    return primary == const Color(0xFFFF7A00)
        ? const Color(0xFFFF9500)
        : primary;
  }

  Color _onSurface(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return onSurface == Colors.transparent
        ? MysticPalette.parchment
        : onSurface;
  }

  bool _isWeakPin(String pin) => _weakPins.contains(pin);

  // --- Dialog --------------------------------------------------------------
  Future<void> _showSetupCompletedDialog() async {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onSurface = _onSurface(context);
    final accentBright = _accentBright(context);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: MysticPalette.slateNight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: scheme.primary.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.verified_user_outlined,
                          color: accentBright,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Schutz ist eingerichtet',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFamily: 'monospace',
                            color: accentBright,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Dein lokaler Tresor ist aktiv. Merke dir beide PINs gut:',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFamily: 'monospace',
                      height: 1.45,
                      color: onSurface,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: MysticPalette.abyss,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _DialogBullet(
                          color: accentBright,
                          icon: Icons.lock_open_rounded,
                          text: 'Echte PIN: öffnet deinen geschützten Chat',
                        ),
                        const SizedBox(height: 10),
                        _DialogBullet(
                          color: accentBright,
                          icon: Icons.shield_outlined,
                          text:
                              'Notfall-PIN: löscht Tresordaten & zeigt Notizen',
                        ),
                        const SizedBox(height: 10),
                        _DialogBullet(
                          color: accentBright,
                          icon: Icons.phone_iphone_outlined,
                          text: 'Alles bleibt lokal auf diesem Gerät',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Semantics(
                      button: true,
                      label: 'Weiter zum Messenger',
                      child: FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        style: FilledButton.styleFrom(
                          backgroundColor: accentBright,
                          foregroundColor: const Color(0xFF1A0D00),
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                        ),
                        child: Text(
                          'Weiter',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF1A0D00),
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

  // --- Speichern -----------------------------------------------------------
  Future<void> _savePins() async {
    if (_saving) return;

    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();

    if (realPin.length < 4 || fakePin.length < 4) {
      setState(() {
        _errorText =
            'Bitte beide PINs mit mindestens 4 Ziffern festlegen.';
        _realPinInvalid = realPin.length < 4;
        _fakePinInvalid = fakePin.length < 4;
      });
      HapticFeedback.selectionClick();
      return;
    }
    if (realPin == fakePin) {
      setState(() {
        _errorText =
            'Echte PIN und Notfall-PIN müssen unterschiedlich sein.';
        _fakePinInvalid = true;
      });
      HapticFeedback.selectionClick();
      return;
    }

    final startedAt = DateTime.now();
    const minDwell = Duration(seconds: 4);
    setState(() =>
        _setupStatusText = 'KDF-Parameter & Schlüssel werden abgeleitet…');

    final t1 = Timer(const Duration(milliseconds: 1400), () {
      if (mounted && _saving) {
        setState(() => _setupStatusText =
            'Echter Tresor & Notfall-Slot werden versiegelt…');
      }
    });
    final t2 = Timer(const Duration(milliseconds: 2800), () {
      if (mounted && _saving) {
        setState(() => _setupStatusText = 'Metadaten werden persistiert…');
      }
    });

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _errorText = null;
      _realPinInvalid = false;
      _fakePinInvalid = false;
    });

    try {
      if (kDebugMode) {
        developer.log(
            '[VAULT-UI-01] Beide PINs validiert; Initialisierung wird gestartet.',
            name: 'ShadowSpeak.Vault');
      }
      final controller = widget.controller;
      final VaultInitOutcome outcome;
      if (controller is VaultBridge) {
        outcome = await controller.initVaultOutcome(
          realPin: realPin,
          fakePin: fakePin,
        );
      } else {
        final ok = await controller.initVault(
          realPin: realPin,
          fakePin: fakePin,
        );
        outcome = ok ? VaultInitOutcome.ok : VaultInitOutcome.failed;
      }
      if (kDebugMode) {
        developer.log('[VAULT-UI-06] outcome=<redacted>',
            name: 'ShadowSpeak.Vault');
      }
      if (!mounted) return;

      final elapsed = DateTime.now().difference(startedAt);
      if (elapsed < minDwell) {
        await Future.delayed(minDwell - elapsed);
      }
      t1.cancel();
      t2.cancel();
      if (!mounted) return;

      if (outcome == VaultInitOutcome.ok) {
        setState(() => _saving = false);
        await _showSetupCompletedDialog();
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _saving = false;
          _errorText = outcome == VaultInitOutcome.alreadyExists
              ? 'Es existiert bereits ein lokaler Tresor auf diesem Gerät.'
              : 'Tresor konnte nicht eingerichtet werden.';
        });
      }
    } catch (error, stackTrace) {
      final elapsed = DateTime.now().difference(startedAt);
      if (elapsed < minDwell) {
        await Future.delayed(minDwell - elapsed);
      }
      if (kDebugMode) {
        developer.log(
          '[VAULT-UI-ERROR] Tresor-Setup fehlgeschlagen.',
          name: 'ShadowSpeak.Vault',
          error: error,
          stackTrace: stackTrace,
        );
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = 'Beim Einrichten ist ein Fehler aufgetreten.';
      });
    } finally {
      t1.cancel();
      t2.cancel();
    }
  }

  @override
  void dispose() {
    _realPinController.removeListener(_clearErrorOnInput);
    _fakePinController.removeListener(_clearErrorOnInput);
    if (_realPinController.text.isNotEmpty) {
      _realPinController.text = '0' * _realPinController.text.length;
    }
    if (_fakePinController.text.isNotEmpty) {
      _fakePinController.text = '0' * _fakePinController.text.length;
    }
    _realPinController.dispose();
    _fakePinController.dispose();
    _realPinFocus.dispose();
    _fakePinFocus.dispose();
    super.dispose();
  }

  // --- Build ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final accent = _accent(context);
    final accentBright = _accentBright(context);
    final onSurface = _onSurface(context);
    final surface = theme.appBarTheme.backgroundColor ?? MysticPalette.obsidian;

    final realLen = _realPinController.text.trim().length;
    final fakeLen = _fakePinController.text.trim().length;
    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();
    final realWeak = realLen >= 4 && _isWeakPin(realPin);
    final pinsEqual = realLen >= 4 && fakeLen >= 4 && realPin == fakePin;

    return Scaffold(
      backgroundColor: MysticPalette.abyss,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 56,
        backgroundColor: surface,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: Text(
          'PINs festlegen',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleLarge?.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                color: onSurface,
                height: 1.1,
              ) ??
              TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                color: onSurface,
                height: 1.1,
              ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Tooltip(
              message: _obscurePins ? 'PINs anzeigen' : 'PINs verbergen',
              child: IconButton(
                onPressed: _saving
                    ? null
                    : () => setState(() => _obscurePins = !_obscurePins),
                icon: Icon(
                  _obscurePins
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                color: accentBright,
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [surface, MysticPalette.abyss],
          ),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: ConstrainedBox(
                  constraints:
                      BoxConstraints(minHeight: constraints.maxHeight - 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(child: _ShadowSpeakLogo()),
                          const SizedBox(height: 20),
                          Text(
                            'Zwei PINs für deinen Alltag',
                            style: textTheme.titleLarge?.copyWith(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: onSurface,
                                ) ??
                                TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: onSurface,
                                ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Mit deiner echten PIN öffnest du den geschützten '
                            'Messenger. Mit der Notfall-PIN werden sensible '
                            'Tresordaten sofort gelöscht und harmlose Notizen '
                            'gezeigt.',
                            style: textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  height: 1.5,
                                  color: onSurface.withValues(alpha: 0.85),
                                ) ??
                                TextStyle(
                                  fontFamily: 'monospace',
                                  height: 1.5,
                                  color: onSurface.withValues(alpha: 0.85),
                                ),
                          ),
                          const SizedBox(height: 20),

                          // Echte PIN
                          MergeSemantics(
                            child: TextField(
                              key: const ValueKey('real-pin-input'),
                              controller: _realPinController,
                              focusNode: _realPinFocus,
                              enabled: !_saving,
                              obscureText: _obscurePins,
                              autocorrect: false,
                              enableSuggestions: false,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              textInputAction: TextInputAction.next,
                              autofillHints: const [
                                AutofillHints.newPassword,
                              ],
                              onSubmitted: (_) => _fakePinFocus.requestFocus(),
                              style: textTheme.bodyLarge?.copyWith(
                                fontFamily: 'monospace',
                                color: onSurface,
                                letterSpacing: _obscurePins ? 4 : 1.5,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Echte PIN · Messenger-Zugang',
                                helperText: realLen == 0
                                    ? 'Mindestens 4 Ziffern für deinen täglichen Zugang'
                                    : realLen < 4
                                        ? 'Noch ${4 - realLen} Ziffer(n) – mindestens 4 nötig'
                                        : realWeak
                                            ? '⚠︎ Diese PIN ist leicht zu erraten – wähle eine andere'
                                            : '✓ Bereit · $realLen Ziffern',
                                helperMaxLines: 3,
                                errorText: _realPinInvalid
                                    ? 'Mindestens 4 Ziffern erforderlich'
                                    : null,
                                errorMaxLines: 2,
                                errorStyle: textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  color: theme.colorScheme.error,
                                ),
                                labelStyle: textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  color: onSurface.withValues(alpha: 0.8),
                                ),
                                helperStyle: textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  color: realWeak
                                      ? accentBright
                                      : onSurface.withValues(alpha: 0.65),
                                ),
                                floatingLabelStyle:
                                    textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  color: accentBright,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: _realPinInvalid
                                        ? theme.colorScheme.error
                                        : accent.withValues(alpha: 0.4),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: accentBright,
                                    width: 1.6,
                                  ),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                                focusedErrorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.error,
                                    width: 1.6,
                                  ),
                                ),
                                filled: true,
                                fillColor: MysticPalette.abyss,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Notfall-PIN
                          MergeSemantics(
                            child: TextField(
                              key: const ValueKey('fake-pin-input'),
                              controller: _fakePinController,
                              focusNode: _fakePinFocus,
                              enabled: !_saving,
                              obscureText: _obscurePins,
                              autocorrect: false,
                              enableSuggestions: false,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              textInputAction: TextInputAction.done,
                              autofillHints: const [
                                AutofillHints.newPassword,
                              ],
                              onSubmitted: (_) => _savePins(),
                              style: textTheme.bodyLarge?.copyWith(
                                fontFamily: 'monospace',
                                color: onSurface,
                                letterSpacing: _obscurePins ? 4 : 1.5,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Notfall-PIN · Tarn-Ansicht',
                                helperText: fakeLen == 0
                                    ? 'Muss sich von der echten PIN unterscheiden'
                                    : fakeLen < 4
                                        ? 'Noch ${4 - fakeLen} Ziffer(n) – mindestens 4 nötig'
                                        : pinsEqual
                                            ? '⚠︎ Darf nicht mit der echten PIN übereinstimmen'
                                            : '✓ Anders als echte PIN · $fakeLen Ziffern',
                                helperMaxLines: 3,
                                errorText: _fakePinInvalid
                                    ? pinsEqual
                                        ? 'Muss sich von der echten PIN unterscheiden'
                                        : 'Mindestens 4 Ziffern erforderlich'
                                    : null,
                                errorMaxLines: 2,
                                errorStyle: textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  color: theme.colorScheme.error,
                                ),
                                labelStyle: textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  color: onSurface.withValues(alpha: 0.8),
                                ),
                                helperStyle: textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  color: pinsEqual
                                      ? accentBright
                                      : onSurface.withValues(alpha: 0.65),
                                ),
                                floatingLabelStyle:
                                    textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  color: accentBright,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: _fakePinInvalid
                                        ? theme.colorScheme.error
                                        : accent.withValues(alpha: 0.4),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: accentBright,
                                    width: 1.6,
                                  ),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                                focusedErrorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.error,
                                    width: 1.6,
                                  ),
                                ),
                                filled: true,
                                fillColor: MysticPalette.abyss,
                              ),
                            ),
                          ),

                          if (_errorText != null) ...[
                            const SizedBox(height: 14),
                            Semantics(
                              liveRegion: true,
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.error
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: theme.colorScheme.error
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.error_outline,
                                      size: 18,
                                      color: theme.colorScheme.error,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _errorText!,
                                        style: textTheme.bodyMedium?.copyWith(
                                          fontFamily: 'monospace',
                                          height: 1.4,
                                          color: theme.colorScheme.error,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 24),
                      Semantics(
                        button: true,
                        label: _saving
                            ? _setupStatusText
                            : 'Tresor einrichten',
                        child: FilledButton(
                          onPressed: _saving ? null : _savePins,
                          style: FilledButton.styleFrom(
                            backgroundColor: accentBright,
                            foregroundColor: const Color(0xFF1A0D00),
                            minimumSize: const Size(44, 52),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                            disabledBackgroundColor:
                                accent.withValues(alpha: 0.4),
                            disabledForegroundColor:
                                onSurface.withValues(alpha: 0.6),
                          ),
                          child: _saving
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Color(0xFF1A0D00),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Flexible(
                                      child: Text(
                                        _setupStatusText,
                                        style: textTheme.labelLarge?.copyWith(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF1A0D00),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  'Tresor einrichten',
                                  style: textTheme.labelLarge?.copyWith(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF1A0D00),
                                  ),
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

// ---------------------------------------------------------------------------
// Logo
// ---------------------------------------------------------------------------

class _ShadowSpeakLogo extends StatelessWidget {
  const _ShadowSpeakLogo();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accentBright = scheme.primary == const Color(0xFFFF7A00)
        ? const Color(0xFFFF9500)
        : scheme.primary;

    return Semantics(
      image: true,
      label: 'ShadowSpeak Logo',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary.withValues(alpha: 0.55),
                  scheme.primary.withValues(alpha: 0.12),
                  accentBright.withValues(alpha: 0.45),
                ],
              ),
            ),
            padding: const EdgeInsets.all(1.5),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: ColoredBox(
                color: MysticPalette.abyss,
                child: Image.asset(
                  'assets/images/logo_neu.png',
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.shield_moon_outlined,
                    size: 40,
                    color: accentBright,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'INK',
            style: theme.textTheme.labelLarge?.copyWith(
                  fontFamily: 'monospace',
                  letterSpacing: 3.2,
                  fontWeight: FontWeight.w700,
                  color: accentBright,
                ) ??
                TextStyle(
                  fontFamily: 'monospace',
                  letterSpacing: 3.2,
                  fontWeight: FontWeight.w700,
                  color: accentBright,
                ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Dialog-Bullet
// ---------------------------------------------------------------------------

class _DialogBullet extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;

  const _DialogBullet({
    required this.color,
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final textStyle = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      height: 1.4,
      color: onSurface == Colors.transparent
          ? MysticPalette.parchment
          : onSurface.withValues(alpha: 0.9),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 10),
          child: Icon(icon, size: 15, color: color),
        ),
        Expanded(child: Text(text, style: textStyle)),
      ],
    );
  }
}