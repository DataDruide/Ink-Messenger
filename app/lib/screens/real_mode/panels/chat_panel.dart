import 'package:flutter/material.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import '../../../theme/mystic_theme.dart';
import '../../../widgets/app_dialogs.dart';
import '../chat_helpers.dart';
import '../real_mode_controller.dart';

class ChatPanel extends StatelessWidget {
  static const Color _primaryOrange = Color(0xFFFF7A00);
  static const Color _brightOrange = Color(0xFFFF9500);
  static const Color _onOrangeDark = Color(0xFF1A0D00);

  final RealModeController controller;
  final bool hasSession;
  final bool isReady;
  final TextEditingController messageController;
  final bool rotateOnSend;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onOpenChannel;
  final VoidCallback onJoinChannel;
  final void Function(bool) onToggleRotation;
  final VoidCallback onCloseChannel;
  final List<ChatMessage> feedItems;

  const ChatPanel({
    super.key,
    required this.controller,
    required this.hasSession,
    required this.isReady,
    required this.messageController,
    required this.rotateOnSend,
    required this.busy,
    required this.onSend,
    required this.onOpenChannel,
    required this.onJoinChannel,
    required this.onToggleRotation,
    required this.onCloseChannel,
    required this.feedItems,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildSessionHeader(context, hasSession, isReady),
        Expanded(
          child: hasSession
              ? _buildTimeline(context, isReady, feedItems)
              : _buildEmptyState(context),
        ),
        if (hasSession) _buildMessageComposer(context, isReady),
      ],
    );
  }

  Widget _buildSessionHeader(
    BuildContext context,
    bool hasSession,
    bool isReady,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: const BoxDecoration(
        color: MysticPalette.obsidian,
        border: Border(
          bottom: BorderSide(color: MysticPalette.slateNight, width: 1),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 40),
          Expanded(
            child: Column(
              children: [
                Text(
                  hasSession ? 'Sicherer Chat' : 'Chat',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (hasSession) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isReady ? Icons.lock_rounded : Icons.sync_rounded,
                        size: 13,
                        color:
                            isReady ? _brightOrange : MysticPalette.emberGold,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isReady
                            ? (rotateOnSend
                                ? 'Verschlüsselt · Rotation aktiv'
                                : 'Verschlüsselt')
                            : 'Verbinde...',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color:
                              isReady ? _brightOrange : MysticPalette.emberGold,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (hasSession)
            IconButton(
              tooltip: 'Kanal schließen',
              icon: const Icon(Icons.close_rounded, color: MysticPalette.mist),
              onPressed: busy ? null : onCloseChannel,
            )
          else
            const SizedBox(width: 40),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: _primaryOrange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(24),
                  border:
                      Border.all(color: _primaryOrange.withValues(alpha: 0.35)),
                ),
                child: const Icon(
                  Icons.forum_outlined,
                  size: 38,
                  color: _brightOrange,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Dein sicherer Raum',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Erstelle einen kurzlebigen Chat oder tritt mit einer Einladung bei. Nachrichten werden erst nach bestätigtem Handshake freigeschaltet.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _primaryOrange,
                    foregroundColor: _onOrangeDark,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: busy ? null : onOpenChannel,
                  icon: const Icon(Icons.add_comment_outlined),
                  label: const Text('Chat starten'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _brightOrange,
                    side: BorderSide(
                        color: _primaryOrange.withValues(alpha: 0.65)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: busy ? null : onJoinChannel,
                  icon: const Icon(Icons.login),
                  label: const Text('Einladung einfügen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimeline(
    BuildContext context,
    bool isReady,
    List<ChatMessage> items,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isReady ? Icons.mark_chat_unread_outlined : Icons.lock_clock,
                size: 36,
                color: isReady ? _brightOrange : MysticPalette.mist,
              ),
              const SizedBox(height: 10),
              Text(
                isReady
                    ? 'Noch keine Nachrichten'
                    : 'Warte auf bestätigten Handshake',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                isReady
                    ? 'Deine Unterhaltung beginnt hier.'
                    : 'Der Composer wird nach der Bestätigung freigeschaltet.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      itemCount: items.length,
      itemBuilder: (_, index) => _buildMessage(context, items[index]),
    );
  }

  Widget _buildMessage(BuildContext context, ChatMessage message) {
    final alignment =
        message.isOutgoing ? Alignment.centerRight : Alignment.centerLeft;
    final bubbleColor = message.isOutgoing
        ? _primaryOrange.withValues(alpha: 0.18)
        : MysticPalette.slateNight;
    final accentColor =
        message.isOutgoing ? _brightOrange : MysticPalette.astralCyan;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
      child: Align(
        alignment: alignment,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accentColor.withValues(alpha: 0.42)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      message.isOutgoing
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      size: 14,
                      color: accentColor,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      message.isOutgoing ? 'Du' : 'Gegenstelle',
                      style: TextStyle(
                        color: accentColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SelectableText(
                  message.text,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                      ),
                ),
                if (controller.showTechnicalDetails) ...[
                  const SizedBox(height: 6),
                  Text(
                    message.aad,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: MysticPalette.mist,
                          fontSize: 10,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openEmojiPicker(BuildContext context) {
    controller.touchActivity();
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: MysticPalette.obsidian,
      builder: (ctx) => SafeArea(
        top: false,
        child: SizedBox(
          height: 300,
          child: EmojiPicker(
            onEmojiSelected: (_, emoji) {
              controller.touchActivity();
              final current = messageController.value;
              final text = current.text;
              final start = current.selection.start >= 0
                  ? current.selection.start
                  : text.length;
              final end = current.selection.end >= 0
                  ? current.selection.end
                  : text.length;
              final updatedText = text.replaceRange(start, end, emoji.emoji);
              final nextOffset = start + emoji.emoji.length;
              messageController.value = TextEditingValue(
                text: updatedText,
                selection: TextSelection.collapsed(offset: nextOffset),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMessageComposer(BuildContext context, bool isReady) {
    final canSend = isReady && !busy;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: const BoxDecoration(
        color: MysticPalette.obsidian,
        border: Border(
          top: BorderSide(color: MysticPalette.slateNight, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Emoji einfügen',
              icon: Icon(
                Icons.emoji_emotions_outlined,
                color: isReady ? _brightOrange : MysticPalette.mist,
              ),
              onPressed: isReady ? () => _openEmojiPicker(context) : null,
            ),
            Expanded(
              child: TextField(
                controller: messageController,
                enabled: canSend,
                style: const TextStyle(color: Colors.white),
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onChanged: (_) => controller.touchActivity(),
                onSubmitted: (_) {
                  if (canSend) {
                    controller.touchActivity();
                    onSend();
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Nachricht schreiben…',
                  filled: true,
                  fillColor: MysticPalette.slateNight,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(
                        color: _primaryOrange.withValues(alpha: 0.25)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide:
                        const BorderSide(color: _primaryOrange, width: 1.5),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Datei anhängen',
              icon: const Icon(Icons.attach_file, color: MysticPalette.mist),
              onPressed: isReady
                  ? () {
                      controller.touchActivity();
                      AppDialogs.showSnackBar(
                        context,
                        message: 'Datei-Anhang folgt bald.',
                        tone: AppDialogTone.info,
                      );
                    }
                  : null,
            ),
            const SizedBox(width: 4),
            IconButton.filled(
              tooltip: 'Senden',
              onPressed: canSend
                  ? () {
                      controller.touchActivity();
                      onSend();
                    }
                  : null,
              icon: const Icon(Icons.send_rounded),
              style: IconButton.styleFrom(
                backgroundColor: _primaryOrange,
                foregroundColor: _onOrangeDark,
                disabledBackgroundColor: MysticPalette.slateNight,
                disabledForegroundColor: MysticPalette.mist,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InviteWaitingBanner extends StatelessWidget {
  const InviteWaitingBanner({
    super.key,
    required this.isExpired,
    required this.onShare,
    required this.onCopy,
    required this.onRecreate,
  });

  final bool isExpired;
  final VoidCallback onShare;
  final VoidCallback onCopy;
  final VoidCallback onRecreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(
              isExpired ? Icons.schedule : Icons.lock_clock,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isExpired
                    ? 'Einladung abgelaufen – erstelle eine neue für den Chat.'
                    : 'Warte auf dein Gegenüber – Einladung ist kopiert.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (isExpired)
              FilledButton.tonal(
                onPressed: onRecreate,
                child: const Text('Neu erstellen'),
              )
            else ...[
              IconButton(
                tooltip: 'Kopieren',
                onPressed: onCopy,
                icon: const Icon(Icons.copy),
              ),
              FilledButton.tonal(
                onPressed: onShare,
                child: const Text('Teilen'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
