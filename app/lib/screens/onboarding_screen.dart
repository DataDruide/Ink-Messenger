import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  static const Color _kAccentOrange = Color(0xFFFF7A00);
  static const Color _kAccentOrangeBright = Color(0xFFFF9500);
  static const Color _kAccentOrangeInk = Color(0xFF1A0D00);

  late final PageController _pageController;
  int _currentStep = 0;
  bool _previewPanicPin = false;

  static const List<_OnboardingStepData> _steps = [
    _OnboardingStepData(
      code: 'SCHRITT 1 VON 3',
      title: 'Dein privater Raum',
      subtitle: 'Sicher, ruhig und nur für dich',
      description:
          'ShadowSpeak ist dein sicherer Rückzugsort. Alles, was du hier schreibst, bleibt verschlüsselt und verschwindet von selbst.',
      trustBadge: 'Kein Konto · Keine Telefonnummer · 100 % lokal',
      icon: Icons.shield_moon_outlined,
      imageAsset: 'assets/images/onboarding_step_1_room.png',
    ),
    _OnboardingStepData(
      code: 'SCHRITT 2 VON 3',
      title: 'Zwei Codes für Sicherheit',
      subtitle: 'Ein echter Code und ein Notfall-Code',
      description:
          'Du legst zwei verschiedene PINs fest. Tippe unten auf beide Modi, um den Unterschied direkt zu sehen.',
      trustBadge: 'Unauffälliger Schutz unter Druck',
      icon: Icons.key_outlined,
      imageAsset: 'assets/images/onboarding_step_2_pins.png',
    ),
    _OnboardingStepData(
      code: 'SCHRITT 3 VON 3',
      title: 'Bereit zum Starten',
      subtitle: 'In 30 Sekunden einsatzbereit',
      description:
          'Wähle jetzt deine beiden Codes. Sie werden sicher auf deinem Gerät gespeichert und niemals irgendwohin gesendet.',
      trustBadge: 'Sofort startklar · Volle Kontrolle',
      icon: Icons.rocket_launch_outlined,
      imageAsset: 'assets/images/onboarding_step_3_launch.png',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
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
        ? _kAccentOrangeInk
        : theme.colorScheme.onPrimary;
  }

  Color _resolveOnSurface(ThemeData theme) {
    final onSurface = theme.colorScheme.onSurface;
    return onSurface == Colors.transparent
        ? MysticPalette.parchment
        : onSurface;
  }

  void _goToStep(int index) {
    if (index < 0 || index >= _steps.length || index == _currentStep) return;
    HapticFeedback.selectionClick();
    setState(() => _currentStep = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _goToSetup() async {
    HapticFeedback.mediumImpact();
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

  Widget _buildStepArtwork(BuildContext context, _OnboardingStepData step) {
    final theme = Theme.of(context);
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final monoStyle = theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontSize: 11,
          color: accentBright,
        ) ??
        TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          color: accentBright,
        );

    return Container(
      height: 156,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: MysticPalette.abyss,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accent.withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.14),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        step.imageAsset,
        key: ValueKey('onboarding-step-image-${step.code}'),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                step.icon,
                color: accentBright,
                size: 40,
              ),
              const SizedBox(height: 6),
              Text(
                step.subtitle,
                style: monoStyle,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDualPinPreview(BuildContext context) {
    final theme = Theme.of(context);
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final onSurface = _resolveOnSurface(theme);
    final previewStyle = theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontSize: 12,
          height: 1.4,
          color: onSurface,
        ) ??
        TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          height: 1.4,
          color: onSurface,
        );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MysticPalette.abyss,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accent.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _PinModeChip(
                  label: 'Echter Code',
                  icon: Icons.lock_open_rounded,
                  selected: !_previewPanicPin,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _previewPanicPin = false);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PinModeChip(
                  label: 'Notfall-Code',
                  icon: Icons.shield_outlined,
                  selected: _previewPanicPin,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _previewPanicPin = true);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Row(
              key: ValueKey(_previewPanicPin),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _previewPanicPin
                      ? Icons.visibility_off_outlined
                      : Icons.chat_bubble_outline_rounded,
                  color: accentBright,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _previewPanicPin
                        ? 'Notfall-Modus: Öffnet eine unauffällige Tarn-Ansicht und schützt deine echten Chats vor fremdem Zugriff.'
                        : 'Normaler Modus: Öffnet deinen echten, verschlüsselten Schatten-Raum mit allen Nachrichten.',
                    style: previewStyle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepCard(
    BuildContext context,
    _OnboardingStepData step,
    int index,
  ) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final onSurface = _resolveOnSurface(theme);
    final cardColor = theme.cardTheme.color ?? MysticPalette.slateNight;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 4),
      child: Card(
        color: cardColor,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: accent.withValues(alpha: 0.35),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      step.icon,
                      color: accentBright,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      step.code,
                      style: textTheme.labelMedium?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: accentBright,
                          ) ??
                          TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: accentBright,
                          ),
                    ),
                  ),
                  Text(
                    '${index + 1}/${_steps.length}',
                    style: textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: onSurface.withValues(alpha: 0.65),
                        ) ??
                        TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: onSurface.withValues(alpha: 0.65),
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildStepArtwork(context, step),
              const SizedBox(height: 16),
              Text(
                step.title,
                style: textTheme.headlineSmall?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: onSurface,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: onSurface,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                step.subtitle,
                style: textTheme.bodyMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accentBright,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accentBright,
                    ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: MysticPalette.abyss,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  step.description,
                  style: textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.5,
                        color: onSurface,
                      ) ??
                      TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.5,
                        color: onSurface,
                      ),
                ),
              ),
              if (index == 1) ...[
                const SizedBox(height: 12),
                _buildDualPinPreview(context),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 15,
                      color: accentBright,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        step.trustBadge,
                        style: textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentBright,
                            ) ??
                            TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentBright,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final onAccent = _resolveOnPrimary(theme);
    final onSurface = _resolveOnSurface(theme);
    final surface = theme.appBarTheme.backgroundColor ?? MysticPalette.obsidian;
    final cardColor = theme.cardTheme.color ?? MysticPalette.slateNight;

    final isLast = _currentStep == _steps.length - 1;
    final progress = (_currentStep + 1) / _steps.length;

    return Scaffold(
      backgroundColor: MysticPalette.abyss,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 72,
        backgroundColor: surface,
        title: Text(
          'Willkommen',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.headlineMedium?.copyWith(
                fontFamily: 'monospace',
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: onSurface,
                height: 1.1,
              ) ??
              TextStyle(
                fontFamily: 'monospace',
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: onSurface,
                height: 1.1,
              ),
        ),
        actions: [
          TextButton(
            onPressed: _skip,
            style: TextButton.styleFrom(
              foregroundColor: accentBright,
            ),
            child: Text(
              'Überspringen',
              style: textTheme.labelMedium?.copyWith(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: accentBright,
                  ) ??
                  TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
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
            ],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.65),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.16),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        'assets/images/logo_neu.png',
                        key: const Key('onboarding-logo'),
                        width: 52,
                        height: 52,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => SizedBox(
                          width: 52,
                          height: 52,
                          child: Icon(
                            Icons.shield_outlined,
                            color: accentBright,
                            size: 28,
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
                            'ShadowSpeak',
                            style: textTheme.titleLarge?.copyWith(
                                  fontFamily: 'monospace',
                                  color: onSurface,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ) ??
                                TextStyle(
                                  fontFamily: 'monospace',
                                  color: onSurface,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Dein privater Messenger',
                            style: textTheme.bodyMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  color: accentBright,
                                  fontSize: 13,
                                ) ??
                                TextStyle(
                                  fontFamily: 'monospace',
                                  color: accentBright,
                                  fontSize: 13,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: progress),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 4,
                      backgroundColor: cardColor,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        accentBright,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: List.generate(_steps.length, (index) {
                    final active = index == _currentStep;
                    final done = index < _currentStep;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => _goToStep(index),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: EdgeInsets.only(
                            right: index == _steps.length - 1 ? 0 : 8,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: active
                                ? accent.withValues(alpha: 0.24)
                                : done
                                    ? accent.withValues(alpha: 0.12)
                                    : cardColor,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: active
                                  ? accentBright
                                  : done
                                      ? accent.withValues(alpha: 0.65)
                                      : accent.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Text(
                            '0${index + 1}',
                            textAlign: TextAlign.center,
                            style: textTheme.labelMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: active
                                      ? accentBright
                                      : done
                                          ? accent
                                          : onSurface,
                                ) ??
                                TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: active
                                      ? accentBright
                                      : done
                                          ? accent
                                          : onSurface,
                                ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _steps.length,
                    onPageChanged: (index) {
                      HapticFeedback.selectionClick();
                      setState(() => _currentStep = index);
                    },
                    itemBuilder: (context, index) =>
                        _buildStepCard(context, _steps[index], index),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_currentStep > 0) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _goToStep(_currentStep - 1),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: accentBright,
                            side: BorderSide(
                              color: accent,
                              width: 1.4,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: Text(
                            'Zurück',
                            style: textTheme.labelLarge?.copyWith(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: accentBright,
                                ) ??
                                TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: accentBright,
                                ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: isLast
                            ? _goToSetup
                            : () => _goToStep(_currentStep + 1),
                        style: FilledButton.styleFrom(
                          backgroundColor: isLast ? accentBright : accent,
                          foregroundColor: onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          isLast ? 'Los geht\'s' : 'Weiter',
                          style: textTheme.labelLarge?.copyWith(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w800,
                                color: onAccent,
                              ) ??
                              TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w800,
                                color: onAccent,
                              ),
                        ),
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

class _PinModeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _PinModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.findAncestorStateOfType<_OnboardingScreenState>();
    final accent = state?._resolvePrimaryAccent(theme) ??
        _OnboardingScreenState._kAccentOrange;
    final accentBright = state?._resolveBrightAccent(theme) ??
        _OnboardingScreenState._kAccentOrangeBright;
    final ink = state?._resolveOnPrimary(theme) ??
        _OnboardingScreenState._kAccentOrangeInk;
    final surface = theme.cardTheme.color ?? MysticPalette.slateNight;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? accent : surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accentBright : accent.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? ink : accentBright,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? ink : accentBright,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? ink : accentBright,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingStepData {
  final String code;
  final String title;
  final String subtitle;
  final String description;
  final String trustBadge;
  final IconData icon;
  final String imageAsset;

  const _OnboardingStepData({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.trustBadge,
    required this.icon,
    required this.imageAsset,
  });
}
