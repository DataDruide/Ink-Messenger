import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/contact_store.dart';
import '../services/relay_client.dart';
import '../services/privacy_bridge.dart';
import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';
import '../widgets/shadow_app_bar.dart';

class _DashboardStatusCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  const _DashboardStatusCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent),
            const SizedBox(height: 10),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 2),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _ProtectionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _ProtectionRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 19, color: MysticPalette.astralCyan),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: MysticPalette.emberGold,
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

class RealModeScreen extends StatefulWidget {
  final VoidCallback onLock;
  final VaultController? controller;
  final String? realPin;
  final RelayClient? relayClient;
  final ContactStore? contactStore;
  final int inactivityThresholdSecs;

  const RealModeScreen({
    super.key,
    required this.onLock,
    this.controller,
    this.realPin,
    this.relayClient,
    this.contactStore,
    this.inactivityThresholdSecs = 120,
  });

  @override
  State<RealModeScreen> createState() => _RealModeScreenState();
}

class _RealModeScreenState extends State<RealModeScreen>
    with WidgetsBindingObserver {
  late final RelayClient _relay;
  late final ContactStore _contactStore;
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _aliasController =
      TextEditingController(text: 'Mein Name');
  final TextEditingController _screenSaverPasswordController =
      TextEditingController();
  final TextEditingController _screenSaverConfirmationController =
      TextEditingController();
  final TextEditingController _screenSaverUnlockController =
      TextEditingController();
  final List<String> _feedItems = [];
  final Set<String> _seenDigests = {};
  StreamSubscription<DecodedRelayFrame>? _frameSub;
  EncryptedRelaySession? _encryptedSession;
  String _statusMessage =
      'Bereit. Starte oben rechts über das Menü einen geheimen Chat oder nimm eine Einladung an.';
  bool _busy = false;
  bool _rotateOnSend = true;
  bool _showTechnicalDetails = false;
  int _selectedSection = 0; // 0 Dashboard, 1 Chat, 2 Kontakte, 3 Einstellungen
  late final VaultController _controller;
  Timer? _screenSaverTimer;
  bool _isLocked = false;
  bool _isScreenSaverVisible = false;
  bool _isLoadingScreenSaverVerifier = true;
  bool _needsScreenSaverSetup = false;
  bool _isSavingScreenSaverPassword = false;
  bool _isVerifyingScreenSaverPassword = false;
  String? _screenSaverVerifier;
  String? _screenSaverError;
  String? _screenSaverLoadError;
  OverlayEntry? _screenSaverOverlayEntry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PrivacyBridge.setSecureMode(true);
    _controller = widget.controller ?? VaultBridge();
    _relay = widget.relayClient ?? RelayClient();
    _contactStore =
        widget.contactStore ?? ContactStore(vaultPin: widget.realPin);
    _loadScreenSaverVerifier();
    _initRealContacts();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleScreenSaver();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      _lockWhenAppLeavesForeground();
    }
  }

  void _lockWhenAppLeavesForeground() {
    if (_isLocked || !mounted) return;
    setState(() => _isLocked = true);
    _screenSaverTimer?.cancel();
    _frameSub?.cancel();
    _encryptedSession?.close();
    _contactStore.lock();
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onLock();
    });
  }

  Future<void> _initRealContacts() async {
    await _contactStore.unlockForRealMode();
    var identitySeed = await PrivacyBridge.loadIdentitySeed();
    identitySeed ??= await PrivacyBridge.createIdentitySeed();
    _contactStore.setIdentitySeed(identitySeed);
    if (mounted) {
      setState(() {});
    }
  }

  void _touchActivity() {
    if (_isScreenSaverVisible || _isLocked) return;
    _scheduleScreenSaver();
  }

  bool get _screenSaverSetupBlocksScreen =>
      _isLoadingScreenSaverVerifier ||
      _needsScreenSaverSetup ||
      _screenSaverLoadError != null;

  void _scheduleScreenSaver() {
    _screenSaverTimer?.cancel();
    if (_isLocked ||
        _isScreenSaverVisible ||
        _screenSaverSetupBlocksScreen ||
        _screenSaverVerifier == null) {
      return;
    }
    _screenSaverTimer = Timer(
      Duration(seconds: widget.inactivityThresholdSecs),
      _showScreenSaver,
    );
  }

  Future<void> _loadScreenSaverVerifier() async {
    if (!_isLoadingScreenSaverVerifier) {
      setState(() {
        _isLoadingScreenSaverVerifier = true;
        _screenSaverLoadError = null;
      });
    }
    try {
      final verifier = await _controller.loadScreenSaverVerifier();
      if (verifier != null && verifier.isEmpty) {
        throw StateError(
            'Der gespeicherte Bildschirmschoner-Verifier ist leer.');
      }
      if (!mounted) return;
      setState(() {
        _screenSaverVerifier = verifier;
        _needsScreenSaverSetup = verifier == null;
        _isLoadingScreenSaverVerifier = false;
        _screenSaverLoadError = null;
      });
      _scheduleScreenSaver();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingScreenSaverVerifier = false;
        _screenSaverLoadError =
            'Sichere Zugangsdaten konnten nicht geladen werden: $error';
      });
    }
  }

  bool _isValidScreenSaverPassword(String password) {
    return password.length >= 12 &&
        password.length <= 256 &&
        RegExp(r'^[A-Za-z0-9]+$').hasMatch(password) &&
        RegExp(r'[A-Za-z]').hasMatch(password) &&
        RegExp(r'[0-9]').hasMatch(password);
  }

  Future<void> _saveScreenSaverPassword() async {
    final password = _screenSaverPasswordController.text;
    final confirmation = _screenSaverConfirmationController.text;
    if (!_isValidScreenSaverPassword(password)) {
      setState(() {
        _screenSaverError =
            'Verwende 12 bis 256 Zeichen mit Buchstaben (A-Z, a-z) und Ziffern (0-9).';
      });
      return;
    }
    if (password != confirmation) {
      setState(
          () => _screenSaverError = 'Die Passwörter stimmen nicht überein.');
      return;
    }

    setState(() {
      _isSavingScreenSaverPassword = true;
      _screenSaverError = null;
    });
    try {
      final verifier = await _controller.hashScreenSaverPassword(password);
      await _controller.storeScreenSaverVerifier(verifier);
      if (!mounted) return;
      setState(() {
        _screenSaverVerifier = verifier;
        _needsScreenSaverSetup = false;
        _screenSaverError = null;
      });
      _scheduleScreenSaver();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _screenSaverError =
            'Bildschirmschoner-Passwort konnte nicht sicher gespeichert werden: $error';
      });
    } finally {
      _screenSaverPasswordController.clear();
      _screenSaverConfirmationController.clear();
      if (mounted) {
        setState(() => _isSavingScreenSaverPassword = false);
      }
    }
  }

  Future<void> _unlockScreenSaver() async {
    final password = _screenSaverUnlockController.text;
    final verifier = _screenSaverVerifier;
    if (password.isEmpty ||
        verifier == null ||
        _isVerifyingScreenSaverPassword) {
      return;
    }
    setState(() {
      _isVerifyingScreenSaverPassword = true;
      _screenSaverError = null;
    });
    try {
      final verified =
          await _controller.verifyScreenSaverPassword(password, verifier);
      if (!mounted) return;
      if (verified) {
        _removeScreenSaverOverlay();
        setState(() {
          _isScreenSaverVisible = false;
          _screenSaverError = null;
        });
        _scheduleScreenSaver();
      } else {
        setState(() => _screenSaverError = 'Das Passwort ist falsch.');
        _screenSaverOverlayEntry?.markNeedsBuild();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _screenSaverError = 'Passwort konnte nicht verifiziert werden: $error';
      });
      _screenSaverOverlayEntry?.markNeedsBuild();
    } finally {
      _screenSaverUnlockController.clear();
      if (mounted) {
        setState(() => _isVerifyingScreenSaverPassword = false);
        _screenSaverOverlayEntry?.markNeedsBuild();
      }
    }
  }

  Widget _buildScreenSaverSetupOverlay() {
    final isLoading = _isLoadingScreenSaverVerifier;
    final hasLoadError =
        !_needsScreenSaverSetup && _screenSaverLoadError != null;
    return Positioned.fill(
      child: Material(
        color: MysticPalette.abyss,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.shield_moon_outlined,
                      size: 52,
                      color: MysticPalette.emberGold,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      isLoading
                          ? 'Sicherheitsdaten werden geladen'
                          : hasLoadError
                              ? 'Sicherer Zugriff nicht verfügbar'
                              : 'Bildschirmschoner einrichten',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isLoading
                          ? 'Der Real-Modus bleibt gesperrt, bis der sichere Speicher geprüft wurde.'
                          : hasLoadError
                              ? 'Der Real-Modus bleibt gesperrt, bis sichere Zugangsdaten geladen werden können.'
                              : 'Lege ein separates Passwort fest. Nach ${widget.inactivityThresholdSecs} Sekunden ohne Eingabe wird es zum Entsperren benötigt.',
                      textAlign: TextAlign.center,
                    ),
                    if (!isLoading && !hasLoadError) ...[
                      const SizedBox(height: 20),
                      TextField(
                        key: const ValueKey('screen-saver-password'),
                        controller: _screenSaverPasswordController,
                        obscureText: true,
                        keyboardType: TextInputType.visiblePassword,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _touchActivity(),
                        decoration: const InputDecoration(
                          labelText: 'Neues Bildschirmschoner-Passwort',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('screen-saver-confirmation'),
                        controller: _screenSaverConfirmationController,
                        obscureText: true,
                        keyboardType: TextInputType.visiblePassword,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => _touchActivity(),
                        onSubmitted: (_) => _saveScreenSaverPassword(),
                        decoration: const InputDecoration(
                          labelText: 'Passwort bestätigen',
                        ),
                      ),
                    ],
                    if (_screenSaverError != null ||
                        _screenSaverLoadError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        hasLoadError
                            ? _screenSaverLoadError!
                            : _screenSaverError!,
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(color: MysticPalette.crimsonRune),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (isLoading)
                      const Center(child: CircularProgressIndicator())
                    else if (hasLoadError)
                      FilledButton(
                        onPressed: _loadScreenSaverVerifier,
                        child: const Text('Erneut versuchen'),
                      )
                    else
                      FilledButton(
                        key: const ValueKey('screen-saver-setup-submit'),
                        onPressed: _isSavingScreenSaverPassword
                            ? null
                            : _saveScreenSaverPassword,
                        child: _isSavingScreenSaverPassword
                            ? const CircularProgressIndicator()
                            : const Text('Passwort sicher speichern'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScreenSaverOverlay() {
    return Positioned.fill(
      child: PopScope(
        canPop: false,
        child: Material(
          color: MysticPalette.abyss,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/images/shadowspeak_logo.png',
                        width: 96,
                        height: 96,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.shield_moon_outlined,
                          size: 72,
                          color: MysticPalette.emberGold,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Sitzung geschützt',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Gib dein separates Bildschirmschoner-Passwort ein, um fortzufahren.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        key: const ValueKey('screen-saver-unlock'),
                        controller: _screenSaverUnlockController,
                        obscureText: true,
                        keyboardType: TextInputType.visiblePassword,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => _touchActivity(),
                        onSubmitted: (_) => _unlockScreenSaver(),
                        decoration: InputDecoration(
                          labelText: 'Bildschirmschoner-Passwort',
                          errorText: _screenSaverError,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('screen-saver-unlock-submit'),
                          onPressed: _isVerifyingScreenSaverPassword
                              ? null
                              : _unlockScreenSaver,
                          child: _isVerifyingScreenSaverPassword
                              ? const CircularProgressIndicator()
                              : const Text('Entsperren'),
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
    );
  }

  void _scheduleClipboardCleanup() {
    Timer(const Duration(seconds: 30), () {
      PrivacyBridge.clearClipboard();
    });
  }

  Future<void> _lockRealMode() async {
    if (!_isLocked) {
      setState(() => _isLocked = true);
    }
    PrivacyBridge.setSecureMode(false);
    _screenSaverTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    await _frameSub?.cancel();
    await _encryptedSession?.close();
    _contactStore.lock();
    widget.onLock();
  }

  @override
  void dispose() {
    PrivacyBridge.setSecureMode(false);
    _screenSaverTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _frameSub?.cancel();
    unawaited(_encryptedSession?.close());
    _messageController.dispose();
    _aliasController.dispose();
    _screenSaverPasswordController.clear();
    _screenSaverConfirmationController.clear();
    _screenSaverUnlockController.clear();
    _screenSaverPasswordController.dispose();
    _screenSaverConfirmationController.dispose();
    _screenSaverUnlockController.dispose();
    _removeScreenSaverOverlay();
    super.dispose();
  }

  String _frameDigest(String aad, Uint8List payload) {
    return '$aad|${base64Encode(payload)}';
  }

  void _recordFeedLine(String digest, String displayText) {
    if (!_seenDigests.add(digest)) return;
    if (_seenDigests.length > 2048) {
      _seenDigests.remove(_seenDigests.first);
    }
    _feedItems.insert(0, displayText);
  }

  Future<void> _attachSession(
    EphemeralChannelSession session, {
    required String initialStatus,
  }) async {
    await _frameSub?.cancel();
    await _encryptedSession?.close();

    final encSession = _relay.openEncryptedSession(session);
    _seenDigests.clear();
    _feedItems.clear();

    _frameSub = encSession.incomingFrames.listen((frame) {
      if (!mounted) return;
      final digest = _frameDigest(frame.aad, frame.payload);
      setState(() {
        _recordFeedLine(digest, '[${frame.aad}] ${frame.payloadAsText}');
      });
    }, onError: (Object error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Relay-Nachricht verworfen: $error';
      });
    });

    if (!mounted) {
      await encSession.close();
      return;
    }
    setState(() {
      _encryptedSession = encSession;
      _statusMessage = initialStatus;
    });
    unawaited(_completeHandshake(encSession));
  }

  Future<void> _completeHandshake(EncryptedRelaySession session) async {
    try {
      await session.establishHandshake(
        timeout: Duration(seconds: session.session.ttlSeconds),
      );
      if (!mounted || !identical(_encryptedSession, session)) return;
      setState(() {
        _statusMessage =
            'Chat verschlüsselt und bereit (${session.session.channelId.substring(0, 8)}…). '
            'Der Einladungsschlüssel wurde bestätigt.';
      });
    } catch (error) {
      var failure = '$error';
      try {
        await session.close();
      } catch (cleanupError) {
        failure = '$failure; Sitzungsbereinigung fehlgeschlagen: $cleanupError';
      }
      _relay.forgetSession(session.session.channelId);
      if (!mounted || !identical(_encryptedSession, session)) return;
      await _frameSub?.cancel();
      setState(() {
        _encryptedSession = null;
        _frameSub = null;
        _statusMessage = 'Handshake fehlgeschlagen: $failure';
      });
    }
  }

  Future<void> _openChannel({String? forContactId}) async {
    _touchActivity();
    setState(() {
      _busy = true;
      _statusMessage = 'Erstelle geschützten Kurzzeit-Chat...';
    });

    EphemeralChannelSession? session;
    try {
      session = await _relay.createChannel(ttlSeconds: 30);
      if (forContactId != null) {
        await _contactStore.attachChannelInvite(
          forContactId,
          session.encodeInvitePayload(),
        );
      }
      await _attachSession(
        session,
        initialStatus:
            'Einladung bereit · Warte auf Gegenstelle und bestätigten Hybrid-Handshake…',
      );
      if (mounted) {
        setState(() => _selectedSection = 1);
      }
    } catch (e) {
      if (session != null && !identical(_encryptedSession?.session, session)) {
        session.dispose();
        _relay.forgetSession(session.channelId);
      }
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Hinweis zur Verbindung: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  int encEpoch(int fallback) => _encryptedSession?.frameCounter ?? fallback;

  Future<void> _copyInvite() async {
    final current = _encryptedSession;
    if (current == null) return;
    if (!current.session.canShareInvite) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Diese Einladung ist bereits verwendet oder nicht mehr teilbar.',
          ),
        ),
      );
      return;
    }
    _touchActivity();
    await Clipboard.setData(
        ClipboardData(text: current.session.encodeInvitePayload()));
    _scheduleClipboardCleanup();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Einladung kopiert. Sie ist ein Zugangsschlüssel – nur vertraulich teilen.',
        ),
      ),
    );
  }

  Future<void> _joinWithInvitePayload(String rawInvite) async {
    setState(() {
      _busy = true;
      _statusMessage = 'Verbinde mit dem Chat...';
    });

    EphemeralChannelSession? session;
    try {
      session = _relay.joinFromInvite(rawInvite);
      await _attachSession(
        session,
        initialStatus: 'Invite geprüft · Hybrid-Handshake wird bestätigt…',
      );
      if (mounted) {
        setState(() => _selectedSection = 1);
      }
    } catch (e) {
      if (session != null && !identical(_encryptedSession?.session, session)) {
        session.dispose();
        _relay.forgetSession(session.channelId);
      }
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Beitritt nicht möglich: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  String _sanitizeInviteText(String raw) {
    final buf = StringBuffer();
    for (final rune in raw.runes) {
      if (rune == 10 ||
          rune == 13 ||
          rune == 9 ||
          (rune >= 32 && rune <= 126)) {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString().trim();
  }

  Future<void> _showJoinChannelDialog() async {
    _touchActivity();
    final inviteController = TextEditingController();

    final rawInvite = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chat-Einladung einfügen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Füge den kopierten Einladungscode vom anderen Gerät ein:',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: inviteController,
              maxLines: 4,
              onChanged: (value) {
                _touchActivity();
                final cleaned = _sanitizeInviteText(value);
                if (cleaned != value) {
                  inviteController.value = TextEditingValue(
                    text: cleaned,
                    selection: TextSelection.collapsed(offset: cleaned.length),
                  );
                }
              },
              decoration: const InputDecoration(
                labelText: 'Einladungscode',
                hintText:
                    '{"v":2,"channel_id":"…","join_secret":"…","ttl_seconds":30,"hybrid_public_bundle":"…","invite_secret":"…"}',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final clip = await Clipboard.getData(Clipboard.kTextPlain);
                  if (clip?.text != null) {
                    final cleaned = _sanitizeInviteText(clip!.text!);
                    inviteController.text = cleaned;
                    if (cleaned.isEmpty &&
                        clip.text!.isNotEmpty &&
                        ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Zwischenablage enthielt beschädigte Zeichen (Clipboard-Encoding). Bitte Code erneut kopieren.',
                          ),
                        ),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.paste),
                label: const Text('Aus Zwischenablage einfügen'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(inviteController.text.trim()),
            child: const Text('Verbinden'),
          ),
        ],
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      inviteController.dispose();
    });
    if (rawInvite == null || rawInvite.isEmpty || !mounted) return;
    await _joinWithInvitePayload(rawInvite);
  }

  Future<void> _copyMyContactInvite({bool openFreshChannel = false}) async {
    _touchActivity();
    final activeSession = _encryptedSession;
    String? channelInvite = activeSession?.session.canShareInvite == true
        ? activeSession!.session.encodeInvitePayload()
        : null;

    if (openFreshChannel) {
      EphemeralChannelSession? session;
      setState(() {
        _busy = true;
        _statusMessage = 'Erstelle neuen Chat für deine Kontakteinladung...';
      });
      try {
        session = await _relay.createChannel(ttlSeconds: 30);
        await _attachSession(
          session,
          initialStatus:
              'Chat aktiv (${session.channelId.substring(0, 8)}…) · TTL ${session.ttlSeconds}s',
        );
        channelInvite = session.encodeInvitePayload();
      } catch (e) {
        if (session != null &&
            !identical(_encryptedSession?.session, session)) {
          session.dispose();
          _relay.forgetSession(session.channelId);
        }
        if (!mounted) return;
        setState(() {
          _busy = false;
          _statusMessage = 'Chat konnte nicht erstellt werden: $e';
        });
        return;
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
    }

    final invite = _contactStore.buildLocalInvite(
      alias: _aliasController.text,
      activeChannelInvite: channelInvite,
    );
    await Clipboard.setData(ClipboardData(text: invite.encodeJson()));
    _scheduleClipboardCleanup();
    if (!mounted) return;
    final safety = VaultContact(
      id: invite.contactId,
      alias: invite.alias,
      fingerprint: invite.fingerprint,
      verified: true,
      updatedAtUnixSecs: 0,
    ).safetyCode;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          openFreshChannel
              ? 'Einladung + neuer Chat kopiert (Prüfcode: $safety).'
              : 'Kontakteinladung kopiert (Prüfcode: $safety).',
        ),
      ),
    );
  }

  Future<void> _showInviteContactDialog() async {
    _touchActivity();
    final rawController = TextEditingController();
    final aliasOverrideController = TextEditingController();
    bool markVerifiedNow = false;
    String? previewError;
    ContactInvite? previewInvite;

    void refreshPreview(void Function(void Function()) setModalState) {
      final text = rawController.text.trim();
      if (text.isEmpty) {
        setModalState(() {
          previewInvite = null;
          previewError = null;
        });
        return;
      }
      try {
        final parsed = ContactInvite.decodeJson(text);
        setModalState(() {
          previewInvite = parsed;
          previewError = null;
          if (aliasOverrideController.text.trim().isEmpty) {
            aliasOverrideController.text = parsed.alias;
          }
        });
      } catch (e) {
        setModalState(() {
          previewInvite = null;
          previewError = '$e';
        });
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final previewSafety = previewInvite == null
              ? null
              : VaultContact(
                  id: previewInvite!.contactId,
                  alias: previewInvite!.alias,
                  fingerprint: previewInvite!.fingerprint,
                  verified: markVerifiedNow,
                  updatedAtUnixSecs: 0,
                ).safetyCode;

          return AlertDialog(
            title: const Text('Kontakt hinzufügen & prüfen'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Einladungscode einfügen und den Prüfcode (Safety-Code) mit der Person abgleichen:',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: rawController,
                    maxLines: 4,
                    onChanged: (_) {
                      _touchActivity();
                      refreshPreview(setModalState);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Kontakteinladung',
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        final clip =
                            await Clipboard.getData(Clipboard.kTextPlain);
                        if (clip?.text != null) {
                          rawController.text = clip!.text!;
                          refreshPreview(setModalState);
                        }
                      },
                      icon: const Icon(Icons.paste),
                      label: const Text('Aus Zwischenablage einfügen'),
                    ),
                  ),
                  TextField(
                    controller: aliasOverrideController,
                    onChanged: (_) => _touchActivity(),
                    decoration: const InputDecoration(
                      labelText: 'Name / Spitzname',
                    ),
                  ),
                  if (previewError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      previewError!,
                      style: const TextStyle(
                          color: MysticPalette.crimsonRune, fontSize: 12),
                    ),
                  ],
                  if (previewInvite != null && previewSafety != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color:
                              MysticPalette.astralCyan.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Prüfcode (Safety-Code): $previewSafety',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: MysticPalette.emberGold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            'Schlüssel-Fingerprint: ${previewInvite!.fingerprint}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: markVerifiedNow,
                      onChanged: (val) =>
                          setModalState(() => markVerifiedNow = val ?? false),
                      title: const Text('Prüfcode mit Kontakt abgeglichen'),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: previewInvite == null
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                child: const Text('Speichern'),
              ),
            ],
          );
        },
      ),
    );

    final inviteToSave = previewInvite;
    final aliasToSave = aliasOverrideController.text.trim();
    final verifiedFlag = markVerifiedNow;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      rawController.dispose();
      aliasOverrideController.dispose();
    });

    if (confirmed != true || inviteToSave == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _contactStore.addOrUpdateFromInvite(
        inviteToSave,
        customAlias: aliasToSave.isEmpty ? inviteToSave.alias : aliasToSave,
        markVerified: verifiedFlag,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Kontakt "${aliasToSave.isEmpty ? inviteToSave.alias : aliasToSave}" gespeichert.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(
          () => _statusMessage = 'Kontakt konnte nicht gespeichert werden: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendMessage() async {
    final enc = _encryptedSession;
    final text = _messageController.text.trim();
    if (enc == null || text.isEmpty) return;
    if (!enc.isReady) {
      setState(() {
        _statusMessage = 'Nachrichten sind erst nach dem Handshake verfügbar.';
      });
      return;
    }

    _touchActivity();
    setState(() => _busy = true);
    try {
      final payloadBytes = Uint8List.fromList(utf8.encode(text));
      final framed =
          enc.buildFramedPayload(payloadBytes, rotate: _rotateOnSend);
      enc.channel?.sink.add(framed);

      final parsed = EncryptedRelaySession.parseFramedPayload(framed);
      final aadLabel =
          parsed?.aad ?? '${enc.session.channelId}:epoch=${enc.frameCounter}';
      final digest = _frameDigest(aadLabel, payloadBytes);

      _messageController.clear();
      if (!mounted) return;
      setState(() {
        _recordFeedLine(digest, '[gesendet · $aadLabel] $text');
        _statusMessage =
            'Chat aktiv (${enc.session.channelId.substring(0, 8)}…) · TTL ${enc.session.ttlSeconds}s · Epoch ${enc.frameCounter}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Senden fehlgeschlagen: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _closeActiveChannel() async {
    final current = _encryptedSession;
    if (current == null) return;

    _touchActivity();
    setState(() => _busy = true);
    await _frameSub?.cancel();
    await current.close();
    await _relay.closeChannel(current.session.channelId);
    if (!mounted) return;

    setState(() {
      _frameSub = null;
      _encryptedSession = null;
      _seenDigests.clear();
      _feedItems.clear();
      _busy = false;
      _statusMessage = 'Chat beendet und vollständig entfernt.';
    });
  }

  void _simulateScreenSaver() {
    if (_screenSaverVerifier == null || _screenSaverSetupBlocksScreen) return;
    _showScreenSaver();
  }

  void _showScreenSaver() {
    if (_isScreenSaverVisible || !mounted || _screenSaverVerifier == null) {
      return;
    }
    _screenSaverTimer?.cancel();
    setState(() {
      _isScreenSaverVisible = true;
      _screenSaverError = null;
    });
    final entry = OverlayEntry(builder: (_) => _buildScreenSaverOverlay());
    _screenSaverOverlayEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  void _removeScreenSaverOverlay() {
    final entry = _screenSaverOverlayEntry;
    if (entry == null) return;
    _screenSaverOverlayEntry = null;
    entry.remove();
    entry.dispose();
  }

  KeyEventResult _recordKeyboardActivity(KeyEvent event) {
    if (event is KeyDownEvent) {
      _touchActivity();
    }
    return KeyEventResult.ignored;
  }

  Future<void> _handleMenuAction(ShadowMenuAction action) async {
    switch (action) {
      case ShadowMenuAction.newChannel:
        await _openChannel();
        break;
      case ShadowMenuAction.joinChannel:
        await _showJoinChannelDialog();
        break;
      case ShadowMenuAction.copyChannelInvite:
        await _copyInvite();
        break;
      case ShadowMenuAction.openContacts:
        _touchActivity();
        setState(() => _selectedSection = 2);
        break;
      case ShadowMenuAction.toggleEpochRotation:
        _touchActivity();
        setState(() => _rotateOnSend = !_rotateOnSend);
        break;
      case ShadowMenuAction.closeChannel:
        await _closeActiveChannel();
        break;
      case ShadowMenuAction.simulateScreenSaver:
        _simulateScreenSaver();
        break;
      case ShadowMenuAction.lockApp:
        await _lockRealMode();
        break;
    }
  }

  Widget _buildChatTab(bool hasSession) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.lock,
                        color: MysticPalette.emberGold, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        hasSession
                            ? 'Geheimer Chat aktiv'
                            : 'Kein aktiver Chat verbunden',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(
                        () => _showTechnicalDetails = !_showTechnicalDetails,
                      ),
                      child:
                          Text(_showTechnicalDetails ? 'Einfach' : 'Details'),
                    ),
                  ],
                ),
                Text(_statusMessage),
                if (_showTechnicalDetails) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'Technik: Join-Secret-abgeleiteter AEAD-Schluessel; kein integrierter Hybrid-Handshake. Relay-Frames im RAM; Netzwerk-Metadaten bleiben sichtbar.',
                    style: TextStyle(
                        fontSize: 11, color: MysticPalette.astralCyan),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (!hasSession)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'So startest du in 2 Schritten:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '1. Öffne oben rechts das Menü und wähle „Neuen geheimen Chat starten“.\n'
                    '2. Kopiere die Einladung für dein zweites Gerät oder nimm einen Code über „Einladungscode annehmen“ an.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _openChannel(),
                        icon: const Icon(Icons.add_comment_outlined, size: 18),
                        label: const Text('Chat starten'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _showJoinChannelDialog,
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Einladung annehmen'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (hasSession) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _messageController,
                  enabled: _encryptedSession?.isReady ?? false,
                  onChanged: (_) => _touchActivity(),
                  onSubmitted: (_) {
                    if (_encryptedSession?.isReady == true) {
                      _sendMessage();
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Nachricht schreiben…',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy || _encryptedSession?.isReady != true
                    ? null
                    : _sendMessage,
                child: const Text('Senden'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _feedItems.isEmpty
                ? const Center(
                    child: Text('Noch keine Nachrichten in diesem Chat.'),
                  )
                : ListView.builder(
                    itemCount: _feedItems.length,
                    itemBuilder: (_, idx) => ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.verified_outlined,
                        color: MysticPalette.astralCyan,
                      ),
                      title: Text(_feedItems[idx]),
                    ),
                  ),
          ),
        ] else ...[
          const Spacer(),
        ],
      ],
    );
  }

  Widget _buildContactsTab() {
    final contacts = _contactStore.contacts;
    final mySafety = VaultContact(
      id: 'self',
      alias: _aliasController.text,
      fingerprint: _contactStore.localFingerprint,
      verified: true,
      updatedAtUnixSecs: 0,
    ).safetyCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Deine Einladung & Prüfcode',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Dein Prüfcode: $mySafety',
                  style: const TextStyle(color: MysticPalette.emberGold),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _aliasController,
                  onChanged: (_) => _touchActivity(),
                  decoration: const InputDecoration(
                    labelText: 'Dein Name für die Einladung',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _copyMyContactInvite(),
                      icon: const Icon(Icons.share, size: 16),
                      label: const Text('Einladung kopieren'),
                    ),
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _copyMyContactInvite(openFreshChannel: true),
                      icon: const Icon(Icons.bolt, size: 16),
                      label: const Text('Einladung + neuer Chat'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _busy ? null : _showInviteContactDialog,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Kontakt hinzufügen & Prüfcode prüfen'),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: contacts.isEmpty
              ? const Center(
                  child: Text('Noch keine Kontakte gespeichert.'),
                )
              : ListView.builder(
                  itemCount: contacts.length,
                  itemBuilder: (_, idx) {
                    final c = contacts[idx];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  c.verified
                                      ? Icons.verified_user
                                      : Icons.shield_outlined,
                                  color: c.verified
                                      ? MysticPalette.astralCyan
                                      : MysticPalette.emberGold,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    c.alias,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          await _contactStore
                                              .removeContact(c.id);
                                          if (mounted) setState(() {});
                                        },
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: MysticPalette.crimsonRune,
                                  ),
                                  tooltip: 'Kontakt entfernen',
                                ),
                              ],
                            ),
                            Text('Prüfcode: ${c.safetyCode}'),
                            if (_showTechnicalDetails)
                              SelectableText(
                                'Fingerprint: ${c.fingerprint}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          await _contactStore.setVerified(
                                            c.id,
                                            !c.verified,
                                          );
                                          if (mounted) setState(() {});
                                        },
                                  icon: Icon(
                                    c.verified
                                        ? Icons.check_circle
                                        : Icons.verified,
                                    size: 16,
                                  ),
                                  label: Text(
                                    c.verified
                                        ? 'Geprüft'
                                        : 'Als geprüft markieren',
                                  ),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _busy
                                      ? null
                                      : () => _openChannel(forContactId: c.id),
                                  icon: const Icon(Icons.add_link, size: 16),
                                  label: const Text('Chat öffnen'),
                                ),
                                if (c.lastChannelInvite != null)
                                  FilledButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _joinWithInvitePayload(
                                              c.lastChannelInvite!,
                                            ),
                                    icon: const Icon(Icons.login, size: 16),
                                    label: const Text('Chat beitreten'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildDashboard(bool hasSession) {
    final contacts = _contactStore.contacts;
    final verifiedCount = contacts.where((contact) => contact.verified).length;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(
          'Übersicht',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 4),
        Text(
          'Dein geschützter Schatten-Raum',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: MysticPalette.mist,
              ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _DashboardStatusCard(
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
              child: _DashboardStatusCard(
                icon: Icons.people_outline_rounded,
                label: 'Kontakte',
                value: '$verifiedCount/${contacts.length}',
                accent: MysticPalette.emberGold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Aktueller Schutz',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                const _ProtectionRow(
                  icon: Icons.shield_outlined,
                  label: 'Hybrid-Verschlüsselung',
                  value: 'Aktiv',
                ),
                const SizedBox(height: 8),
                _ProtectionRow(
                  icon: Icons.timer_outlined,
                  label: 'Bildschirmschoner',
                  value: '${widget.inactivityThresholdSecs}s',
                ),
                const SizedBox(height: 8),
                _ProtectionRow(
                  icon: Icons.autorenew_rounded,
                  label: 'Epoch-Rotation',
                  value: _rotateOnSend ? 'Aktiv' : 'Aus',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () {
                  setState(() => _selectedSection = 1);
                },
          icon: const Icon(Icons.add_comment_rounded),
          label: const Text('Geschützten Chat öffnen'),
        ),
      ],
    );
  }

  Widget _buildSettingsTab() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(
          'Einstellungen',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.autorenew_rounded),
                title: const Text('Epoch-Rotation'),
                subtitle: const Text('Schlüsselwechsel vor jeder Nachricht'),
                value: _rotateOnSend,
                onChanged: _busy
                    ? null
                    : (value) {
                        _touchActivity();
                        setState(() => _rotateOnSend = value);
                      },
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.code_rounded),
                title: const Text('Technische Details'),
                subtitle:
                    const Text('Krypto- und Sessioninformationen anzeigen'),
                value: _showTechnicalDetails,
                onChanged: (value) {
                  _touchActivity();
                  setState(() => _showTechnicalDetails = value);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(
              Icons.timer_off_outlined,
              color: MysticPalette.crimsonRune,
            ),
            title: const Text('Bildschirmschoner testen'),
            subtitle: Text(
              'Passwort erforderlich · nach ${widget.inactivityThresholdSecs} Sekunden Inaktivität',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _busy ? null : _simulateScreenSaver,
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(
              Icons.lock_outline_rounded,
              color: MysticPalette.emberGold,
            ),
            title: const Text('Tresor sperren'),
            subtitle: const Text(
                'Real-Modus verlassen und Daten aus dem RAM entfernen'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _busy ? null : _lockRealMode,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasSession = _encryptedSession != null;
    final contactCount = _contactStore.contacts.length;
    final titles = <int, String>{
      0: 'Dashboard',
      1: 'Sicherer Chat',
      2: 'Kontakte',
      3: 'Einstellungen',
    };

    return PopScope(
      canPop: _isLocked ||
          (!_isScreenSaverVisible && !_screenSaverSetupBlocksScreen),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _touchActivity(),
        onPointerMove: (_) => _touchActivity(),
        onPointerSignal: (_) => _touchActivity(),
        child: Focus(
          onKeyEvent: (_, event) => _recordKeyboardActivity(event),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Scaffold(
                appBar: ShadowAppBar(
                  title: titles[_selectedSection]!,
                  subtitle: 'Privatsphäre aktiv · Selbstlöschend',
                  hasActiveChannel: hasSession,
                  rotateOnSend: _rotateOnSend,
                  busy: _busy,
                  onAction: _handleMenuAction,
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
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: IndexedStack(
                      index: _selectedSection,
                      children: [
                        _buildDashboard(hasSession),
                        _buildChatTab(hasSession),
                        _buildContactsTab(),
                        _buildSettingsTab(),
                      ],
                    ),
                  ),
                ),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _selectedSection,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  onDestinationSelected: (index) {
                    _touchActivity();
                    setState(() => _selectedSection = index);
                  },
                  destinations: [
                    const NavigationDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard_rounded),
                      label: 'Dashboard',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      selectedIcon: const Icon(Icons.chat_bubble_rounded),
                      label: hasSession ? 'Chat aktiv' : 'Chat',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.people_outline_rounded),
                      selectedIcon: const Icon(Icons.people_rounded),
                      label:
                          'Kontakte${contactCount > 0 ? ' ($contactCount)' : ''}',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings_rounded),
                      label: 'Einstellungen',
                    ),
                  ],
                ),
              ),
              if (_screenSaverSetupBlocksScreen)
                _buildScreenSaverSetupOverlay(),
            ],
          ),
        ),
      ),
    );
  }
}
