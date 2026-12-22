import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../theme/mystic_theme.dart';

const Color _kAccent = Color(0xFFFF7A00);
const Color _kAccentBright = Color(0xFFFF9500);
const Color _kDanger = Color(0xFFE5484D);
const Color _kSuccess = Color(0xFF3DD68C);

// =====================================================================
// SETUP OVERLAY – Taschenrechner, 2 Schritte, maximal userfreundlich
// =====================================================================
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
  int _step = 0;
  String _firstCode = '';
  String? _calcError;

  TextEditingController get _activeController =>
      _step == 0 ? widget.passwordController : widget.confirmationController;

  void _onKey(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      _calcError = null;
      final c = _activeController;
      final text = c.text;

      switch (key) {
        case 'AC':
          c.clear();
          break;
        case '⌫':
          if (text.isNotEmpty) {
            c.text = text.substring(0, text.length - 1);
          }
          break;
        case '±':
          if (text.isNotEmpty && !text.startsWith('-')) {
            c.text = '-$text';
          } else if (text.startsWith('-')) {
            c.text = text.substring(1);
          }
          break;
        case '%':
          final v = double.tryParse(text);
          if (v != null) {
            c.text = _trim(v / 100);
          }
          break;
        case '=':
          _evaluate();
          break;
        case ',':
          if (!text.contains('.')) {
            c.text = text.isEmpty ? '0.' : '$text.';
          }
          break;
        case '+':
        case '-':
        case '×':
        case '÷':
          if (text.isEmpty && key != '-') return;
          if (text.isNotEmpty && '+-×÷'.contains(text[text.length - 1])) {
            c.text = text.substring(0, text.length - 1) + key;
          } else {
            c.text = '$text$key';
          }
          break;
        default:
          if (_digitCount(text) < 12) {
            c.text = '$text$key';
          }
      }

      widget.onChanged(_activeController.text);
    });
  }

  int _digitCount(String s) => s.replaceAll(RegExp(r'[^0-9]'), '').length;

  String _trim(double v) {
    final s = v.toStringAsFixed(6);
    return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  void _evaluate() {
    final expr = _activeController.text;
    if (expr.isEmpty) return;
    final result = _eval(expr);
    if (result == null) {
      setState(() => _calcError = 'Ausdruck nicht berechenbar');
      return;
    }
    final s = _trim(result);
    _activeController.text = s;
    widget.onChanged(s);
  }

  double? _eval(String raw) {
    final s = raw.replaceAll('×', '*').replaceAll('÷', '/').replaceAll(',', '.');
    final tokens = <String>[];
    final buf = StringBuffer();
    for (final ch in s.split('')) {
      if ('+-*/'.contains(ch)) {
        if (buf.isNotEmpty) {
          tokens.add(buf.toString());
          buf.clear();
        }
        tokens.add(ch);
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) tokens.add(buf.toString());
    if (tokens.isEmpty) return null;

    double? acc = double.tryParse(tokens[0]);
    if (acc == null) return null;
    int i = 1;
    while (i < tokens.length) {
      final op = tokens[i];
      if (i + 1 >= tokens.length) return null;
      final rhs = double.tryParse(tokens[i + 1]);
      if (rhs == null) return null;
      switch (op) {
        case '+':
          acc = acc! + rhs;
          break;
        case '-':
          acc = acc! - rhs;
          break;
        case '*':
          acc = acc! * rhs;
          break;
        case '/':
          if (rhs == 0) return null;
          acc = acc! / rhs;
          break;
        default:
          return null;
      }
      i += 2;
    }
    return acc;
  }

  bool get _step0Valid {
    final d = _digitCount(widget.passwordController.text);
    return d >= 6 && d <= 12;
  }

  bool get _step1Valid {
    final c = widget.confirmationController.text;
    return c.isNotEmpty && c == _firstCode;
  }

  bool get _canSave => _step == 1 && _step1Valid && !widget.isSaving;

  void _nextStep() {
    if (!_step0Valid) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _firstCode = widget.passwordController.text;
      widget.confirmationController.clear();
      _step = 1;
      _calcError = null;
    });
  }

  void _backStep() {
    HapticFeedback.selectionClick();
    setState(() {
      _step = 0;
      _calcError = null;
    });
  }

  void _save() {
    if (!_canSave) return;
    HapticFeedback.mediumImpact();
    widget.onSave();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: PopScope(
        canPop: !widget.isSaving,
        child: Material(
          color: MysticPalette.abyss,
          child: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 1.5,
                colors: [
                  _kAccent.withValues(alpha: 0.12),
                  MysticPalette.obsidian,
                  MysticPalette.abyss,
                ],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Header(
                          icon: Icons.calculate_rounded,
                          title: widget.isLoading
                              ? 'Sicherheitsdaten werden geladen'
                              : widget.hasLoadError
                                  ? 'Sicherer Zugriff nicht verfügbar'
                                  : _step == 0
                                      ? 'Code festlegen'
                                      : 'Code bestätigen',
                          subtitle: widget.isLoading
                              ? 'Der Real-Modus bleibt gesperrt, bis der sichere Speicher geprüft wurde.'
                              : widget.hasLoadError
                                  ? 'Der Real-Modus bleibt gesperrt, bis sichere Zugangsdaten geladen werden können.'
                                  : _step == 0
                                      ? 'Wähle einen 6- bis 12-stelligen Zahlencode. Nach ${widget.inactivityThresholdSecs}s Inaktivität wird er abgefragt.'
                                      : 'Gib denselben Code erneut ein, um Tippfehler auszuschließen.',
                        ),

                        if (!widget.isLoading && !widget.hasLoadError) ...[
                          const SizedBox(height: 12),
                          _StepIndicator(step: _step),
                          const SizedBox(height: 12),

                          _CalculatorDisplay(
                            controller: _activeController,
                            error: _calcError,
                            label: _step == 0 ? 'Neuer Code' : 'Bestätigung',
                            helper: _step == 0
                                ? _step0Hint()
                                : _step1Hint(),
                            helperOk: _step == 0 ? _step0Valid : _step1Valid,
                            obscure: true,
                          ),
                          const SizedBox(height: 12),

                          _CalculatorKeypad(
                            onKey: _onKey,
                            primaryLabel: _step == 0 ? 'Weiter' : 'Speichern',
                            primaryIcon: _step == 0
                                ? Icons.arrow_forward_rounded
                                : Icons.lock_rounded,
                            onPrimary: _step == 0
                                ? (_step0Valid ? _nextStep : null)
                                : (_canSave ? _save : null),
                            isBusy: widget.isSaving,
                          ),

                          if (_step == 1) ...[
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: _backStep,
                              icon: const Icon(Icons.arrow_back_rounded, size: 18),
                              label: const Text('Code ändern'),
                            ),
                          ],
                        ],

                        if (widget.error != null ||
                            widget.loadError != null) ...[
                          const SizedBox(height: 12),
                          _ErrorBox(
                            text: widget.hasLoadError
                                ? widget.loadError!
                                : widget.error!,
                          ),
                        ],

                        if (widget.isLoading) const _LoadingBox(),

                        if (widget.hasLoadError) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: widget.onRetry,
                              style: FilledButton.styleFrom(
                                backgroundColor: _kAccent,
                                foregroundColor: MysticPalette.obsidian,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Erneut versuchen'),
                            ),
                          ),
                        ],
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

  String _step0Hint() {
    final d = _digitCount(widget.passwordController.text);
    if (d == 0) return 'Mindestens 6 Ziffern';
    if (d < 6) return 'Noch ${6 - d} Ziffern';
    if (d > 12) return 'Zu lang';
    return 'Länge OK – weiter';
  }

  String _step1Hint() {
    final c = widget.confirmationController.text;
    if (c.isEmpty) return 'Code erneut eingeben';
    if (c == _firstCode) return 'Stimmt überein';
    return 'Stimmt nicht überein';
  }
}

// =====================================================================
// UNLOCK OVERLAY – Taschenrechner, automatische Erkennung
// =====================================================================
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

class _ScreenSaverUnlockOverlayState extends State<ScreenSaverUnlockOverlay>
    with SingleTickerProviderStateMixin {
  String? _calcError;
  late final AnimationController _shake;
  Timer? _autoUnlockDebounce;
  bool _autoUnlockTriggered = false;

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    widget.unlockController.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.unlockController.removeListener(_onControllerChanged);
    _autoUnlockDebounce?.cancel();
    _shake.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ScreenSaverUnlockOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.error != widget.error &&
        widget.error != null &&
        widget.error!.isNotEmpty) {
      _shake.forward(from: 0);
      _autoUnlockTriggered = false;
    }
  }

  int _digitCount(String s) => s.replaceAll(RegExp(r'[^0-9]'), '').length;

  void _onControllerChanged() {
    if (!mounted) return;
    final d = _digitCount(widget.unlockController.text);
    _autoUnlockDebounce?.cancel();

    if (widget.isVerifying) return;
    if (d < 6 || d > 12) {
      _autoUnlockTriggered = false;
      setState(() {});
      return;
    }

    setState(() {}); // UI aktualisieren

    _autoUnlockDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      if (_autoUnlockTriggered) return;
      if (widget.isVerifying) return;
      _autoUnlockTriggered = true;
      HapticFeedback.mediumImpact();
      widget.onUnlock();
    });
  }

  void _onKey(String key) {
    HapticFeedback.selectionClick();
    widget.onActivity();
    setState(() {
      _calcError = null;
      final c = widget.unlockController;
      final text = c.text;

      switch (key) {
        case 'AC':
          c.clear();
          break;
        case '⌫':
          if (text.isNotEmpty) c.text = text.substring(0, text.length - 1);
          break;
        case '±':
          if (text.isNotEmpty && !text.startsWith('-')) {
            c.text = '-$text';
          } else if (text.startsWith('-')) {
            c.text = text.substring(1);
          }
          break;
        case '%':
          final v = double.tryParse(text);
          if (v != null) c.text = _trim(v / 100);
          break;
        case '=':
          _evaluate();
          break;
        case ',':
          if (!text.contains('.')) {
            c.text = text.isEmpty ? '0.' : '$text.';
          }
          break;
        case '+':
        case '-':
        case '×':
        case '÷':
          if (text.isEmpty && key != '-') return;
          if (text.isNotEmpty && '+-×÷'.contains(text[text.length - 1])) {
            c.text = text.substring(0, text.length - 1) + key;
          } else {
            c.text = '$text$key';
          }
          break;
        default:
          if (_digitCount(text) < 12) c.text = '$text$key';
      }
    });
  }

  String _trim(double v) {
    final s = v.toStringAsFixed(6);
    return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  void _evaluate() {
    final expr = widget.unlockController.text;
    if (expr.isEmpty) return;
    final result = _eval(expr);
    if (result == null) {
      setState(() => _calcError = 'Ausdruck nicht berechenbar');
      return;
    }
    final s = _trim(result);
    widget.unlockController.text = s;
  }

  double? _eval(String raw) {
    final s = raw.replaceAll('×', '*').replaceAll('÷', '/').replaceAll(',', '.');
    final tokens = <String>[];
    final buf = StringBuffer();
    for (final ch in s.split('')) {
      if ('+-*/'.contains(ch)) {
        if (buf.isNotEmpty) {
          tokens.add(buf.toString());
          buf.clear();
        }
        tokens.add(ch);
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) tokens.add(buf.toString());
    if (tokens.isEmpty) return null;

    double? acc = double.tryParse(tokens[0]);
    if (acc == null) return null;
    int i = 1;
    while (i < tokens.length) {
      final op = tokens[i];
      if (i + 1 >= tokens.length) return null;
      final rhs = double.tryParse(tokens[i + 1]);
      if (rhs == null) return null;
      switch (op) {
        case '+':
          acc = acc! + rhs;
          break;
        case '-':
          acc = acc! - rhs;
          break;
        case '*':
          acc = acc! * rhs;
          break;
        case '/':
          if (rhs == 0) return null;
          acc = acc! / rhs;
          break;
        default:
          return null;
      }
      i += 2;
    }
    return acc;
  }

  @override
  Widget build(BuildContext context) {
    final digitCount = _digitCount(widget.unlockController.text);
    final isChecking = widget.isVerifying;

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
                  radius: 1.3,
                  colors: [
                    _kAccent.withValues(alpha: 0.1),
                    MysticPalette.obsidian,
                    MysticPalette.abyss,
                  ],
                ),
              ),
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: MysticPalette.obsidian,
                              border: Border.all(
                                color: _kAccent.withValues(alpha: 0.55),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: _kAccent.withValues(alpha: 0.22),
                                  blurRadius: 24,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Image.asset(
                                'assets/images/logo_neu.png',
                                width: 46,
                                height: 46,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.shield_moon_outlined,
                                  size: 38,
                                  color: _kAccentBright,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Rechnen leicht gemacht',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: MysticPalette.parchment,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Code eingeben – wird automatisch erkannt',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color:
                                  MysticPalette.parchment.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 12),

                          AnimatedBuilder(
                            animation: _shake,
                            builder: (context, child) {
                              final t = _shake.value;
                              final dx = math.sin(t * math.pi * 6) * (1 - t) * 10;
                              return Transform.translate(
                                offset: Offset(dx, 0),
                                child: child,
                              );
                            },
                            child: _CalculatorDisplay(
                              controller: widget.unlockController,
                              error: _calcError ?? widget.error,
                              label: 'Code',
                              helper: widget.error != null
                                  ? 'Falscher Code – erneut versuchen'
                                  : (isChecking
                                      ? 'Prüfe Code…'
                                      : (digitCount >= 6 && digitCount <= 12
                                          ? 'Code wird erkannt…'
                                          : 'Mindestens 6 Ziffern')),
                              helperOk: widget.error == null &&
                                  (digitCount >= 6 || isChecking),
                              obscure: true,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Kein „Entsperren"-Button mehr – nur Tastenfeld
                          _CalculatorKeypad(
                            onKey: _onKey,
                            isBusy: isChecking,
                          ),

                          if (isChecking) ...[
                            const SizedBox(height: 12),
                            const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  _kAccentBright,
                                ),
                              ),
                            ),
                          ],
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

// =====================================================================
// BAUSTEINE
// =====================================================================

class _Header extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _Header({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: MysticPalette.obsidian,
            border: Border.all(color: _kAccent.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: _kAccent.withValues(alpha: 0.18),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Icon(icon, size: 28, color: _kAccentBright),
        ),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: MysticPalette.parchment,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: MysticPalette.parchment.withValues(alpha: 0.68),
          ),
        ),
      ],
    );
  }
}

class _StepIndicator extends StatelessWidget {
  final int step;

  const _StepIndicator({required this.step});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _stepDot('1', 'Code', step == 0 || step > 0),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Container(
            width: 24,
            height: 2,
            color: step > 0
                ? _kAccent.withValues(alpha: 0.6)
                : MysticPalette.parchment.withValues(alpha: 0.2),
          ),
        ),
        _stepDot('2', 'Bestätigen', step == 1),
      ],
    );
  }

  Widget _stepDot(String num, String label, bool active) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active
                ? _kAccent.withValues(alpha: 0.2)
                : MysticPalette.obsidian,
            border: Border.all(
              color: active
                  ? _kAccent
                  : MysticPalette.parchment.withValues(alpha: 0.25),
            ),
          ),
          child: Text(
            num,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active
                  ? _kAccentBright
                  : MysticPalette.parchment.withValues(alpha: 0.5),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: active
                ? _kAccentBright
                : MysticPalette.parchment.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

class _CalculatorDisplay extends StatelessWidget {
  final TextEditingController controller;
  final String? error;
  final String label;
  final String helper;
  final bool helperOk;
  final bool obscure;

  const _CalculatorDisplay({
    required this.controller,
    this.error,
    required this.label,
    required this.helper,
    required this.helperOk,
    required this.obscure,
  });

  @override
  Widget build(BuildContext context) {
    final text = controller.text;
    final display = text.isEmpty
        ? '0'
        : (obscure ? '•' * math.min(text.length, 16) : text);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: MysticPalette.obsidian,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: error != null
              ? _kDanger.withValues(alpha: 0.55)
              : _kAccent.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                  color: MysticPalette.parchment.withValues(alpha: 0.55),
                ),
              ),
              Icon(
                error != null
                    ? Icons.error_outline_rounded
                    : (helperOk
                        ? Icons.check_circle_outline_rounded
                        : Icons.info_outline_rounded),
                size: 16,
                color: error != null
                    ? _kDanger
                    : (helperOk ? _kSuccess : _kAccentBright),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              display,
              maxLines: 1,
              style: TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: error != null ? _kDanger : MysticPalette.parchment,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            error ?? helper,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11,
              color: error != null
                  ? _kDanger
                  : (helperOk
                      ? _kSuccess
                      : MysticPalette.parchment.withValues(alpha: 0.55)),
            ),
          ),
        ],
      ),
    );
  }
}

class _CalculatorKeypad extends StatelessWidget {
  final void Function(String) onKey;
  final String primaryLabel;
  final IconData primaryIcon;
  final VoidCallback? onPrimary;
  final bool isBusy;

  const _CalculatorKeypad({
    required this.onKey,
    this.primaryLabel = '',
    this.primaryIcon = Icons.check_rounded,
    this.onPrimary,
    this.isBusy = false,
  });

  @override
  Widget build(BuildContext context) {
    const rows = <List<String>>[
      ['AC', '⌫', '%', '÷'],
      ['7', '8', '9', '×'],
      ['4', '5', '6', '-'],
      ['1', '2', '3', '+'],
      ['±', '0', ',', '='],
    ];

    return Column(
      children: [
        for (final row in rows) ...[
          Row(
            children: [
              for (final key in row) ...[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: _CalcKey(
                      label: key,
                      onTap: () => onKey(key),
                      isOperator: '+-×÷'.contains(key),
                      isAction:
                          key == 'AC' || key == '⌫' || key == '±' || key == '%',
                      isEquals: key == '=',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        // Optional: primärer Button (nur Setup)
        if (onPrimary != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: isBusy ? null : onPrimary,
              style: FilledButton.styleFrom(
                backgroundColor: _kAccent,
                foregroundColor: const Color(0xFF1A0D00),
                disabledBackgroundColor: _kAccent.withValues(alpha: 0.25),
                disabledForegroundColor:
                    const Color(0xFF1A0D00).withValues(alpha: 0.5),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: isBusy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.black),
                      ),
                    )
                  : Icon(primaryIcon, size: 20),
              label: Text(
                isBusy ? 'Prüfe…' : primaryLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CalcKey extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool isOperator;
  final bool isAction;
  final bool isEquals;

  const _CalcKey({
    required this.label,
    required this.onTap,
    this.isOperator = false,
    this.isAction = false,
    this.isEquals = false,
  });

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    if (isEquals) {
      bg = _kAccent.withValues(alpha: 0.9);
      fg = const Color(0xFF1A0D00);
    } else if (isOperator) {
      bg = _kAccent.withValues(alpha: 0.22);
      fg = _kAccentBright;
    } else if (isAction) {
      bg = MysticPalette.obsidian;
      fg = MysticPalette.parchment.withValues(alpha: 0.8);
    } else {
      bg = MysticPalette.obsidian;
      fg = MysticPalette.parchment;
    }

    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isOperator
                    ? _kAccent.withValues(alpha: 0.5)
                    : MysticPalette.parchment.withValues(alpha: 0.08),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: isAction ? 15 : 20,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  final String text;

  const _ErrorBox({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: MysticPalette.crimsonRune.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: MysticPalette.crimsonRune.withValues(alpha: 0.4),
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
              text,
              style: const TextStyle(
                fontSize: 12,
                color: MysticPalette.crimsonRune,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingBox extends StatelessWidget {
  const _LoadingBox();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Column(
        children: [
          CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(_kAccentBright),
          ),
          SizedBox(height: 12),
          Text(
            'Prüfe sicheren Speicher…',
            style: TextStyle(
              fontSize: 12,
              color: MysticPalette.parchment,
            ),
          ),
        ],
      ),
    );
  }
}