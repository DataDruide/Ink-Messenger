import 'package:flutter/material.dart';

import '../../../theme/mystic_theme.dart';

@immutable
class ChatMessage {
  final String text;
  final String aad;
  final bool isOutgoing;

  const ChatMessage({
    required this.text,
    required this.aad,
    required this.isOutgoing,
  });

  ChatMessage copyWith({
    String? text,
    String? aad,
    bool? isOutgoing,
  }) {
    return ChatMessage(
      text: text ?? this.text,
      aad: aad ?? this.aad,
      isOutgoing: isOutgoing ?? this.isOutgoing,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatMessage &&
        other.text == text &&
        other.aad == aad &&
        other.isOutgoing == isOutgoing;
  }

  @override
  int get hashCode => Object.hash(text, aad, isOutgoing);
}

class DashboardStatusCard extends StatelessWidget {
  static const Color _defaultOrange = Color(0xFFFF7A00);
  static const Color _brightOrange = Color(0xFFFF9500);

  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  const DashboardStatusCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveAccent =
        accent == MysticPalette.emberGold ? _brightOrange : accent;
    final borderAccent =
        effectiveAccent == _defaultOrange || effectiveAccent == _brightOrange
            ? _defaultOrange.withValues(alpha: 0.35)
            : effectiveAccent.withValues(alpha: 0.28);

    return Semantics(
      label: '$label: $value',
      readOnly: true,
      child: Container(
        decoration: BoxDecoration(
          color: MysticPalette.obsidian,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderAccent, width: 1),
          boxShadow: [
            // Weicher Tiefenschatten
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
            // Dezenter Accent-Glow
            BoxShadow(
              color: effectiveAccent.withValues(alpha: 0.10),
              blurRadius: 18,
              spreadRadius: 0.5,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: effectiveAccent.withValues(alpha: 0.12),
                  border: Border.all(
                    color: effectiveAccent.withValues(alpha: 0.30),
                  ),
                ),
                child: Icon(icon, color: effectiveAccent, size: 18),
              ),
              const SizedBox(height: 12),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: effectiveAccent,
                  fontWeight: FontWeight.w700,
                  shadows: [
                    Shadow(
                      color: effectiveAccent.withValues(alpha: 0.35),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: MysticPalette.mist,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProtectionRow extends StatelessWidget {
  static const Color _valueOrange = Color(0xFFFF9500);

  final IconData icon;
  final String label;
  final String value;

  const ProtectionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      label: '$label: $value',
      readOnly: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: MysticPalette.obsidian.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: MysticPalette.parchment.withValues(alpha: 0.06),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: MysticPalette.astralCyan.withValues(alpha: 0.10),
                border: Border.all(
                  color: MysticPalette.astralCyan.withValues(alpha: 0.28),
                ),
              ),
              child: Icon(icon, size: 16, color: MysticPalette.astralCyan),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.25),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: _valueOrange,
                  fontWeight: FontWeight.w700,
                  shadows: [
                    Shadow(
                      color: _valueOrange.withValues(alpha: 0.35),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
