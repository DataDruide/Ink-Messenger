import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../theme/mystic_theme.dart';

class ScreenSaverSetupOverlay extends StatelessWidget {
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
  Widget build(BuildContext context) {
    const accentColor = Color(0xFFFF7A00);
    const accentBright = Color(0xFFFF9500);

    final passLen = passwordController.text.length;
    final confirmLen = confirmationController.text.length;
    final isValidLength = passLen >= 6 && passLen <= 12;

    return Positioned.fill(
      child: Material(
        color: MatrixPalette.abyss,
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topCenter,
              radius: 1.4,
              colors: [
                accentColor.withValues(alpha: 0.12),
                MatrixPalette.obsidian,
                MatrixPalette.abyss,
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // High-Class Cyber Shield Badge
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: MatrixPalette.slateNight,
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.5),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: accentColor.withValues(alpha: 0.2),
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
                      const SizedBox(height: 14),

                      Text(
                        isLoading
                            ? 'Sicherheitsdaten werden geladen'
                            : hasLoadError
                                ? 'Sicherer Zugriff nicht verfügbar'
                                : 'Bildschirmschoner einrichten',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: MatrixPalette.parchment,
                        ),
                      ),
                      const SizedBox(height: 10),

                      Text(
                        isLoading
                            ? 'Der Real-Modus bleibt gesperrt, bis der sichere Speicher geprüft wurde.'
                            : hasLoadError
                                ? 'Der Real-Modus bleibt gesperrt, bis sichere Zugangsdaten geladen werden können.'
                                : 'Lege einen separaten Zahlencode mit 6 bis 12 Ziffern fest. Nach $inactivityThresholdSecs Sekunden ohne Eingabe wird er zum Entsperren benötigt.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          height: 1.5,
                          color: MatrixPalette.parchment.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 24),

                      if (!isLoading && !hasLoadError) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: MatrixPalette.slateNight,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                key: const ValueKey('screen-saver-password'),
                                controller: passwordController,
                                obscureText: true,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 18,
                                  letterSpacing: 6,
                                  color: MatrixPalette.parchment,
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(12),
                                ],
                                onChanged: (val) {
                                  HapticFeedback.lightImpact();
                                  onChanged(val);
                                },
                                decoration: InputDecoration(
                                  labelText: 'Neuer Zahlencode (6-12 Ziffern)',
                                  labelStyle: const TextStyle(
                                    fontFamily: 'monospace',
                                    letterSpacing: 0,
                                    fontSize: 13,
                                    color: accentBright,
                                  ),
                                  suffixIcon: Icon(
                                    isValidLength
                                        ? Icons.check_circle_outline_rounded
                                        : Icons.pin_outlined,
                                    color: isValidLength
                                        ? Colors.greenAccent
                                        : accentBright.withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                key: const ValueKey('screen-saver-confirmation'),
                                controller: confirmationController,
                                obscureText: true,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 18,
                                  letterSpacing: 6,
                                  color: MatrixPalette.parchment,
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(12),
                                ],
                                onChanged: (val) {
                                  HapticFeedback.lightImpact();
                                  onChanged(val);
                                },
                                onSubmitted: (_) => onSave(),
                                decoration: InputDecoration(
                                  labelText: 'Zahlencode bestätigen',
                                  labelStyle: const TextStyle(
                                    fontFamily: 'monospace',
                                    letterSpacing: 0,
                                    fontSize: 13,
                                    color: accentBright,
                                  ),
                                  suffixIcon: Icon(
                                    confirmLen > 0 && confirmLen == passLen
                                        ? Icons.check_circle_outline_rounded
                                        : Icons.lock_clock_outlined,
                                    color: confirmLen > 0 && confirmLen == passLen
                                        ? Colors.greenAccent
                                        : accentBright.withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              if (passLen > 0) ...[
                                const SizedBox(height: 12),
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
                                          color: isValidLength
                                              ? Colors.greenAccent
                                              : accentBright,
                                        ),
                                      ),
                                    ),
                                    if (confirmLen > 0) ...[
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          confirmLen == passLen
                                              ? 'Codes stimmen überein'
                                              : 'Stimmt noch nicht überein',
                                          textAlign: TextAlign.end,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                            color: confirmLen == passLen
                                                ? Colors.greenAccent
                                                : Colors.amber,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      if (error != null || loadError != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: MysticPalette.crimsonRune.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: MysticPalette.crimsonRune.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded,
                                  color: MysticPalette.crimsonRune, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  hasLoadError ? loadError! : error!,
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

                      if (isLoading)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: CircularProgressIndicator(
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(accentBright),
                            ),
                          ),
                        )
                      else if (hasLoadError)
                        FilledButton.icon(
                          onPressed: onRetry,
                          style: FilledButton.styleFrom(
                            backgroundColor: accentColor,
                            foregroundColor: MatrixPalette.obsidian,
                            padding: const EdgeInsets.symmetric(vertical: 13),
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
                          key: const ValueKey('screen-saver-setup-submit'),
                          onPressed: isSaving ? null : onSave,
                          style: FilledButton.styleFrom(
                            backgroundColor: accentColor,
                            foregroundColor: const Color(0xFF1A0D00),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 4,
                          ),
                          child: isSaving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    valueColor:
                                        AlwaysStoppedAnimation<Color>(Colors.black),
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
    );
  }
}

class ScreenSaverUnlockOverlay extends StatelessWidget {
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
  Widget build(BuildContext context) {
    const accentColor = Color(0xFFFF7A00);
    const accentBright = Color(0xFFFF9500);

    return Positioned.fill(
      child: PopScope(
        canPop: false,
        child: Material(
          color: MatrixPalette.abyss,
          child: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 1.2,
                colors: [
                  accentColor.withValues(alpha: 0.1),
                  MatrixPalette.obsidian,
                  MatrixPalette.abyss,
                ],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Floating Glowing Shield Circle
                        Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: MatrixPalette.slateNight,
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.55),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: accentColor.withValues(alpha: 0.22),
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
                        const SizedBox(height: 28),

                        const Text(
                          'Sitzung geschützt',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: MatrixPalette.parchment,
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
                            color: MatrixPalette.parchment.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 28),

                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: MatrixPalette.slateNight,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: error != null
                                  ? MysticPalette.crimsonRune.withValues(alpha: 0.45)
                                  : accentColor.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            children: [
                              TextField(
                                key: const ValueKey('screen-saver-unlock'),
                                controller: unlockController,
                                obscureText: true,
                                keyboardType: isNumericCode
                                    ? TextInputType.number
                                    : TextInputType.visiblePassword,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 22,
                                  letterSpacing: 8,
                                  color: MatrixPalette.parchment,
                                ),
                                inputFormatters: isNumericCode
                                    ? [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(12),
                                      ]
                                    : null,
                                onChanged: (_) {
                                  HapticFeedback.lightImpact();
                                  onActivity();
                                },
                                onSubmitted: (_) => onUnlock(),
                                decoration: InputDecoration(
                                  labelText: 'Bildschirmschoner-Passwort',
                                  labelStyle: const TextStyle(
                                    fontFamily: 'monospace',
                                    letterSpacing: 0,
                                    fontSize: 13,
                                    color: accentBright,
                                  ),
                                  errorText: error,
                                  errorStyle: const TextStyle(
                                    fontFamily: 'monospace',
                                    color: MysticPalette.crimsonRune,
                                  ),
                                  suffixIcon: const Icon(
                                    Icons.key_rounded,
                                    color: accentBright,
                                    size: 20,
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
                            key: const ValueKey('screen-saver-unlock-submit'),
                            onPressed: isVerifying ? null : onUnlock,
                            style: FilledButton.styleFrom(
                              backgroundColor: accentColor,
                              foregroundColor: const Color(0xFF1A0D00),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 4,
                            ),
                            child: isVerifying
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      valueColor:
                                          AlwaysStoppedAnimation<Color>(Colors.black),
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
    );
  }
}