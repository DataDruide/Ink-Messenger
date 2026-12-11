import 'package:flutter/material.dart';

import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';
import 'setup_vault_screen.dart';

class OnboardingScreen extends StatefulWidget {
  final VaultController controller;
  final VoidCallback? onComplete;
  final VoidCallback? onSkip;

  const OnboardingScreen({
    super.key,
    required this.controller,
    this.onComplete,
    this.onSkip,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _currentStep = 0;

  static const List<_OnboardingStepData> _steps = [
    _OnboardingStepData(
      code: 'STEP 01/03',
      title: 'Dual-PIN & Crypto-Shredding',
      subtitle: 'Tarnung und kompromisslose Löschung unter Zwang',
      terminalLines: [
        '> REAL_PIN  -> öffnet geschützten Modus & Kontakte',
        '> FAKE_PIN  -> triggert sofortiges Crypto-Shredding',
        '> DECOY_UI  -> zeigt harmlose Tarnansicht ohne Spuren',
      ],
      icon: Icons.security,
    ),
    _OnboardingStepData(
      code: 'STEP 02/03',
      title: 'Ephemere Kanäle & Epochs',
      subtitle: 'Kurzlebige Verbindungen ohne dauerhaften Verlauf',
      terminalLines: [
        '> CHANNEL   -> temporäre Räume mit begrenzter TTL',
        '> EPOCH_ROT -> Schlüssel-/Epoch-Wechsel beim Senden',
        '> INVITE    -> ASCII/JSON-Einladungscode austauschen',
      ],
      icon: Icons.terminal,
    ),
    _OnboardingStepData(
      code: 'STEP 03/03',
      title: 'Vault jetzt initialisieren',
      subtitle: 'Zwei getrennte PINs (mind. 4 Zeichen) festlegen',
      terminalLines: [
        '> RULE_01   -> Real-PIN != Fake-PIN erzwingen',
        '> STORAGE   -> lokaler Vault-Init über Rust-Core',
        '> NEXT_ACT  -> direkt ins Vault-Setup wechseln',
      ],
      icon: Icons.key,
    ),
  ];

  Future<void> _goToSetup() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SetupVaultScreen(controller: widget.controller),
      ),
    );
    if (!mounted) return;
    if (created == true) {
      final onComplete = widget.onComplete;
      if (onComplete != null) {
        onComplete();
      } else {
        Navigator.of(context).pop(true);
      }
    }
  }

  void _skip() {
    final onSkip = widget.onSkip;
    if (onSkip != null) {
      onSkip();
    } else {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = _steps[_currentStep];
    final isLast = _currentStep == _steps.length - 1;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Onboarding'),
        actions: [
          TextButton(
            onPressed: _skip,
            child: const Text(
              'Überspringen',
              style: TextStyle(
                color: MysticPalette.mist,
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              MysticPalette.arcaneIndigo,
              MysticPalette.abyss,
            ],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Image.asset(
                      'assets/images/shadowspeak_logo.png',
                      key: const Key('onboarding-logo'),
                      width: 56,
                      height: 56,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ShadowSpeak',
                            style: TextStyle(
                              color: MysticPalette.parchment,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Privater Messenger',
                            style: TextStyle(
                              color: MysticPalette.mist,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: List.generate(_steps.length, (index) {
                    final active = index == _currentStep;
                    final done = index < _currentStep;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _currentStep = index),
                        child: Container(
                          margin: EdgeInsets.only(
                            right: index == _steps.length - 1 ? 0 : 8,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: active
                                ? MysticPalette.emberGold
                                    .withValues(alpha: 0.18)
                                : done
                                    ? MysticPalette.astralCyan
                                        .withValues(alpha: 0.12)
                                    : MysticPalette.obsidian,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: active
                                  ? MysticPalette.emberGold
                                  : done
                                      ? MysticPalette.astralCyan
                                          .withValues(alpha: 0.6)
                                      : MysticPalette.emberGold
                                          .withValues(alpha: 0.25),
                            ),
                          ),
                          child: Text(
                            '0${index + 1}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: active
                                  ? MysticPalette.emberGold
                                  : done
                                      ? MysticPalette.astralCyan
                                      : MysticPalette.mist,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: SingleChildScrollView(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  step.icon,
                                  color: MysticPalette.emberGold,
                                  size: 22,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  step.code,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: MysticPalette.astralCyan,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              step.title,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: MysticPalette.parchment,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              step.subtitle,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                color: MysticPalette.mist,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: MysticPalette.abyss,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: MysticPalette.emberGold
                                      .withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: step.terminalLines
                                    .map(
                                      (line) => Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 6),
                                        child: Text(
                                          line,
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 12,
                                            color: MysticPalette.emberGold,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (_currentStep > 0) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => setState(() => _currentStep -= 1),
                          child: const Text('Zurück'),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: isLast
                            ? _goToSetup
                            : () => setState(() => _currentStep += 1),
                        child: Text(isLast ? 'Vault einrichten' : 'Weiter'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OnboardingStepData {
  final String code;
  final String title;
  final String subtitle;
  final List<String> terminalLines;
  final IconData icon;

  const _OnboardingStepData({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.terminalLines,
    required this.icon,
  });
}
