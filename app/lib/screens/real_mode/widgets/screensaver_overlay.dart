import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../theme/mystic_theme.dart';

// Hinweis: Falls MatrixPalette noch existiert und anders heißt, bitte
// hier aliasen: typedef MatrixPalette = MysticPalette;
// Ich verwende durchgehend MysticPalette für Konsistenz mit main.dart.

class ScreenSaverSetupOverlay extends StatefulWidget {
  final bool isLoading;
  final bool hasLoadError;
  final TextEditingController passwordController;
  final TextEditingController confirmationController;
  final bool isSaving;
  final String? error;
  final String? loadError;
  final VoidCallback onRetry;
  final VoidCallback onSave;
  final int inactivityThresholdSecs;
  final ValueChanged<String> onChanged;

  const ScreenSaverSetupOverlay({
    super.key,
    required this.isLoading,
    required this.hasLoadError,
    required this.passwordController,
    required this.confirmationController,
    required this.isSaving,
    this.error,
    this.loadError,
    required this.onRetry,
    required this.onSave,
    required this.inactivityThresholdSecs,
    required this.onChanged,
  });

  @override
  State<ScreenSaverSetupOverlay> createState() =>
      _ScreenSaverSetupOverlayState();
}

class _ScreenSaverSetupOverlayState extends State<ScreenSaverSetupOverlay> {
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  final FocusNode _passFocus = FocusNode();
  final FocusNode _confirmFocus = FocusNode();

  @override
  void dispose() {
    _passFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const accentColor = Color(0xFFFF7A00);
    const accentBright = Color(0xFFFF9500);

    final passLen = widget.passwordController.text.length;
    final confirmLen = widget.confirmationController.text.length;
    final isValidLength = passLen >= 6 && passLen <= 12;
    final matches = confirmLen > 0 && confirmLen == passLen;
    final canSave = isValidLength && matches && !widget.isSaving;

    return Positioned.fill(
      child: PopScope(
        canPop: !widget.isSaving,
        child: Material(
          color: MysticPalette.abyss,
          child: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 1.4,
                colors: [
                  accentColor.withValues(alpha: 0.12),
                  MysticPalette.obsidian,
                  MysticPalette.abyss,
                ],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: AutofillGroup(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Semantics(
                              label: 'Sicherheits-Badge',
                              image: true,
                              child: Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: MysticPalette.obsidian,
                                  border: Border.all(
                                    color:
                                        accentColor.withValues(alpha: 0.5),
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          accentColor.withValues(alpha: 0.2),
                                      blurRadius: 24,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: const Center(
                                  child: Icon(
                                    Icons.shield_moon_outlined,
                                    size: 30,
                                    color: accentBright,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            widget.isLoading
                                ? 'Sicherheitsdaten werden geladen'
                                : widget.hasLoadError
                                    ? 'Sicherer Zugriff nicht verfügbar'
                                    : 'Bildschirmschoner einrichten',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                              color: MysticPalette.parchment,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            widget.isLoading
                                ? 'Der Real-Modus bleibt gesperrt, bis der sichere Speicher geprüft wurde.'
                                : widget.hasLoadError
                                    ? 'Der Real-Modus bleibt gesperrt, bis sichere Zugangsdaten geladen werden können.'
                                    : 'Lege einen separaten Zahlencode mit 6 bis 12 Ziffern fest. Nach ${widget.inactivityThresholdSecs} Sekunden ohne Eingabe wird er zum Entsperren benötigt.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                              height: 1.5,
                              color:
                                  MysticPalette.parchment.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 24),
                          if (!widget.isLoading && !widget.hasLoadError) ...[
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: MysticPalette.obsidian,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: accentColor.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextField(
                                    key: const ValueKey(
                                        'screen-saver-password'),
                                    controller: widget.passwordController,
                                    focusNode: _passFocus,
                                    obscureText: _obscurePass,
                                    enableSuggestions: false,
                                    autocorrect: false,
                                    autofillHints: const [
                                      AutofillHints.newPassword,
                                    ],
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    onSubmitted: (_) =>
                                        _confirmFocus.requestFocus(),
                                    onTapOutside: (_) => _passFocus.unfocus(),
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 18,
                                      letterSpacing: 6,
                                      color: MysticPalette.parchment,
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(12),
                                    ],
                                    onChanged: (val) {
                                      HapticFeedback.lightImpact();
                                      widget.onChanged(val);
                                    },
                                    decoration: InputDecoration(
                                      labelText:
                                          'Neuer Zahlencode (6-12 Ziffern)',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'monospace',
                                        letterSpacing: 0,
                                        fontSize: 13,
                                        color: accentBright,
                                      ),
                                      suffixIcon: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isValidLength)
                                            const Icon(
                                              Icons
                                                  .check_circle_outline_rounded,
                                              color: Colors.greenAccent,
                                              size: 20,
                                            )
                                          else
                                            Icon(
                                              Icons.pin_outlined,
                                              color: accentBright
                                                  .withValues(alpha: 0.6),
                                              size: 20,
                                            ),
                                          IconButton(
                                            tooltip: _obscurePass
                                                ? 'Code anzeigen'
                                                : 'Code verbergen',
                                            icon: Icon(
                                              _obscurePass
                                                  ? Icons.visibility_outlined
                                                  : Icons
                                                      .visibility_off_outlined,
                                              size: 20,
                                              color: accentBright
                                                  .withValues(alpha: 0.8),
                                            ),
                                            onPressed: () => setState(
                                              () => _obscurePass =
                                                  !_obscurePass,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  TextField(
                                    key: const ValueKey(
                                        'screen-saver-confirmation'),
                                    controller: widget.confirmationController,
                                    focusNode: _confirmFocus,
                                    obscureText: _obscureConfirm,
                                    enableSuggestions: false,
                                    autocorrect: false,
                                    autofillHints: const [
                                      AutofillHints.newPassword,
                                    ],
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) {
                                      if (canSave) widget.onSave();
                                    },
                                    onTapOutside: (_) =>
                                        _confirmFocus.unfocus(),
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 18,
                                      letterSpacing: 6,
                                      color: MysticPalette.parchment,
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(12),
                                    ],
                                    onChanged: (val) {
                                      HapticFeedback.lightImpact();
                                      widget.onChanged(val);
                                    },
                                    decoration: InputDecoration(
                                      labelText: 'Zahlencode bestätigen',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'monospace',
                                        letterSpacing: 0,
                                        fontSize: 13,
                                        color: accentBright,
                                      ),
                                      suffixIcon: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (matches)
                                            const Icon(
                                              Icons
                                                  .check_circle_outline_rounded,
                                              color: Colors.greenAccent,
                                              size: 20,
                                            )
                                          else
                                            Icon(
                                              Icons.lock_clock_outlined,
                                              color: accentBright
                                                  .withValues(alpha: 0.6),
                                              size: 20,
                                            ),
                                          IconButton(
                                            tooltip: _obscureConfirm
                                                ? 'Code anzeigen'
                                                : 'Code verbergen',
                                            icon: Icon(
                                              _obscureConfirm
                                                  ? Icons.visibility_outlined
                                                  : Icons
                                                      .visibility_off_outlined,
                                              size: 20,
                                              color: accentBright
                                                  .withValues(alpha: 0.8),
                                            ),
                                            onPressed: () => setState(
                                              () => _obscureConfirm =
                                                  !_obscureConfirm,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (passLen > 0) ...[
                                    const SizedBox(height: 12),
                                    _StrengthIndicator(
                                      passLen: passLen,
                                      isValidLength: isValidLength,
                                      confirmLen: confirmLen,
                                      matches: matches,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          if (widget.error != null ||
                              widget.loadError != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: MysticPalette.crimsonRune
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: MysticPalette.crimsonRune
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: MysticPalette.crimsonRune,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: SelectableText(
                                      widget.hasLoadError
                                          ? widget.loadError!
                                          : widget.error!,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                        color: MysticPalette.crimsonRune,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          const SizedBox(height: 12),
                          if (widget.isLoading)
                            const Center(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    CircularProgressIndicator(
                                      valueColor:
                                          AlwaysStoppedAnimation<Color>(
                                              accentBright),
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'Prüfe sicheren Speicher…',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                        color: MysticPalette.parchment,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (widget.hasLoadError)
                            FilledButton.icon(
                              onPressed: widget.onRetry,
                              style: FilledButton.styleFrom(
                                backgroundColor: accentColor,
                                foregroundColor: MysticPalette.obsidian,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text(
                                'Erneut versuchen',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          else
                            FilledButton(
                              key: const ValueKey(
                                  'screen-saver-setup-submit'),
                              onPressed: canSave ? widget.onSave : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: accentColor,
                                foregroundColor: const Color(0xFF1A0D00),
                                disabledBackgroundColor: accentColor
                                    .withValues(alpha: 0.25),
                                disabledForegroundColor: const Color(
                                        0xFF1A0D00)
                                    .withValues(alpha: 0.5),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 4,
                              ),
                              child: widget.isSaving
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                                Colors.black),
                                      ),
                                    )
                                  : const Text(
                                      'Passwort sicher speichern',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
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
        ),
      ),
    );
  }
}

class _StrengthIndicator extends StatelessWidget {
  final int passLen;
  final bool isValidLength;
  final int confirmLen;
  final bool matches;

  const _StrengthIndicator({
    required this.passLen,
    required this.isValidLength,
    required this.confirmLen,
    required this.matches,
  });

  @override
  Widget build(BuildContext context) {
    const accentBright = Color(0xFFFF9500);
    final strength = passLen < 6
        ? 0.33
        : passLen < 9
            ? 0.66
            : 1.0;
    final strengthColor = passLen < 6
        ? Colors.amber
        : passLen < 9
            ? Colors.lightGreen
            : Colors.greenAccent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Passwortstärke: ${(strength * 100).round()} Prozent',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: strength,
              minHeight: 4,
              backgroundColor: MysticPalette.obsidian,
              valueColor: AlwaysStoppedAnimation<Color>(strengthColor),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                'Eingabe: $passLen / 12 Stellen',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: isValidLength ? Colors.greenAccent : accentBright,
                ),
              ),
            ),
            if (confirmLen > 0) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  matches ? 'Codes stimmen überein' : 'Stimmt noch nicht überein',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: matches ? Colors.greenAccent : Colors.amber,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class ScreenSaverUnlockOverlay extends StatefulWidget {
  final TextEditingController unlockController;
  final bool isVerifying;
  final String? error;
  final bool isNumericCode;
  final VoidCallback onUnlock;
  final VoidCallback onActivity;

  const ScreenSaverUnlockOverlay({
    super.key,
    required this.unlockController,
    required this.isVerifying,
    this.error,
    required this.isNumericCode,
    required this.onUnlock,
    required this.onActivity,
  });

  @override
  State<ScreenSaverUnlockOverlay> createState() =>
      _ScreenSaverUnlockOverlayState();
}

class _ScreenSaverUnlockOverlayState extends State<ScreenSaverUnlockOverlay> {
  bool _obscure = true;
  final FocusNode _unlockFocus = FocusNode();

  @override
  void dispose() {
    _unlockFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const accentColor = Color(0xFFFF7A00);
    const accentBright = Color(0xFFFF9500);

    return Positioned.fill(
      child: PopScope(
        canPop: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivity,
          child: Material(
            color: MysticPalette.abyss,
            child: Container(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.center,
                  radius: 1.2,
                  colors: [
                    accentColor.withValues(alpha: 0.1),
                    MysticPalette.obsidian,
                    MysticPalette.abyss,
                  ],
                ),
              ),
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 32),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: AutofillGroup(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              label: 'Geschützte Sitzung',
                              image: true,
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: MysticPalette.obsidian,
                                  border: Border.all(
                                    color:
                                        accentColor.withValues(alpha: 0.55),
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accentColor
                                          .withValues(alpha: 0.22),
                                      blurRadius: 28,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Image.asset(
                                    'assets/images/shadowspeak_logo.png',
                                    width: 58,
                                    height: 58,
                                    errorBuilder: (_, __, ___) => const Icon(
                                      Icons.shield_moon_outlined,
                                      size: 48,
                                      color: accentBright,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 28),
                            const Text(
                              'Sitzung geschützt',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                color: MysticPalette.parchment,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Gib deinen separaten Bildschirmschoner-Code ein, um fortzufahren.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                height: 1.4,
                                color: MysticPalette.parchment
                                    .withValues(alpha: 0.7),
                              ),
                            ),
                            const SizedBox(height: 28),
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: MysticPalette.obsidian,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: widget.error != null
                                      ? MysticPalette.crimsonRune
                                          .withValues(alpha: 0.45)
                                      : accentColor.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                children: [
                                  TextField(
                                    key: const ValueKey(
                                        'screen-saver-unlock'),
                                    controller: widget.unlockController,
                                    focusNode: _unlockFocus,
                                    autofocus: true,
                                    obscureText: _obscure,
                                    enableSuggestions: false,
                                    autocorrect: false,
                                    autofillHints: const [
                                      AutofillHints.password,
                                    ],
                                    keyboardType: widget.isNumericCode
                                        ? TextInputType.number
                                        : TextInputType.visiblePassword,
                                    textInputAction: TextInputAction.done,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 22,
                                      letterSpacing: 8,
                                      color: MysticPalette.parchment,
                                    ),
                                    inputFormatters: widget.isNumericCode
                                        ? [
                                            FilteringTextInputFormatter
                                                .digitsOnly,
                                            LengthLimitingTextInputFormatter(
                                                12),
                                          ]
                                        : [
                                            LengthLimitingTextInputFormatter(
                                                64),
                                          ],
                                    onChanged: (_) {
                                      HapticFeedback.lightImpact();
                                      widget.onActivity();
                                    },
                                    onSubmitted: (_) => widget.onUnlock(),
                                    onTapOutside: (_) =>
                                        _unlockFocus.unfocus(),
                                    decoration: InputDecoration(
                                      labelText:
                                          'Bildschirmschoner-Passwort',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'monospace',
                                        letterSpacing: 0,
                                        fontSize: 13,
                                        color: accentBright,
                                      ),
                                      errorText: widget.error,
                                      errorStyle: const TextStyle(
                                        fontFamily: 'monospace',
                                        color: MysticPalette.crimsonRune,
                                      ),
                                      suffixIcon: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: _obscure
                                                ? 'Passwort anzeigen'
                                                : 'Passwort verbergen',
                                            icon: Icon(
                                              _obscure
                                                  ? Icons.visibility_outlined
                                                  : Icons
                                                      .visibility_off_outlined,
                                              size: 20,
                                              color: accentBright,
                                            ),
                                            onPressed: () => setState(
                                              () => _obscure = !_obscure,
                                            ),
                                          ),
                                          const Padding(
                                            padding: EdgeInsets.only(
                                                right: 8),
                                            child: Icon(
                                              Icons.key_rounded,
                                              color: accentBright,
                                              size: 20,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                key: const ValueKey(
                                    'screen-saver-unlock-submit'),
                                onPressed:
                                    widget.isVerifying ? null : widget.onUnlock,
                                style: FilledButton.styleFrom(
                                  backgroundColor: accentColor,
                                  foregroundColor: const Color(0xFF1A0D00),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 16),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  elevation: 4,
                                ),
                                child: widget.isVerifying
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                  Colors.black),
                                        ),
                                      )
                                    : const Text(
                                        'Entsperren',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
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
          ),
        ),
      ),
    );
  }
}