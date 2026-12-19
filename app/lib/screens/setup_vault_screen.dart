import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vault_bridge.dart';

class SetupVaultScreen extends StatefulWidget {
  final VaultController controller;

  const SetupVaultScreen({super.key, required this.controller});

  @override
  State<SetupVaultScreen> createState() => _SetupVaultScreenState();
}

class _SetupVaultScreenState extends State<SetupVaultScreen> {
  static const Color _kActionYellow = Color(0xFFFFEE00);
  static const Color _kActionYellowInk = Color(0xFF1A1400);
  static const Color _kMatrixSurface = Color(0xFF0B1412);
  static const Color _kMatrixTerminalBg = Color(0xFF060B0A);
  static const Color _kMatrixCyan = Color(0xFF00F0FF);
  static const Color _kMatrixText = Color(0xFFE6F4F1);

  final TextEditingController _realPinController = TextEditingController();
  final TextEditingController _fakePinController = TextEditingController();
  final FocusNode _realPinFocus = FocusNode();
  final FocusNode _fakePinFocus = FocusNode();

  String? _errorText;
  bool _saving = false;
  bool _obscurePins = true;

  void _clearErrorOnInput() {
    if (_errorText != null) {
      setState(() => _errorText = null);
    }
  }

  @override
  void initState() {
    super.initState();
    _realPinController.addListener(_clearErrorOnInput);
    _fakePinController.addListener(_clearErrorOnInput);
  }

  Future<void> _showSetupCompletedDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: _kMatrixSurface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: _kMatrixCyan.withValues(alpha: 0.55),
              width: 1.2,
            ),
          ),
          title: const Row(
            children: [
              Icon(Icons.verified_user_outlined, color: _kActionYellow, size: 22),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Schutz ist eingerichtet',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: _kActionYellow,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Dein lokaler Tresor ist aktiv. Merke dir beide PINs gut:',
                style: TextStyle(
                  fontSize: 14,
                  color: _kMatrixText,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _kMatrixTerminalBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _kMatrixCyan.withValues(alpha: 0.3),
                  ),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '• Echte PIN: öffnet deinen geschützten Chat',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: _kMatrixCyan,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '• Notfall-PIN: löscht Tresordaten & zeigt Notizen',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: _kActionYellow,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '• Alles bleibt lokal auf diesem Gerät',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: _kMatrixText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: _kActionYellow,
                foregroundColor: _kActionYellowInk,
              ),
              child: const Text(
                'Weiter',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _savePins() async {
    if (_saving) return;

    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();

    if (realPin.length < 4 || fakePin.length < 4) {
      setState(() => _errorText =
          'Bitte beide PINs mit mindestens 4 Ziffern festlegen.');
      return;
    }
    if (realPin == fakePin) {
      setState(() => _errorText =
          'Echte PIN und Notfall-PIN müssen unterschiedlich sein.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final ok =
          await widget.controller.initVault(realPin: realPin, fakePin: fakePin);
      if (!mounted) return;

      if (ok) {
        await _showSetupCompletedDialog();
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _saving = false;
          _errorText = 'Tresor konnte nicht eingerichtet werden.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = 'Beim Einrichten ist ein Fehler aufgetreten.';
      });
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final realLen = _realPinController.text.trim().length;
    final fakeLen = _fakePinController.text.trim().length;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: const Text(
          'PINs festlegen',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        actions: [
          IconButton(
            tooltip: _obscurePins ? 'PINs anzeigen' : 'PINs verbergen',
            onPressed: _saving
                ? null
                : () => setState(() => _obscurePins = !_obscurePins),
            icon: Icon(
              _obscurePins
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints:
                    BoxConstraints(minHeight: constraints.maxHeight - 48),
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
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Mit deiner echten PIN öffnest du den geschützten Messenger. Mit der Notfall-PIN werden sensible Tresordaten sofort gelöscht und harmlose Notizen gezeigt.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          key: const ValueKey('real-pin-input'),
                          controller: _realPinController,
                          focusNode: _realPinFocus,
                          enabled: !_saving,
                          obscureText: _obscurePins,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.newPassword],
                          onSubmitted: (_) => _fakePinFocus.requestFocus(),
                          decoration: InputDecoration(
                            labelText: 'Echte PIN (Messenger)',
                            helperText: realLen > 0
                                ? 'Mindestens 4 Ziffern · aktuell $realLen'
                                : 'Mindestens 4 Ziffern für deinen täglichen Zugang',
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const ValueKey('fake-pin-input'),
                          controller: _fakePinController,
                          focusNode: _fakePinFocus,
                          enabled: !_saving,
                          obscureText: _obscurePins,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.newPassword],
                          onSubmitted: (_) => _savePins(),
                          decoration: InputDecoration(
                            labelText: 'Notfall-PIN (Schutz & Notizen)',
                            helperText: fakeLen > 0
                                ? 'Anders als echte PIN · aktuell $fakeLen Ziffern'
                                : 'Muss sich von der echten PIN unterscheiden',
                          ),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.error
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: theme.colorScheme.error
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              _errorText!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _saving ? null : _savePins,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.2),
                            )
                          : const Text('Tresor einrichten'),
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

class _ShadowSpeakLogo extends StatelessWidget {
  const _ShadowSpeakLogo();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: scheme.primary.withValues(alpha: 0.65),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.2),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            'assets/images/shadowspeak_logo.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Icon(
              Icons.shield_moon_outlined,
              size: 36,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'INK',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                letterSpacing: 3.2,
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}