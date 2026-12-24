import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:flutter/services.dart';

import '../services/vault_bridge.dart';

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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: const Color(0xFF12070A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: scheme.primary.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      color: scheme.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Schutz ist eingerichtet',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Dein lokaler Tresor ist aktiv. Merke dir beide PINs gut:',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DialogBullet(
                        color: scheme.primary,
                        text: 'Echte PIN: öffnet deinen geschützten Chat',
                      ),
                      const SizedBox(height: 8),
                      _DialogBullet(
                        color: scheme.primary,
                        text: 'Notfall-PIN: löscht Tresordaten & zeigt Notizen',
                      ),
                      const SizedBox(height: 8),
                      _DialogBullet(
                        color: scheme.primary,
                        text: 'Alles bleibt lokal auf diesem Gerät',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Weiter'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _savePins() async {
    if (_saving) return;

    final realPin = _realPinController.text.trim();
    final fakePin = _fakePinController.text.trim();

    if (realPin.length < 4 || fakePin.length < 4) {
      setState(() =>
          _errorText = 'Bitte beide PINs mit mindestens 4 Ziffern festlegen.');
      return;
    }
    if (realPin == fakePin) {
      setState(() => _errorText =
          'Echte PIN und Notfall-PIN müssen unterschiedlich sein.');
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final realLen = _realPinController.text.trim().length;
    final fakeLen = _fakePinController.text.trim().length;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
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
                          autocorrect: false,
                          enableSuggestions: false,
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
                          autocorrect: false,
                          enableSuggestions: false,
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
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.2),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    _setupStatusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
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
            'assets/images/logo_neu.png',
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

class _DialogBullet extends StatelessWidget {
  final Color color;
  final String text;

  const _DialogBullet({
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.9),
          height: 1.35,
        );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5, right: 8),
          child: Icon(Icons.circle, size: 6, color: color),
        ),
        Expanded(child: Text(text, style: textStyle)),
      ],
    );
  }
}
