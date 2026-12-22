import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';

class VaultMigrationScreen extends StatefulWidget {
  final VaultController controller;
  final VoidCallback onMigrated;

  const VaultMigrationScreen({
    super.key,
    required this.controller,
    required this.onMigrated,
  });

  @override
  State<VaultMigrationScreen> createState() => _VaultMigrationScreenState();
}

class _VaultMigrationScreenState extends State<VaultMigrationScreen> {
  final _realPinController = TextEditingController();
  final _fakePinController = TextEditingController();
  final _realFocus = FocusNode();
  final _fakeFocus = FocusNode();

  bool _busy = false;
  bool _obscure = true;
  String? _error;

  Future<void> _migrate() async {
    if (_busy) return;

    final realPin = _realPinController.text;
    final fakePin = _fakePinController.text;

    if (realPin.length < 4 || fakePin.length < 4) {
      setState(() => _error = 'Bitte beide bisherigen PINs eingeben.');
      return;
    }
    if (realPin == fakePin) {
      setState(() => _error = 'Die beiden PINs müssen unterschiedlich sein.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final migrated = await widget.controller.migrateVault(
        realPin: realPin,
        fakePin: fakePin,
      );

      if (!mounted) return;

      if (migrated) {
        _realPinController.clear();
        _fakePinController.clear();
        widget.onMigrated();
      } else {
        setState(() {
          _busy = false;
          _error =
              'Migration fehlgeschlagen. Bitte prüfe beide bisherigen PINs. '
              'Deine bisherigen Tresordateien wurden bei einem fehlgeschlagenen '
              'Migrationsversuch nicht absichtlich entfernt.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Die Migration konnte nicht durchgeführt werden.';
      });
    }
  }

  @override
  void dispose() {
    _realPinController.dispose();
    _fakePinController.dispose();
    _realFocus.dispose();
    _fakeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: MysticPalette.abyss,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Tresor aktualisieren'),
        actions: [
          IconButton(
            tooltip: _obscure ? 'PINs anzeigen' : 'PINs verbergen',
            onPressed:
                _busy ? null : () => setState(() => _obscure = !_obscure),
            icon: Icon(
              _obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.security_rounded,
                    size: 58,
                    color: Color(0xFFFF7A00),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'Ein Tresor-Update ist erforderlich',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: MysticPalette.parchment,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Dein vorhandener Tresor verwendet noch das ältere '
                    'Speicherformat. Gib beide bisherigen PINs ein, um ihn '
                    'in das neue Format zu migrieren. Deine verschlüsselten '
                    'Daten werden dabei geprüft.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: MysticPalette.parchment.withValues(alpha: 0.8),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _realPinController,
                    focusNode: _realFocus,
                    enabled: !_busy,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) => _fakeFocus.requestFocus(),
                    decoration: const InputDecoration(
                      labelText: 'Bisherige echte PIN',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _fakePinController,
                    focusNode: _fakeFocus,
                    enabled: !_busy,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _migrate(),
                    decoration: const InputDecoration(
                      labelText: 'Bisherige Notfall-PIN',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _busy ? null : _migrate,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upgrade_rounded),
                    label: Text(
                      _busy ? 'Tresor wird aktualisiert …' : 'Jetzt migrieren',
                    ),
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
