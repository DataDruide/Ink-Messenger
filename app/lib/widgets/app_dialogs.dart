import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/mystic_theme.dart';

const Color _accentOrange = Color(0xFFFF7A00);

enum AppDialogTone { info, success, warning, error }

class AppDialogs {
  const AppDialogs._();

  static const Color _accentOrange = Color(0xFFFF7A00);
  static const Color _accentOrangeBright = Color(0xFFFF9500);
  static const Color _onAccentDark = Color(0xFF1A0D00);
  static const String _logoAsset = 'assets/images/logo_neu.png';

  // -----------------------------------------------------------------
  // showMessage
  // -----------------------------------------------------------------
  static Future<void> showMessage(
    BuildContext context, {
    required String title,
    required String message,
    AppDialogTone tone = AppDialogTone.info,
    String actionLabel = 'OK',
    String? details,
    bool barrierDismissible = true,
    bool useRootNavigator = false,
    VoidCallback? onAction,
  }) async {
    if (!context.mounted) return;

    final theme = Theme.of(context);
    final accent = _resolveToneColor(theme, tone);
    final icon = _iconFor(tone);
    final buttonStyle = _primaryActionStyle(theme, tone, destructive: false);

    await showDialog<void>(
      context: context,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      builder: (dialogContext) => _BaseDialog(
        icon: icon,
        iconColor: accent,
        title: title,
        message: message,
        details: details,
        actions: [
          FilledButton(
            style: buttonStyle,
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(dialogContext).pop();
              onAction?.call();
            },
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // confirm
  // -----------------------------------------------------------------
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Bestätigen',
    String cancelLabel = 'Abbrechen',
    bool destructive = false,
    AppDialogTone? tone,
    String? details,
    bool barrierDismissible = false,
    bool useRootNavigator = false,
  }) async {
    if (!context.mounted) return false;

    final theme = Theme.of(context);
    final effectiveTone =
        tone ?? (destructive ? AppDialogTone.error : AppDialogTone.warning);
    final accent = _resolveToneColor(theme, effectiveTone);
    final icon =
        destructive ? Icons.warning_amber_rounded : _iconFor(effectiveTone);

    final confirmStyle = _primaryActionStyle(
      theme,
      effectiveTone,
      destructive: destructive,
    );
    final cancelStyle = _cancelActionStyle(theme);

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      builder: (dialogContext) => _BaseDialog(
        icon: icon,
        iconColor: accent,
        title: title,
        message: message,
        details: details,
        actions: [
          TextButton(
            style: cancelStyle,
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(dialogContext).pop(false);
            },
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: confirmStyle,
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.of(dialogContext).pop(true);
            },
            child: Text(confirmLabel),
          ),
        ],
      ),
    );

    return confirmed ?? false;
  }

  // -----------------------------------------------------------------
  // promptText
  // -----------------------------------------------------------------
  static Future<String?> promptText(
    BuildContext context, {
    required String title,
    String? message,
    required String labelText,
    String? hintText,
    String initialValue = '',
    String confirmLabel = 'Bestätigen',
    String cancelLabel = 'Abbrechen',
    AppDialogTone tone = AppDialogTone.info,
    bool obscureText = false,
    bool autofocus = true,
    int maxLines = 1,
    int? maxLength,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String value)? validator,
    bool barrierDismissible = false,
    bool useRootNavigator = false,
  }) async {
    if (!context.mounted) return null;

    final theme = Theme.of(context);
    final accent = _resolveToneColor(theme, tone);
    final icon = _iconFor(tone);
    final controller = TextEditingController(text: initialValue);
    String? validationError;

    final confirmStyle = _primaryActionStyle(theme, tone, destructive: false);
    final cancelStyle = _cancelActionStyle(theme);
    final baseDecoration = theme.inputDecorationTheme;

    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: barrierDismissible,
        useRootNavigator: useRootNavigator,
        builder: (dialogContext) => StatefulBuilder(
          builder: (ctx, setLocalState) {
            final liveTheme = Theme.of(ctx);
            final bodyStyle = liveTheme.textTheme.bodyMedium?.copyWith(
                  color: MysticPalette.parchment.withValues(alpha: 0.85),
                  fontSize: 14,
                  height: 1.35,
                ) ??
                TextStyle(
                  color: MysticPalette.parchment.withValues(alpha: 0.85),
                  fontSize: 14,
                  height: 1.35,
                );

            void submit() {
              final raw = controller.text;
              final error = validator?.call(raw);
              if (error != null) {
                HapticFeedback.vibrate();
                setLocalState(() => validationError = error);
                return;
              }
              HapticFeedback.lightImpact();
              Navigator.of(dialogContext).pop(raw.trim());
            }

            return _DialogShell(
              icon: icon,
              iconColor: accent,
              title: title,
              actions: [
                TextButton(
                  style: cancelStyle,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(dialogContext).pop();
                  },
                  child: Text(cancelLabel),
                ),
                FilledButton(
                  style: confirmStyle,
                  onPressed: submit,
                  child: Text(confirmLabel),
                ),
              ],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (message != null && message.isNotEmpty) ...[
                    Text(message, style: bodyStyle),
                    const SizedBox(height: 14),
                  ],
                  TextField(
                    controller: controller,
                    autofocus: autofocus,
                    obscureText: obscureText,
                    maxLines: obscureText ? 1 : maxLines,
                    maxLength: maxLength,
                    keyboardType: keyboardType,
                    inputFormatters: inputFormatters,
                    cursorColor: _resolvePrimaryAccent(liveTheme),
                    style: liveTheme.textTheme.bodyMedium?.copyWith(
                      color: MysticPalette.parchment,
                    ),
                    onChanged: (_) {
                      if (validationError != null) {
                        setLocalState(() => validationError = null);
                      }
                    },
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      labelText: labelText,
                      hintText: hintText,
                      errorText: validationError,
                      counterText: maxLength != null ? null : '',
                      filled: baseDecoration.filled,
                      fillColor: baseDecoration.fillColor ??
                          MysticPalette.slateNight.withValues(alpha: 0.72),
                      border: baseDecoration.border,
                      enabledBorder: baseDecoration.enabledBorder,
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: _resolveBrightAccent(liveTheme),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  // -----------------------------------------------------------------
  // showSnackBar
  // -----------------------------------------------------------------
  static void showSnackBar(
    BuildContext context, {
    required String message,
    AppDialogTone tone = AppDialogTone.info,
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    final theme = Theme.of(context);
    final accent = _resolveToneColor(theme, tone);
    final surface = _resolveSurface(theme);
    final onSurface = _resolveOnSurface(theme);
    final actionColor = _resolveBrightAccent(theme);

    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          duration: duration,
          behavior: SnackBarBehavior.floating,
          backgroundColor: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: accent.withValues(alpha: 0.35),
            ),
          ),
          elevation: 8,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          content: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: 0.15),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.4),
                  ),
                ),
                child: Icon(_iconFor(tone), size: 16, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                        color: onSurface,
                        fontWeight: FontWeight.w600,
                      ) ??
                      TextStyle(
                        color: onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          action: actionLabel != null && onAction != null
              ? SnackBarAction(
                  label: actionLabel,
                  textColor: actionColor,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onAction();
                  },
                )
              : null,
        ),
      );
  }

  // -----------------------------------------------------------------
  // Helfer
  // -----------------------------------------------------------------
  static IconData _iconFor(AppDialogTone tone) => switch (tone) {
        AppDialogTone.info => Icons.info_outline_rounded,
        AppDialogTone.success => Icons.check_circle_outline_rounded,
        AppDialogTone.warning => Icons.warning_amber_rounded,
        AppDialogTone.error => Icons.error_outline_rounded,
      };

  static Color _resolvePrimaryAccent(ThemeData theme) {
    final primary = theme.colorScheme.primary;
    return primary == Colors.transparent ? _accentOrange : primary;
  }

  static Color _resolveBrightAccent(ThemeData theme) {
    final primary = _resolvePrimaryAccent(theme);
    return primary == _accentOrange ? _accentOrangeBright : primary;
  }

  static Color _resolveSurface(ThemeData theme) {
    final dialogBg = theme.dialogTheme.backgroundColor;
    if (dialogBg != null && dialogBg != Colors.transparent) {
      return dialogBg;
    }
    return MysticPalette.obsidian;
  }

  static Color _resolveOnSurface(ThemeData theme) {
    final onSurface = theme.colorScheme.onSurface;
    return onSurface == Colors.transparent ? MysticPalette.parchment : onSurface;
  }

  static ButtonStyle _primaryActionStyle(
    ThemeData theme,
    AppDialogTone tone, {
    required bool destructive,
  }) {
    final useError = destructive || tone == AppDialogTone.error;
    final primary = _resolvePrimaryAccent(theme);
    final onPrimary = primary == _accentOrange
        ? _onAccentDark
        : theme.colorScheme.onPrimary;

    return FilledButton.styleFrom(
      backgroundColor: useError ? theme.colorScheme.error : primary,
      foregroundColor: useError ? theme.colorScheme.onError : onPrimary,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    );
  }

  static ButtonStyle _cancelActionStyle(ThemeData theme) {
    return TextButton.styleFrom(
      foregroundColor: _resolveOnSurface(theme).withValues(alpha: 0.8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    );
  }

  static Color _resolveToneColor(ThemeData theme, AppDialogTone tone) =>
      switch (tone) {
        AppDialogTone.info => _resolveBrightAccent(theme),
        AppDialogTone.success => MysticPalette.astralCyan,
        AppDialogTone.warning => MysticPalette.emberGold,
        AppDialogTone.error => theme.colorScheme.error,
      };
}

// =====================================================================
// DIALOG-SHELL – gemeinsame Optik mit Logo, Schatten, Animation
// =====================================================================
class _DialogShell extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final Widget child;
  final List<Widget> actions;

  const _DialogShell({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.child,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = AppDialogs._resolveSurface(theme);
    final onSurface = AppDialogs._resolveOnSurface(theme);
    final titleStyle = theme.textTheme.titleLarge?.copyWith(
          color: onSurface,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ) ??
        TextStyle(
          color: onSurface,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) {
          return Opacity(
            opacity: t,
            child: Transform.scale(
              scale: 0.96 + 0.04 * t,
              child: child,
            ),
          );
        },
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: iconColor.withValues(alpha: 0.35),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: MysticPalette.abyss.withValues(alpha: 0.65),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: iconColor.withValues(alpha: 0.10),
                blurRadius: 20,
                spreadRadius: 0.5,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header mit Logo
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Row(
                  children: [
                    _DialogLogo(icon: icon, color: iconColor),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(title, style: titleStyle),
                    ),
                  ],
                ),
              ),
              // Inhalt
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: child,
                ),
              ),
              // Aktionen
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// LOGO im Dialog – Bild mit Fallback auf Icon
// =====================================================================
class _DialogLogo extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _DialogLogo({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: MysticPalette.abyss,
        border: Border.all(
          color: color.withValues(alpha: 0.55),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.18),
            blurRadius: 10,
            spreadRadius: 0.5,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: ClipOval(
        child: Image.asset(
          AppDialogs._logoAsset,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(
            icon,
            size: 20,
            color: color,
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// _BaseDialog – für showMessage / confirm
// =====================================================================
class _BaseDialog extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final String? details;
  final List<Widget> actions;

  const _BaseDialog({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    required this.actions,
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = AppDialogs._resolveOnSurface(theme);
    final accent = AppDialogs._resolvePrimaryAccent(theme);
    final messageStyle = theme.textTheme.bodyMedium?.copyWith(
          color: onSurface.withValues(alpha: 0.85),
          fontSize: 14,
          height: 1.35,
        ) ??
        TextStyle(
          color: onSurface.withValues(alpha: 0.85),
          fontSize: 14,
          height: 1.35,
        );
    final detailStyle = theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontSize: 12,
          color: onSurface,
        ) ??
        TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          color: onSurface,
        );

    return _DialogShell(
      icon: icon,
      iconColor: iconColor,
      title: title,
      actions: actions,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: messageStyle),
          if (details != null && details!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: MysticPalette.abyss,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: accent.withValues(alpha: 0.28),
                ),
              ),
              child: SelectableText(details!, style: detailStyle),
            ),
          ],
        ],
      ),
    );
  }
}