import 'dart:async';
import 'dart:convert';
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
    '0000',
    '1111',
    '2222',
    '3333',
    '4444',
    '5555',
    '6666',
    '7777',
    '8888',
    '9999',
    '1234',
    '4321',
    '0123',
    '3210',
    '1122',
    '1212',
  ];

  void _clearErrorOnInput() {
    if (!mounted) return;

    setState(() {
      _errorText = null;
      _realPinInvalid = false;
      _fakePinInvalid = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _realPinController.addListener(_clearErrorOnInput);
    _fakePinController.addListener(_clearErrorOnInput);
  }

  // -------------------------------------------------------------------------
  // THEME
  // -------------------------------------------------------------------------

  Color _accent(BuildContext context) {
    return Theme.of(context).colorScheme.primary;
  }

  Color _accentBright(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.secondary == Colors.transparent
        ? scheme.primary
        : scheme.secondary;
  }

  Color _onSurface(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return color == Colors.transparent ? MysticPalette.parchment : color;
  }

  bool _isWeakPin(String pin) => _weakPins.contains(pin);

  // -------------------------------------------------------------------------
  // PIN DECORATION
  // -------------------------------------------------------------------------

  InputDecoration _pinDecoration(
    BuildContext context, {
    required String label,
    required String hint,
    required String helper,
    required Color helperColor,
    required bool invalid,
    String? errorText,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = _accent(context);
    final accentBright = _accentBright(context);
    final onSurface = _onSurface(context);

    OutlineInputBorder border(Color color, {double width = 1}) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 3,
      errorText: errorText,
      errorMaxLines: 2,
      filled: true,
      fillColor: MysticPalette.abyss.withValues(alpha: 0.85),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 17,
        vertical: 19,
      ),
      labelStyle: theme.textTheme.bodyMedium?.copyWith(
        color: onSurface.withValues(alpha: 0.78),
      ),
      floatingLabelStyle: theme.textTheme.bodyMedium?.copyWith(
        color: accentBright,
        fontWeight: FontWeight.w700,
      ),
      hintStyle: theme.textTheme.bodySmall?.copyWith(
        color: onSurface.withValues(alpha: 0.42),
      ),
      helperStyle: theme.textTheme.bodySmall?.copyWith(
        color: helperColor,
        height: 1.4,
      ),
      errorStyle: theme.textTheme.bodySmall?.copyWith(
        color: scheme.error,
        height: 1.4,
      ),
      enabledBorder: border(
        invalid ? scheme.error : accent.withValues(alpha: 0.38),
      ),
      focusedBorder: border(accentBright, width: 1.8),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, width: 1.8),
    );
  }

  // -------------------------------------------------------------------------
  // ERFOLGSDIALOG
  // -------------------------------------------------------------------------

  Future<void> _showSetupCompletedDialog() async {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onSurface = _onSurface(context);
    final accent = _accentBright(context);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: MysticPalette.slateNight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(
              color: accent.withValues(alpha: 0.4),
              width: 1.2,
            ),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(23),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 70,
                      height: 70,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent.withValues(alpha: 0.12),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Icon(
                        Icons.verified_user_rounded,
                        size: 37,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 19),
                  Text(
                    'Dein Tresor ist bereit.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Dein persönlicher Epoka-Tresor wurde erfolgreich '
                    'eingerichtet. Bewahre beide PINs sorgfältig auf.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.55,
                      color: onSurface.withValues(alpha: 0.76),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: MysticPalette.abyss,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _DialogBullet(
                          color: accent,
                          icon: Icons.lock_open_rounded,
                          text: 'Echte PIN: öffnet deinen geschützten Bereich',
                        ),
                        const SizedBox(height: 13),
                        _DialogBullet(
                          color: accent,
                          icon: Icons.visibility_off_outlined,
                          text: 'Tarn-PIN: öffnet die alternative Tarn-Ansicht',
                        ),
                        const SizedBox(height: 13),
                        _DialogBullet(
                          color: accent,
                          icon: Icons.enhanced_encryption_outlined,
                          text:
                              'Deine Tresordaten werden lokal verschlüsselt gespeichert',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Sicherheit beginnt auch mit dir: Gib deine PINs '
                      'niemals weiter und bewahre sie sicher auf.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: onSurface.withValues(alpha: 0.78),
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(height: 21),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: scheme.onSecondary,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: const Text(
                      'Weiter zu Epoka',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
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

  // -------------------------------------------------------------------------
  // SPEICHERN
  // -------------------------------------------------------------------------

  Future<void> _savePins() async {
    if (_saving) return;

    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();

    if (realPin.length < 4 || fakePin.length < 4) {
      setState(() {
        _errorText = 'Bitte beide PINs mit mindestens 4 Ziffern festlegen.';
        _realPinInvalid = realPin.length < 4;
        _fakePinInvalid = fakePin.length < 4;
      });
      HapticFeedback.selectionClick();
      return;
    }

    if (realPin == fakePin) {
      setState(() {
        _errorText = 'Echte PIN und Tarn-PIN müssen unterschiedlich sein.';
        _fakePinInvalid = true;
      });
      HapticFeedback.selectionClick();
      return;
    }

    final startedAt = DateTime.now();
    const minDwell = Duration(seconds: 4);

    setState(() {
      _saving = true;
      _errorText = null;
      _realPinInvalid = false;
      _fakePinInvalid = false;
      _setupStatusText = 'KDF-Parameter & Schlüssel werden abgeleitet…';
    });

    final t1 = Timer(const Duration(milliseconds: 1400), () {
      if (mounted && _saving) {
        setState(() {
          _setupStatusText = 'Echter Tresor & Tarn-Slot werden versiegelt…';
        });
      }
    });

    final t2 = Timer(const Duration(milliseconds: 2800), () {
      if (mounted && _saving) {
        setState(() {
          _setupStatusText = 'Metadaten werden persistiert…';
        });
      }
    });

    FocusScope.of(context).unfocus();

    try {
      if (kDebugMode) {
        developer.log(
          '[VAULT-UI-01] Beide PINs validiert; Initialisierung wird gestartet.',
          name: 'ShadowSpeak.Vault',
        );
      }

      final controller = widget.controller;

      // Produktivbetrieb: ausschließlich Vault V3.
      // Kein Rückfall auf die alte V2-Initialisierung.
      if (controller is! VaultV3Initializer) {
        throw UnsupportedError(
          'Vault V3 wird von diesem Controller nicht unterstützt.',
        );
      }

      final v3Controller = controller as VaultV3Initializer;

      final initialPayload = Uint8List.fromList(
        utf8.encode(jsonEncode({'schema': 3})),
      );

      final VaultV3InitResult v3Result;
      try {
        v3Result = await v3Controller.initV3Vault(
          realPin: realPin,
          decoyPin: fakePin,
          payload: initialPayload,
        );
      } finally {
        initialPayload.fillRange(0, initialPayload.length, 0);
      }

      final VaultInitOutcome outcome;
      switch (v3Result) {
        case VaultV3InitResult.created:
          outcome = VaultInitOutcome.ok;
          break;
        case VaultV3InitResult.alreadyExists:
          outcome = VaultInitOutcome.alreadyExists;
          break;
      }

      if (kDebugMode) {
        developer.log(
          '[VAULT-UI-06] outcome=<redacted>',
          name: 'ShadowSpeak.Vault',
        );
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

  // -------------------------------------------------------------------------
  // DISPOSE
  // -------------------------------------------------------------------------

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

  // -------------------------------------------------------------------------
  // BUILD
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    final accent = _accent(context);
    final accentBright = _accentBright(context);
    final onSurface = _onSurface(context);
    final muted = onSurface.withValues(alpha: 0.68);
    final surface = theme.appBarTheme.backgroundColor ?? MysticPalette.obsidian;

    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();

    final realLen = realPin.length;
    final fakeLen = fakePin.length;

    final realWeak = realLen >= 4 && _isWeakPin(realPin);
    final pinsEqual = realLen >= 4 && fakeLen >= 4 && realPin == fakePin;

    final realReady = realLen >= 4 && !realWeak;
    final fakeReady = fakeLen >= 4 && !pinsEqual;

    return Scaffold(
      backgroundColor: MysticPalette.abyss,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 60,
        elevation: 0,
        backgroundColor: surface,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: Row(
          children: [
            Icon(
              Icons.shield_moon_outlined,
              color: accentBright,
              size: 23,
            ),
            const SizedBox(width: 11),
            Text(
              'EPOKA  /  TRESOR',
              style: textTheme.titleSmall?.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: onSurface,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Tooltip(
              message: _obscurePins ? 'PINs anzeigen' : 'PINs verbergen',
              child: IconButton(
                onPressed: _saving
                    ? null
                    : () => setState(
                          () => _obscurePins = !_obscurePins,
                        ),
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
            colors: [
              surface,
              MysticPalette.abyss,
              const Color(0xFF07100D),
            ],
            stops: const [0, 0.58, 1],
          ),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 10),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight > 36
                        ? constraints.maxHeight - 36
                        : 0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // HERO
                      const Center(child: _EpokaLogo()),
                      const SizedBox(height: 24),

                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 14,
                                color: accentBright,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                'PERSÖNLICHE TRESOR-EINRICHTUNG',
                                style: textTheme.labelSmall?.copyWith(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                  color: accentBright,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      Text(
                        'Dein privater Raum beginnt hier.',
                        textAlign: TextAlign.center,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                          letterSpacing: -0.5,
                          color: onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),

                      Text(
                        'Richte deinen persönlichen Epoka-Tresor ein. '
                        'Mit zwei unterschiedlichen PINs bestimmst du, '
                        'welcher geschützte Bereich geöffnet wird.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          height: 1.65,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: 27),

                      // SCHUTZKONZEPT
                      _SetupSectionTitle(
                        title: 'DEIN SCHUTZKONZEPT',
                        subtitle: 'Drei wichtige Dinge vor dem Start',
                        accent: accentBright,
                      ),
                      const SizedBox(height: 13),

                      _SetupInfoCard(
                        icon: Icons.key_rounded,
                        title: 'Dein persönlicher Zugang',
                        description:
                            'Deine echte PIN öffnet deinen geschützten '
                            'Epoka-Bereich.',
                        accent: accentBright,
                      ),
                      const SizedBox(height: 10),

                      _SetupInfoCard(
                        icon: Icons.visibility_off_outlined,
                        title: 'Deine separate Tarn-Ansicht',
                        description: 'Deine zweite PIN öffnet eine alternative '
                            'Ansicht. Sie ist von deiner echten PIN '
                            'getrennt und löst keine automatische '
                            'Löschung deines Tresors aus.',
                        accent: accentBright,
                      ),
                      const SizedBox(height: 10),

                      _SetupInfoCard(
                        icon: Icons.enhanced_encryption_outlined,
                        title: 'Verschlüsselte Tresordaten',
                        description: 'Deine lokal gespeicherten Tresordaten '
                            'werden verschlüsselt geschützt. Bewahre '
                            'deine Zugangsdaten deshalb sorgfältig auf.',
                        accent: accentBright,
                      ),
                      const SizedBox(height: 28),

                      // PIN-EINGABE
                      _SetupSectionTitle(
                        title: 'DEINE ZUGANGSDATEN',
                        subtitle: 'Lege zwei unterschiedliche PINs fest',
                        accent: accentBright,
                      ),
                      const SizedBox(height: 16),

                      // ECHTE PIN
                      _SetupPinHeader(
                        number: '01',
                        title: 'Echte PIN',
                        subtitle: 'Dein persönlicher Messenger-Zugang',
                        icon: Icons.lock_open_rounded,
                        accent: accentBright,
                      ),
                      const SizedBox(height: 11),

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
                            fontWeight: FontWeight.w700,
                            color: onSurface,
                            letterSpacing: _obscurePins ? 4 : 1.5,
                          ),
                          decoration: _pinDecoration(
                            context,
                            label: 'Echte PIN eingeben',
                            hint: 'Mindestens 4 Ziffern',
                            invalid: _realPinInvalid,
                            helper: realLen == 0
                                ? 'Wähle eine PIN, die du dir gut merken kannst.'
                                : realLen < 4
                                    ? 'Noch ${4 - realLen} Ziffer(n) erforderlich.'
                                    : realWeak
                                        ? 'Diese PIN ist leicht zu erraten. '
                                            'Bitte wähle eine stärkere PIN.'
                                        : 'PIN-Länge ausreichend · $realLen Ziffern',
                            helperColor: realWeak
                                ? scheme.error
                                : realReady
                                    ? accentBright
                                    : muted,
                            errorText: _realPinInvalid
                                ? 'Mindestens 4 Ziffern erforderlich'
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      _SetupPinProgress(
                        length: realLen,
                        ready: realReady,
                        accent: accentBright,
                        muted: muted,
                        label: realLen == 0
                            ? 'Noch keine PIN eingegeben'
                            : realWeak
                                ? 'Bitte eine weniger vorhersehbare PIN wählen'
                                : realReady
                                    ? 'Eingabe erfüllt die Mindestanforderung'
                                    : 'Mindestens 4 Ziffern erforderlich',
                      ),
                      const SizedBox(height: 25),

                      // TARN-PIN
                      _SetupPinHeader(
                        number: '02',
                        title: 'Tarn-PIN',
                        subtitle: 'Öffnet die alternative Tarn-Ansicht',
                        icon: Icons.visibility_off_outlined,
                        accent: accentBright,
                      ),
                      const SizedBox(height: 11),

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
                            fontWeight: FontWeight.w700,
                            color: onSurface,
                            letterSpacing: _obscurePins ? 4 : 1.5,
                          ),
                          decoration: _pinDecoration(
                            context,
                            label: 'Tarn-PIN eingeben',
                            hint: 'Muss sich von der echten PIN unterscheiden',
                            invalid: _fakePinInvalid,
                            helper: fakeLen == 0
                                ? 'Lege eine zweite, eigenständige PIN fest.'
                                : fakeLen < 4
                                    ? 'Noch ${4 - fakeLen} Ziffer(n) erforderlich.'
                                    : pinsEqual
                                        ? 'Beide PINs sind identisch. '
                                            'Bitte eine andere PIN wählen.'
                                        : 'Unterschiedlich zur echten PIN · $fakeLen Ziffern',
                            helperColor: pinsEqual
                                ? scheme.error
                                : fakeReady
                                    ? accentBright
                                    : muted,
                            errorText: _fakePinInvalid
                                ? pinsEqual
                                    ? 'Muss sich von der echten PIN unterscheiden'
                                    : 'Mindestens 4 Ziffern erforderlich'
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      _SetupPinProgress(
                        length: fakeLen,
                        ready: fakeReady,
                        accent: accentBright,
                        muted: muted,
                        label: fakeLen == 0
                            ? 'Noch keine Tarn-PIN eingegeben'
                            : pinsEqual
                                ? 'Die PINs müssen unterschiedlich sein'
                                : fakeReady
                                    ? 'Zweite PIN ist eigenständig'
                                    : 'Mindestens 4 Ziffern erforderlich',
                      ),
                      const SizedBox(height: 21),

                      // SICHERHEITSHINWEIS
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.075),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: accentBright,
                              size: 21,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Bitte sicher aufbewahren',
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    'Merke dir beide PINs gut. '
                                    'Verwende keine leicht erratbaren '
                                    'Zahlenfolgen und gib deine PINs '
                                    'niemals an andere Personen weiter.',
                                    style: textTheme.bodySmall?.copyWith(
                                      height: 1.5,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // FEHLER
                      if (_errorText != null) ...[
                        const SizedBox(height: 16),
                        Semantics(
                          liveRegion: true,
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: scheme.error.withValues(alpha: 0.11),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: scheme.error.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 20,
                                  color: scheme.error,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _errorText!,
                                    style: textTheme.bodyMedium?.copyWith(
                                      height: 1.45,
                                      color: scheme.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 24),

                      // EINRICHTUNGSSTATUS
                      if (_saving) ...[
                        Container(
                          padding: const EdgeInsets.all(17),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: accentBright,
                                    ),
                                  ),
                                  const SizedBox(width: 13),
                                  Expanded(
                                    child: Text(
                                      _setupStatusText,
                                      style: textTheme.bodyMedium?.copyWith(
                                        color: onSurface,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 15),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: LinearProgressIndicator(
                                  minHeight: 5,
                                  backgroundColor:
                                      accent.withValues(alpha: 0.15),
                                  color: accentBright,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Bitte Epoka während der Einrichtung geöffnet lassen.',
                                textAlign: TextAlign.center,
                                style: textTheme.bodySmall?.copyWith(
                                  color: muted,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 17),
                      ],

                      // HAUPTAKTION
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _saving ? null : _savePins,
                          style: FilledButton.styleFrom(
                            backgroundColor: accentBright,
                            foregroundColor: scheme.onSecondary,
                            disabledBackgroundColor:
                                accent.withValues(alpha: 0.3),
                            disabledForegroundColor:
                                onSurface.withValues(alpha: 0.55),
                            minimumSize: const Size.fromHeight(56),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                            elevation: 0,
                          ),
                          child: _saving
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox(
                                      width: 19,
                                      height: 19,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      child: Text(
                                        _setupStatusText,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.labelLarge?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.shield_outlined,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Persönlichen Tresor einrichten',
                                      style: textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 14,
                            color: accentBright.withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              'Gib deine PINs niemals an andere weiter.',
                              textAlign: TextAlign.center,
                              style: textTheme.bodySmall?.copyWith(
                                color: muted,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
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
// SECTION TITLE
// ---------------------------------------------------------------------------

class _SetupSectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color accent;

  const _SetupSectionTitle({
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: onSurface.withValues(alpha: 0.62),
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// INFORMATION CARD
// ---------------------------------------------------------------------------

class _SetupInfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final Color accent;

  const _SetupInfoCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: MysticPalette.slateNight.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: accent.withValues(alpha: 0.20),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              color: accent,
              size: 21,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: onSurface,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.5,
                    color: onSurface.withValues(alpha: 0.70),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// PIN HEADER
// ---------------------------------------------------------------------------

class _SetupPinHeader extends StatelessWidget {
  final String number;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;

  const _SetupPinHeader({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    return Row(
      children: [
        Container(
          width: 43,
          height: 43,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: accent.withValues(alpha: 0.3),
            ),
          ),
          child: Center(
            child: Text(
              number,
              style: theme.textTheme.labelLarge?.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w900,
                color: accent,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: onSurface.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
        Icon(
          icon,
          color: accent.withValues(alpha: 0.85),
          size: 22,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// PIN PROGRESS
// ---------------------------------------------------------------------------

class _SetupPinProgress extends StatelessWidget {
  final int length;
  final bool ready;
  final Color accent;
  final Color muted;
  final String label;

  const _SetupPinProgress({
    required this.length,
    required this.ready,
    required this.accent,
    required this.muted,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = (length / 4).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              ready
                  ? Icons.check_circle_outline_rounded
                  : Icons.info_outline_rounded,
              size: 15,
              color: ready ? accent : muted,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: ready ? accent : muted,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            backgroundColor: accent.withValues(alpha: 0.12),
            color: ready ? accent : accent.withValues(alpha: 0.65),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// LOGO
// ---------------------------------------------------------------------------

class _EpokaLogo extends StatelessWidget {
  const _EpokaLogo();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = scheme.secondary == Colors.transparent
        ? scheme.primary
        : scheme.secondary;

    return Semantics(
      image: true,
      label: 'Epoka Logo',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary.withValues(alpha: 0.48),
                  scheme.secondary.withValues(alpha: 0.16),
                  accent.withValues(alpha: 0.38),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.13),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            padding: const EdgeInsets.all(1.5),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(23),
              child: ColoredBox(
                color: MysticPalette.abyss,
                child: Image.asset(
                  'assets/images/logo_neu.png',
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.shield_moon_outlined,
                    size: 44,
                    color: accent,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 11),
          Text(
            'E P O K A',
            style: theme.textTheme.labelLarge?.copyWith(
              fontFamily: 'monospace',
              letterSpacing: 3.2,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// DIALOG BULLET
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
      height: 1.45,
      color: onSurface == Colors.transparent
          ? MysticPalette.parchment
          : onSurface.withValues(alpha: 0.9),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 10),
          child: Icon(
            icon,
            size: 17,
            color: color,
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: textStyle,
          ),
        ),
      ],
    );
  }
}
