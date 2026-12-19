import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/mystic_theme.dart';

enum AppDialogTone { info, success, warning, error }

class AppDialogs {
  const AppDialogs._();

  static const Color _accentOrange = Color(0xFFFF7A00);
  static const Color _accentOrangeBright = Color(0xFFFF9500);
  static const Color _onAccentDark = Color(0xFF1A0D00);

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
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: tone == AppDialogTone.error ? theme.colorScheme.error : _accentOrange,
      foregroundColor: tone == AppDialogTone.error ? theme.colorScheme.onError : _onAccentDark,
    );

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
    final icon = destructive ? Icons.warning_amber_rounded : _iconFor(effectiveTone);

    final confirmStyle = destructive
        ? FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          )
        : FilledButton.styleFrom(
            backgroundColor: _accentOrange,
            foregroundColor: _onAccentDark,
          );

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

    final confirmStyle = FilledButton.styleFrom(
      backgroundColor: _accentOrange,
      foregroundColor: _onAccentDark,
    );

    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: barrierDismissible,
        useRootNavigator: useRootNavigator,
        builder: (dialogContext) => StatefulBuilder(
          builder: (ctx, setLocalState) {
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

            return AlertDialog(
              icon: Icon(icon, color: accent),
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (message != null && message.isNotEmpty) ...[
                      Text(message),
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
                        focusedBorder: const OutlineInputBorder(
                          borderSide: BorderSide(color: _accentOrangeBright, width: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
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
            );
          },
        ),
      );
    } finally {
      controller.dispose();
    }
  }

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

    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          duration: duration,
          behavior: SnackBarBehavior.floating,
          content: Row(
            children: [
              Icon(_iconFor(tone), size: 18, color: accent),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
            ],
          ),
          action: actionLabel != null && onAction != null
              ? SnackBarAction(
                  label: actionLabel,
                  textColor: _accentOrangeBright,
                  onPressed: onAction,
                )
              : null,
        ),
      );
  }

  static IconData _iconFor(AppDialogTone tone) => switch (tone) {
        AppDialogTone.info => Icons.info_outline_rounded,
        AppDialogTone.success => Icons.check_circle_outline_rounded,
        AppDialogTone.warning => Icons.warning_amber_rounded,
        AppDialogTone.error => Icons.error_outline_rounded,
      };

  static Color _resolveToneColor(ThemeData theme, AppDialogTone tone) =>
      switch (tone) {
        AppDialogTone.info => _accentOrangeBright,
        AppDialogTone.success => MysticPalette.astralCyan,
        AppDialogTone.warning => MysticPalette.emberGold,
        AppDialogTone.error => theme.colorScheme.error,
      };
}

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
    return AlertDialog(
      icon: Icon(icon, color: iconColor),
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message),
            if (details != null && details!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: MysticPalette.abyss,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFFF7A00).withValues(alpha: 0.28),
                  ),
                ),
                child: SelectableText(
                  details!,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: MysticPalette.parchment,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: actions,
    );
  }
}