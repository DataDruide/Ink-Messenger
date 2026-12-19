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
    final effectiveAccent = accent == MysticPalette.emberGold ? _brightOrange : accent;
    final borderAccent = effectiveAccent == _defaultOrange || effectiveAccent == _brightOrange
        ? _defaultOrange.withValues(alpha: 0.35)
        : effectiveAccent.withValues(alpha: 0.28);

    return Semantics(
      label: '$label: $value',
      readOnly: true,
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderAccent, width: 1),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: effectiveAccent, size: 22),
              const SizedBox(height: 10),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: effectiveAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: MysticPalette.mist,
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 19, color: MysticPalette.astralCyan),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}