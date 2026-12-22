import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/contact_store.dart';
import '../../../theme/mystic_theme.dart';
import '../chat_helpers.dart';

class DashboardPanel extends StatelessWidget {
  final bool hasSession;
  final List<VaultContact> contacts;
  final int verifiedCount;
  final int inactivityThresholdSecs;
  final bool rotateOnSend;
  final bool busy;

  /// Öffnet den Chat für den übergebenen Kontakt.
  final ValueChanged<VaultContact> onOpenChat;

  // Optionale Callbacks – falls nicht übergeben, werden sie ausgeblendet.
  final VoidCallback? onAddContact;
  final VoidCallback? onShareProfile;
  final VoidCallback? onLockVault;
  final ValueChanged<bool>? onRotateOnSendChanged;
  final bool Function(VaultContact)? isVerified;

  const DashboardPanel({
    super.key,
    required this.hasSession,
    required this.contacts,
    required this.verifiedCount,
    required this.inactivityThresholdSecs,
    required this.rotateOnSend,
    required this.busy,
    required this.onOpenChat,
    this.onAddContact,
    this.onShareProfile,
    this.onLockVault,
    this.onRotateOnSendChanged,
    this.isVerified,
  });

  int get _securityScore {
    var score = 0;
    if (hasSession) score += 30;
    if (contacts.isNotEmpty && verifiedCount == contacts.length) {
      score += 25;
    } else if (contacts.isNotEmpty) {
      score += (25 * verifiedCount / contacts.length).round();
    } else {
      score += 10; // keine Kontakte = neutral
    }
    if (rotateOnSend) score += 20;
    if (inactivityThresholdSecs > 0 && inactivityThresholdSecs <= 300) {
      score += 20;
    } else if (inactivityThresholdSecs > 0) {
      score += 10;
    }
    score += 5; // Basis
    return score.clamp(0, 100);
  }

  Color _scoreColor(int score) {
    if (score >= 80) return const Color(0xFF4CAF50);
    if (score >= 50) return MysticPalette.emberGold;
    return MysticPalette.crimsonRune;
  }

  String _scoreLabel(int score) {
    if (score >= 80) return 'Stark';
    if (score >= 50) return 'Solide';
    return 'Schwach';
  }

  List<_ActivityItem> _buildActivities() {
    final items = <_ActivityItem>[];
    if (hasSession) {
      items.add(const _ActivityItem(
        icon: Icons.lock_open_rounded,
        label: 'Session aktiv',
        time: 'jetzt',
        color: MysticPalette.astralCyan,
      ));
    }
    if (contacts.isNotEmpty) {
      items.add(_ActivityItem(
        icon: Icons.people_outline_rounded,
        label: '$verifiedCount von ${contacts.length} Kontakten verifiziert',
        time: 'aktuell',
        color: MysticPalette.emberGold,
      ));
    }
    if (rotateOnSend) {
      items.add(const _ActivityItem(
        icon: Icons.autorenew_rounded,
        label: 'Epoch-Rotation aktiv',
        time: 'bei jeder Nachricht',
        color: MysticPalette.astralCyan,
      ));
    }
    if (inactivityThresholdSecs > 0) {
      items.add(_ActivityItem(
        icon: Icons.timer_outlined,
        label: 'Bildschirmschoner nach ${inactivityThresholdSecs}s',
        time: 'automatisch',
        color: MysticPalette.mist,
      ));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final score = _securityScore;
    final activities = _buildActivities();

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Sicherheits-Score
        _ScoreCard(
          score: score,
          color: _scoreColor(score),
          label: _scoreLabel(score),
        ),
        const SizedBox(height: 12),

        // Status-Karten
        Row(
          children: [
            Expanded(
              child: DashboardStatusCard(
                icon: hasSession
                    ? Icons.lock_open_rounded
                    : Icons.lock_outline_rounded,
                label: 'Chat',
                value: hasSession ? 'Aktiv' : 'Bereit',
                accent: hasSession
                    ? MysticPalette.astralCyan
                    : MysticPalette.emberGold,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DashboardStatusCard(
                icon: Icons.people_outline_rounded,
                label: 'Kontakte',
                value: '$verifiedCount/${contacts.length}',
                accent: MysticPalette.emberGold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Quick Actions
        _QuickActionsRow(
          busy: busy,
          onAddContact: onAddContact,
          onShareProfile: onShareProfile,
          onLockVault: onLockVault,
        ),
        const SizedBox(height: 12),

        // Schutz-Checkliste
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Aktueller Schutz',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    if (onRotateOnSendChanged != null)
                      Switch(
                        value: rotateOnSend,
                        activeTrackColor: MysticPalette.emberGold,
                        onChanged: busy ? null : onRotateOnSendChanged,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const ProtectionRow(
                  icon: Icons.shield_outlined,
                  label: 'Hybrid-Verschlüsselung',
                  value: 'Aktiv',
                ),
                const SizedBox(height: 8),
                ProtectionRow(
                  icon: Icons.timer_outlined,
                  label: 'Bildschirmschoner',
                  value: inactivityThresholdSecs > 0
                      ? '${inactivityThresholdSecs}s'
                      : 'Aus',
                ),
                const SizedBox(height: 8),
                ProtectionRow(
                  icon: Icons.autorenew_rounded,
                  label: 'Epoch-Rotation',
                  value: rotateOnSend ? 'Aktiv' : 'Aus',
                ),
                const Divider(height: 24),
                _CheckRow(
                  label: 'Session aktiv',
                  ok: hasSession,
                ),
                _CheckRow(
                  label: 'Alle Kontakte verifiziert',
                  ok: contacts.isNotEmpty &&
                      verifiedCount == contacts.length,
                ),
                _CheckRow(
                  label: 'Rotation aktiv',
                  ok: rotateOnSend,
                ),
                _CheckRow(
                  label: 'Screensaver ≤ 5 Min.',
                  ok: inactivityThresholdSecs > 0 &&
                      inactivityThresholdSecs <= 300,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Kontakt-Vorschau
        if (contacts.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kontakte',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  ...contacts.take(3).map((c) {
                    final verified = isVerified?.call(c) ?? c.verified;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: verified
                            ? MysticPalette.astralCyan.withValues(alpha: 0.2)
                            : MysticPalette.slateNight,
                        child: Icon(
                          verified
                              ? Icons.verified_user
                              : Icons.shield_outlined,
                          size: 16,
                          color: verified
                              ? MysticPalette.astralCyan
                              : MysticPalette.emberGold,
                        ),
                      ),
                      title: Text(
                        c.alias,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Prüfcode: ${c.safetyCode}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: verified
                          ? IconButton(
                              icon: const Icon(
                                Icons.chat_bubble_outline,
                                size: 18,
                                color: MysticPalette.emberGold,
                              ),
                              onPressed:
                                  busy ? null : () => onOpenChat(c),
                            )
                          : null,
                    );
                  }),
                  if (contacts.length > 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '+${contacts.length - 3} weitere',
                        style: TextStyle(
                          fontSize: 12,
                          color: MysticPalette.parchment
                              .withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Aktivitäts-Feed
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Letzte Aktivität',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (activities.isEmpty)
                  Text(
                    'Noch keine Aktivität.',
                    style: TextStyle(
                      fontSize: 13,
                      color: MysticPalette.parchment.withValues(alpha: 0.6),
                    ),
                  )
                else
                  ...activities.map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Icon(a.icon, size: 18, color: a.color),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              a.label,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Text(
                            a.time,
                            style: TextStyle(
                              fontSize: 11,
                              color: MysticPalette.parchment
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _ActivityItem {
  final IconData icon;
  final String label;
  final String time;
  final Color color;

  const _ActivityItem({
    required this.icon,
    required this.label,
    required this.time,
    required this.color,
  });
}

class _ScoreCard extends StatelessWidget {
  final int score;
  final Color color;
  final String label;

  const _ScoreCard({
    required this.score,
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clamped = score.clamp(0, 100);

    return Semantics(
      label: 'Sicherheits-Score: $clamped von 100, $label',
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
          color: MysticPalette.obsidian,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: color.withValues(alpha: 0.28),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: color.withValues(alpha: 0.10),
              blurRadius: 18,
              spreadRadius: 0.5,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Kopfzeile
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: MysticPalette.emberGold.withValues(alpha: 0.12),
                      border: Border.all(
                        color: MysticPalette.emberGold.withValues(alpha: 0.30),
                      ),
                    ),
                    child: const Icon(
                      Icons.security_rounded,
                      color: MysticPalette.emberGold,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Sicherheits-Score',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: color.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Score + Fortschritt animiert
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: clamped.toDouble()),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (context, animated, _) {
                  final value = animated.round();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$value',
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w800,
                              color: color,
                              height: 1,
                              shadows: [
                                Shadow(
                                  color: color.withValues(alpha: 0.35),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Text(
                              '/ 100',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: MysticPalette.parchment
                                    .withValues(alpha: 0.6),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Fortschrittsbalken
                      Stack(
                        children: [
                          Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: MysticPalette.abyss,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: (animated / 100).clamp(0.0, 1.0),
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    color.withValues(alpha: 0.7),
                                    color,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(6),
                                boxShadow: [
                                  BoxShadow(
                                    color: color.withValues(alpha: 0.45),
                                    blurRadius: 8,
                                    spreadRadius: 0.5,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionsRow extends StatelessWidget {
  final bool busy;
  final VoidCallback? onAddContact;
  final VoidCallback? onShareProfile;
  final VoidCallback? onLockVault;

  const _QuickActionsRow({
    required this.busy,
    this.onAddContact,
    this.onShareProfile,
    this.onLockVault,
  });

  @override
  Widget build(BuildContext context) {
    final actions = <_QuickAction>[
      if (onAddContact != null)
        _QuickAction(
          icon: Icons.person_add_alt_1,
          label: 'Kontakt',
          onTap: onAddContact!,
        ),
      if (onShareProfile != null)
        _QuickAction(
          icon: Icons.share,
          label: 'Teilen',
          onTap: onShareProfile!,
        ),
      if (onLockVault != null)
        _QuickAction(
          icon: Icons.lock_outline,
          label: 'Sperren',
          onTap: onLockVault!,
          destructive: true,
        ),
    ];

    if (actions.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: actions.map((a) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: Icon(
                a.icon,
                size: 18,
                color: a.destructive
                    ? MysticPalette.crimsonRune
                    : MysticPalette.emberGold,
              ),
              label: Text(a.label),
              onPressed: busy
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      a.onTap();
                    },
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _QuickAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });
}

class _CheckRow extends StatelessWidget {
  final String label;
  final bool ok;

  const _CheckRow({required this.label, required this.ok});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
            size: 18,
            color: ok
                ? const Color(0xFF4CAF50)
                : MysticPalette.crimsonRune,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: ok
                    ? MysticPalette.parchment
                    : MysticPalette.parchment.withValues(alpha: 0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}