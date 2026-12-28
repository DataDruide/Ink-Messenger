import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';
import 'setup_vault_screen.dart';

/// Onboarding-Flow für Epoka.
///
/// - 3 Schritte, swipebar (PageView) + tappbare Step-Indikatoren
/// - Step 2 enthält eine interaktive Vorschau (Echter Code vs. Notfall-Code)
/// - iOS-konform: SafeArea, 44pt-Touch-Targets, Cupertino-Haptik,
///   Reduced-Motion-Support, Dynamic-Type ohne Clamping, VoiceOver-Semantik
/// - Robuste Fehlerbehandlung für Asset-Loading und Navigation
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

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  // --- Design-Tokens -------------------------------------------------------
  static const Color _kAccentOrange = Color(0xFFFF7A00);
  static const Color _kAccentOrangeBright = Color(0xFFFF9500);
  static const Color _kAccentOrangeInk = Color(0xFF1A0D00);

  static const Duration _kPageAnim = Duration(milliseconds: 280);
  static const Duration _kSwitchAnim = Duration(milliseconds: 220);

  // --- State ---------------------------------------------------------------
  late final PageController _pageController;
  int _currentStep = 0;
  bool _previewPanicPin = false;

  /// Verhindert doppeltes Auslösen von „Los geht's“ / „Überspringen“.
  bool _isNavigating = false;

  /// Trackt, ob der Nutzer Reduced Motion aktiviert hat (iOS A11y).
  bool _reduceMotion = false;


static const List<_OnboardingStepData> _steps = [
  _OnboardingStepData(
    code: 'SCHRITT 1 VON 3',
    title: 'Deine Daten. Deine Kontrolle.',
    subtitle: 'Vier Wege für dezentrale Speicherung',
    description:
        'Epoka setzt auf dezentrale Speicherung statt auf eine zentrale '
        'Cloud. Deine Daten bleiben verschlüsselt und werden nicht einfach '
        'auf einem einzigen zentralen Server gesammelt. So behältst du '
        'mehr Kontrolle darüber, wo deine Daten liegen.',
    trustBadge: 'Dezentral gedacht · Verschlüsselt gespeichert',
    icon: Icons.shield_moon_outlined,
    imageAsset: 'assets/images/onboarding_step_1_room.png',
    semanticLabel:
        'Vier dezentrale Möglichkeiten zur Speicherung von Daten.',
  ),
  _OnboardingStepData(
    code: 'SCHRITT 2 VON 3',
    title: 'Nur dein Gerät. Nur dein Zugang.',
    subtitle: 'Sicherheit durch persönliche Gerätebindung',
    description:
        'Epoka ist an dein Gerät und deinen persönlichen Tresor gebunden. '
        'Du richtest ihn mit deinem Namen und Passwort ein. Nur mit den '
        'passenden Zugangsdaten auf dem eingerichteten Gerät erhältst du '
        'Zugriff. Wir setzen auf einen geschützten Zugang statt auf Gesichts- '
        'oder Augenerkennung.',
    trustBadge: 'Gerätegebunden · Persönlicher Zugang',
    icon: Icons.fingerprint,
    imageAsset: 'assets/images/onboarding_step_2_pins.png',
    semanticLabel:
        'Ein Fingerabdruck als Symbol für den persönlichen und '
        'gerätegebundenen Zugang.',
  ),
  _OnboardingStepData(
    code: 'SCHRITT 3 VON 3',
    title: 'Eine neue Generation des Messagings.',
    subtitle: 'Verschlüsselte Nachrichten. Sicherer Verbindungsaufbau.',
    description:
        'Epoka schützt deine Nachrichten mit moderner Verschlüsselung. '
        'Bevor zwei Geräte miteinander kommunizieren, wird über einen '
        'sicheren Handshake eine geschützte Verbindung aufgebaut. Dabei '
        'setzen wir auch auf quantenresistente Verschlüsselungsverfahren. '
        'So richten wir Epoka schon heute auf die Sicherheitsanforderungen '
        'von morgen aus.',
    trustBadge: 'Sicherer Handshake · Quantenresistente Kryptografie',
    icon: Icons.chat_bubble_outline_rounded,
    imageAsset: 'assets/images/onboarding_step_3_launch.png',
    semanticLabel:
        'Eine Chatblase als Symbol für verschlüsselte Kommunikation '
        'und einen sicheren Verbindungsaufbau.',
  ),
];


  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context);
    _reduceMotion = disableAnimations ?? false;
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  // --- Theme-Helfer --------------------------------------------------------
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

  void _hapticSelection() {
    if (_reduceMotion) return;
    HapticFeedback.selectionClick();
  }

  void _hapticMedium() {
    if (_reduceMotion) return;
    HapticFeedback.mediumImpact();
  }

  // --- Navigation ----------------------------------------------------------
  void _goToStep(int index) {
    if (index < 0 || index >= _steps.length || index == _currentStep) return;
    if (_isNavigating) return;
    _hapticSelection();
    setState(() => _currentStep = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: _reduceMotion ? Duration.zero : _kPageAnim,
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _goToSetup() async {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);
    _hapticMedium();

    try {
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
    } catch (error, stackTrace) {
      debugPrint('Onboarding: Setup-Navigation fehlgeschlagen – $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      _showErrorSnackBar(
        'Setup konnte nicht geöffnet werden. Bitte versuche es erneut.',
      );
    } finally {
      if (mounted) {
        setState(() => _isNavigating = false);
      }
    }
  }

  void _skip() {
    if (_isNavigating) return;
    final onSkip = widget.onSkip;
    if (onSkip != null) {
      onSkip();
    } else {
      Navigator.of(context).pop(false);
    }
  }

  void _showErrorSnackBar(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(fontFamily: 'monospace'),
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'OK',
            onPressed: messenger.hideCurrentSnackBar,
          ),
        ),
      );
  }

  // --- Artwork (neu gerahmt) ----------------------------------------------
  Widget _buildStepArtwork(BuildContext context, _OnboardingStepData step) {
    final theme = Theme.of(context);
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final monoStyle = theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontSize: 13,
          color: accentBright,
        ) ??
        TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
          color: accentBright,
        );

    return Semantics(
      image: true,
      label: step.semanticLabel,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: 0.55),
                accent.withValues(alpha: 0.12),
                accentBright.withValues(alpha: 0.45),
              ],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(1.2),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: ColoredBox(
                color: MysticPalette.abyss,
                child: Image.asset(
                  step.imageAsset,
                  key: ValueKey('onboarding-step-image-${step.code}'),
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  excludeFromSemantics: true,
                  cacheWidth:
                      (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0) > 2
                          ? 900
                          : null,
                  frameBuilder: (context, child, frame, wasSyncLoaded) {
                    if (wasSyncLoaded || frame != null) return child;
                    return const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  },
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
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            step.subtitle,
                            textAlign: TextAlign.center,
                            style: monoStyle,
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

  // --- Dual-PIN-Vorschau (Step 2) -----------------------------------------
  Widget _buildDualPinPreview(BuildContext context) {
    final theme = Theme.of(context);
    final accent = _resolvePrimaryAccent(theme);
    final accentBright = _resolveBrightAccent(theme);
    final onSurface = _resolveOnSurface(theme);
    final previewStyle = theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontSize: 13,
          height: 1.4,
          color: onSurface,
        ) ??
        TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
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
                    _hapticSelection();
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
                    _hapticSelection();
                    setState(() => _previewPanicPin = true);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: _reduceMotion ? Duration.zero : _kSwitchAnim,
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
                        ? 'Notfall-Modus: Öffnet eine unauffällige Tarn-Ansicht '
                            'und schützt deine echten Chats vor fremdem Zugriff.'
                        : 'Normaler Modus: Öffnet deinen echten, verschlüsselten '
                            'Schatten-Raum mit allen Nachrichten.',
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

  // --- Step Card -----------------------------------------------------------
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
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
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
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: accentBright,
                          ) ??
                          TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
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
                          fontSize: 12,
                          color: onSurface.withValues(alpha: 0.65),
                        ) ??
                        TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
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
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: onSurface,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: onSurface,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                step.subtitle,
                style: textTheme.bodyMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: accentBright,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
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
                        fontSize: 15,
                        height: 1.5,
                        color: onSurface,
                      ) ??
                      TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 15,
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
                  vertical: 8,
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
                      size: 16,
                      color: accentBright,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        step.trustBadge,
                        style: textTheme.bodySmall?.copyWith(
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

  // --- Build ---------------------------------------------------------------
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
        toolbarHeight: 56,
        backgroundColor: surface,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        // Kein title – der Header darunter trägt „Epoka“.
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Tooltip(
              message: 'Onboarding überspringen',
              child: TextButton(
                onPressed: _isNavigating ? null : _skip,
                style: TextButton.styleFrom(
                  foregroundColor: accentBright,
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(
                  'Überspringen',
                  style: textTheme.labelMedium?.copyWith(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: accentBright,
                      ) ??
                      TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: accentBright,
                      ),
                ),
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
          minimum: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context, onSurface, accentBright, accent),
                const SizedBox(height: 14),
                Semantics(
                  label:
                      'Schritt ${_currentStep + 1} von ${_steps.length}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: progress),
                      duration:
                          _reduceMotion ? Duration.zero : _kSwitchAnim,
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) {
                        final safeValue = value.isFinite
                            ? value.clamp(0.0, 1.0)
                            : 0.0;
                        return LinearProgressIndicator(
                          value: safeValue,
                          minHeight: 4,
                          backgroundColor: cardColor,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            accentBright,
                          ),
                          semanticsLabel: 'Fortschritt',
                          // Reine Zahl, KEIN '%' – sonst crasht
                          // SemanticsNode._addToUpdate.
                          semanticsValue: '${(safeValue * 100).round()}',
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _buildStepIndicators(
                  context,
                  onSurface,
                  accent,
                  accentBright,
                  cardColor,
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _steps.length,
                    onPageChanged: (index) {
                      _hapticSelection();
                      setState(() => _currentStep = index);
                    },
                    itemBuilder: (context, index) =>
                        _buildStepCard(context, _steps[index], index),
                  ),
                ),
                const SizedBox(height: 12),
                _buildBottomActions(
                  context,
                  isLast: isLast,
                  accent: accent,
                  accentBright: accentBright,
                  onAccent: onAccent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    Color onSurface,
    Color accentBright,
    Color accent,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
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
            semanticLabel: 'Epoka Logo',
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
                'Epoka',
                style: textTheme.titleLarge?.copyWith(
                      fontFamily: 'monospace',
                      color: onSurface,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      color: onSurface,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                'Dein privater Messenger',
                style: textTheme.bodyMedium?.copyWith(
                      fontFamily: 'monospace',
                      color: accentBright,
                      fontSize: 15,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      color: accentBright,
                      fontSize: 15,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStepIndicators(
    BuildContext context,
    Color onSurface,
    Color accent,
    Color accentBright,
    Color cardColor,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: List.generate(_steps.length, (index) {
        final active = index == _currentStep;
        final done = index < _currentStep;
        return Expanded(
          child: MergeSemantics(
            child: Semantics(
              button: true,
              selected: active,
              label: 'Schritt ${index + 1} von ${_steps.length}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _goToStep(index),
                child: AnimatedContainer(
                  duration: _reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 44),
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
                          fontSize: 15,
                          color: active
                              ? accentBright
                              : done
                                  ? accent
                                  : onSurface,
                        ) ??
                        TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: active
                              ? accentBright
                              : done
                                  ? accent
                                  : onSurface,
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildBottomActions(
    BuildContext context, {
    required bool isLast,
    required Color accent,
    required Color accentBright,
    required Color onAccent,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        if (_currentStep > 0) ...[
          Expanded(
            child: OutlinedButton(
              onPressed: _isNavigating
                  ? null
                  : () => _goToStep(_currentStep - 1),
              style: OutlinedButton.styleFrom(
                foregroundColor: accentBright,
                side: BorderSide(
                  color: accent,
                  width: 1.4,
                ),
                minimumSize: const Size(44, 52),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                'Zurück',
                style: textTheme.labelLarge?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: accentBright,
                    ) ??
                    TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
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
            onPressed: _isNavigating
                ? null
                : isLast
                    ? _goToSetup
                    : () => _goToStep(_currentStep + 1),
            style: FilledButton.styleFrom(
              backgroundColor: isLast ? accentBright : accent,
              foregroundColor: onAccent,
              minimumSize: const Size(44, 52),
              padding: const EdgeInsets.symmetric(vertical: 14),
              disabledBackgroundColor: accent.withValues(alpha: 0.4),
              disabledForegroundColor: onAccent.withValues(alpha: 0.6),
            ),
            child: _isNavigating
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(onAccent),
                    ),
                  )
                : Text(
                    isLast ? 'Los geht\'s' : 'Weiter',
                    style: textTheme.labelLarge?.copyWith(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: onAccent,
                        ) ??
                        TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: onAccent,
                        ),
                  ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// PIN-Mode-Chip
// ---------------------------------------------------------------------------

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
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            constraints: const BoxConstraints(minHeight: 44),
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
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected ? ink : accentBright,
                        ) ??
                        TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected ? ink : accentBright,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Step-Datenmodell
// ---------------------------------------------------------------------------

class _OnboardingStepData {
  final String code;
  final String title;
  final String subtitle;
  final String description;
  final String trustBadge;
  final IconData icon;
  final String imageAsset;
  final String semanticLabel;

  const _OnboardingStepData({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.trustBadge,
    required this.icon,
    required this.imageAsset,
    required this.semanticLabel,
  });
}
