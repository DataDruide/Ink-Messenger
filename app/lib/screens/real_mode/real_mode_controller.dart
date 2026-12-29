import 'dart:async';

import 'package:clock/clock.dart';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/conversation_models.dart';
import '../../services/backend_auth_client.dart';
import '../../services/biometric_auth_service.dart';
import '../../services/contact_store.dart';
import '../../services/group_store.dart';
import '../../services/privacy_bridge.dart';
import '../../services/privacy_controller.dart';
import '../../services/relay_client.dart';
import '../../services/screen_protection_service.dart';
import '../../services/vault_bridge.dart';
import '../../theme/mystic_theme.dart';
import '../../widgets/app_dialogs.dart';
import '../../widgets/shadow_app_bar.dart';
import 'chat_helpers.dart';
import 'settings_screen.dart';

class RealModeController extends ChangeNotifier {
  final StatefulWidget widget;
  final VoidCallback onLock;
  final BuildContext context;

  late final RelayClient _relay;
  late final ContactStore _contactStore;
  late final GroupStore _groupStore;
  final BackendAuthClient _backendAuth = BackendAuthClient();
  late final VaultController _controller;

  StreamSubscription<DecodedRelayFrame>? _frameSub;
  EncryptedRelaySession? _encryptedSession;
  VaultV3Session? _v3Session;
  Future<void>? _v3SessionCloseFuture;
  Timer? _screenSaverTimer;
  OverlayEntry? _screenSaverOverlayEntry;

  DateTime _lastActivityAt = clock.now().toUtc();
  DateTime? _backgroundStartedAt;

  final TextEditingController messageController = TextEditingController();
  final TextEditingController aliasController = TextEditingController();
  final TextEditingController screenSaverPasswordController =
      TextEditingController();
  final TextEditingController screenSaverConfirmationController =
      TextEditingController();
  final TextEditingController screenSaverUnlockController =
      TextEditingController();

  final ListQueue<ChatMessage> _feedItems = ListQueue<ChatMessage>();
  final LinkedHashSet<String> _seenDigests = LinkedHashSet<String>();

  bool busy = false;
  bool rotateOnSend = true;
  bool showTechnicalDetails = false;
  bool screenshotProtection = true;
  bool _screenshotProtectionUpdateInProgress = false;
  int selfDestructSeconds = 0;
  int screensaverTimeoutSeconds = 120;
  bool biometricUnlock = false;
  bool disableLinkPreviews = true;
  bool readReceipts = false;
  bool typingIndicators = false;
  bool hideOnlineStatus = true;
  bool minimizeMetadata = true;
  final ScreenProtectionService _screenProtection = ScreenProtectionService();
  final BiometricAuthService _biometricAuth = BiometricAuthService();
  late final BiometricPreferenceStore _biometricPrefs =
      MemoryBiometricPreferenceStore();
  int selectedSection = 0;
  bool isLocked = false;
  bool isScreenSaverVisible = false;
  bool isLoadingVerifier = false;
  bool needsScreenSaverSetup = true;
  bool isSavingScreenSaver = false;
  bool isVerifyingScreenSaver = false;
  bool contactsReady = false;
  bool groupsReady = false;
  String? groupStoreError;
  bool backendRegistrationInProgress = false;
  String backendRegistrationStatus = 'Noch nicht registriert';
  bool _disposed = false;
  String? screenSaverVerifier;
  String? screenSaverError;
  String? screenSaverLoadError;

  RealModeController(
      {required this.widget, required this.onLock, required this.context}) {
    _controller = (widget as dynamic).controller ?? VaultBridge();
    _v3Session = (widget as dynamic).v3Session as VaultV3Session?;
    _relay = (widget as dynamic).relayClient ?? RelayClient();
    final realPin = (widget as dynamic).realPin as String?;
    _contactStore =
        (widget as dynamic).contactStore ?? ContactStore(vaultPin: realPin);
    _groupStore =
        (widget as dynamic).groupStore ?? GroupStore(vaultPin: realPin);
    unawaited(_bootstrap());
  }

  Future<void> _closeOwnedV3Session() {
    final session = _v3Session;
    if (session == null || session.isClosed) {
      _v3Session = null;
      return Future<void>.value();
    }

    final pending = _v3SessionCloseFuture;
    if (pending != null) return pending;

    final controller = _controller;
    if (controller is! VaultV3SessionCloser) {
      return Future<void>.error(
        StateError(
          'Der Controller kann die eigene V3-Session nicht schließen.',
        ),
      );
    }

    final closer = controller as VaultV3SessionCloser;

    late final Future<void> closeFuture;
    closeFuture = closer.closeV3Session(session).then((_) {
      if (identical(_v3Session, session)) {
        _v3Session = null;
      }
    }).whenComplete(() {
      if (identical(_v3SessionCloseFuture, closeFuture)) {
        _v3SessionCloseFuture = null;
      }
    });

    _v3SessionCloseFuture = closeFuture;
    return closeFuture;
  }

  ContactStore get contactStore => _contactStore;
  GroupStore get groupStore => _groupStore;
  bool get hasSession => _encryptedSession != null;
  bool get isReady => _encryptedSession?.isReady ?? false;
  List<ChatMessage> get feedItems => _feedItems.toList(growable: false);
  int get verifiedCount =>
      _contactStore.contacts.where((c) => c.verified).length;
  bool get screenSaverSetupBlocksScreen =>
      isLoadingVerifier ||
      needsScreenSaverSetup ||
      screenSaverLoadError != null;
  bool get isNumericScreenSaver =>
      screenSaverVerifier?.startsWith('numeric-v1:') ?? false;
  bool get canPop =>
      isLocked || (!isScreenSaverVisible && !screenSaverSetupBlocksScreen);
  String get currentTitle => [
        'Dashboard',
        'Sicherer Chat',
        'Kontakte',
        'Einstellungen'
      ][selectedSection];
  String get mySafetyCode => VaultContact(
          id: 'self',
          alias: aliasController.text,
          fingerprint: _contactStore.localFingerprint,
          verified: true,
          updatedAtUnixSecs: 0)
      .safetyCode;

  Future<void> _bootstrap() async {
    // Die dauerhafte Benutzereinstellung ist maßgeblich für den
    // normalen Laufzeitmodus. Panic Mode bleibt davon getrennt.
    screenshotProtection = await _screenProtection.loadScreenshotProtection();

    if (_disposed) return;

    try {
      await PrivacyController.instance.setSecureMode(screenshotProtection);
    } catch (error) {
      if (!_disposed) {
        screenSaverLoadError =
            'Geräteschutz konnte nicht aktiviert werden: $error';
        notifyListeners();
      }
      return;
    }

    if (_disposed) return;

    try {
      screensaverTimeoutSeconds = await PrivacyBridge.loadScreensaverTimeout();
    } catch (error) {
      if (!_disposed) {
        screenSaverLoadError =
            'Inaktivitäts-Timeout konnte nicht geladen werden: $error';
        notifyListeners();
      }
      return;
    }

    if (_disposed) return;

    // Der Screensaver-Verifier wird früh geladen. Die Lifecycle-Prüfung
    // darf nicht auf die Initialisierung von Kontakten oder Gruppen warten.
    await loadScreenSaverVerifier();

    if (_disposed) return;

    try {
      await _loadSavedAlias();
    } catch (_) {}
    try {
      await _initRealContacts();
    } catch (_) {}

    // Gruppenmetadaten unabhängig vom 1:1-Chat initialisieren.
    // Ein Fehler hier darf den normalen Messenger nicht blockieren.
    await _initGroupStore();
  }

  Future<File> _aliasFile() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'profile_alias.txt'));
  }

  Future<void> _loadSavedAlias() async {
    final file = await _aliasFile();
    if (!await file.exists()) return;
    final saved = (await file.readAsString()).trim();
    if (saved.isNotEmpty && !_disposed) {
      aliasController.text = saved;
      notifyListeners();
    }
  }

  Future<void> updateAlias(String nextAlias) async {
    final cleaned = nextAlias.trim();
    if (cleaned.isEmpty) return;
    aliasController.text = cleaned;
    try {
      final file = await _aliasFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(cleaned, flush: true);
    } catch (_) {}
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> _initRealContacts() async {
    try {
      await _contactStore.unlockForRealMode();
      if (_disposed) return;
      var seed = await PrivacyBridge.loadIdentitySeed();
      if (_disposed) return;
      seed ??= await PrivacyBridge.createIdentitySeed();
      if (_disposed) return;
      _contactStore.setIdentitySeed(seed);
      contactsReady = true;
    } catch (_) {
      if (_disposed) return;
      contactsReady = false;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _initGroupStore() async {
    if (_disposed || !contactsReady) {
      _groupStore.lock();
      groupsReady = false;
      return;
    }

    try {
      await _groupStore.unlockForRealMode();
      if (_disposed) {
        _groupStore.lock();
        return;
      }
      groupsReady = true;
      groupStoreError = null;
    } catch (_) {
      _groupStore.lock();
      groupsReady = false;
      groupStoreError = 'Gruppenspeicher konnte nicht sicher geöffnet werden.';
    }

    if (!_disposed) notifyListeners();
  }

  Future<void> _syncScreenProtection() async {
    try {
      await PrivacyController.instance.setSecureMode(screenshotProtection);
    } catch (error) {
      if (!_disposed && kDebugMode) {
        debugPrint('Geräteschutz beim Resume fehlgeschlagen: $error');
      }
    }
  }

  void syncScreenProtectionOnResume() {
    unawaited(_syncScreenProtection());
  }

  Future<void> _handleScreenshotProtectionChanged(bool enabled) async {
    if (_disposed ||
        _screenshotProtectionUpdateInProgress ||
        enabled == screenshotProtection) {
      return;
    }

    _screenshotProtectionUpdateInProgress = true;
    final previous = screenshotProtection;

    try {
      final stored = await _screenProtection.storeScreenshotProtection(
        enabled,
      );

      if (!stored) {
        throw StateError(
            'Screenshot-Einstellung konnte nicht gespeichert werden.');
      }

      await PrivacyController.instance.setSecureMode(enabled);

      if (_disposed) return;

      screenshotProtection = enabled;
      notifyListeners();
    } catch (error) {
      // Persistente Einstellung und Laufzeitmodus auf den vorherigen
      // Zustand zurücksetzen. Beide Rücksetzungen sind Best Effort.
      await _screenProtection.storeScreenshotProtection(previous);

      try {
        await PrivacyController.instance.setSecureMode(previous);
      } catch (_) {}

      if (!_disposed && context.mounted) {
        await AppDialogs.showMessage(
          context,
          title: 'Einstellung nicht übernommen',
          message:
              'Der Screenshot-Schutz konnte nicht zuverlässig geändert werden. '
              'Die bisherige Einstellung bleibt aktiv.',
          tone: AppDialogTone.error,
        );
      }

      if (kDebugMode) {
        debugPrint('Screenshot-Einstellung fehlgeschlagen: $error');
      }
    } finally {
      _screenshotProtectionUpdateInProgress = false;
    }
  }

  void handleAppLifecycleState(AppLifecycleState state) {
    if (_disposed || isLocked) return;

    if (state != AppLifecycleState.resumed) {
      // Mehrere Lifecycle-Wechsel dürfen den Start nicht zurücksetzen.
      _backgroundStartedAt ??= clock.now().toUtc();

      _screenSaverTimer?.cancel();
      _screenSaverTimer = null;
      return;
    }

    _backgroundStartedAt = null;
    syncScreenProtectionOnResume();
    unawaited(_enforceInactivityOnResume());
  }

  Future<void> _enforceInactivityOnResume() async {
    if (_disposed || isLocked) return;

    final timeoutSeconds = screensaverTimeoutSeconds;
    if (timeoutSeconds <= 0) {
      _scheduleScreenSaver();
      return;
    }

    var inactiveFor = clock.now().toUtc().difference(_lastActivityAt);
    if (inactiveFor.isNegative) {
      inactiveFor = Duration.zero;
    }

    if (inactiveFor >= Duration(seconds: timeoutSeconds)) {
      await lockRealMode();
      return;
    }

    _scheduleScreenSaver();
  }

  @override
  void dispose() {
    _disposed = true;
    _groupStore.lock();
    groupsReady = false;
    _backendAuth.dispose();
    _screenSaverTimer?.cancel();
    _frameSub?.cancel();
    unawaited(
      _closeOwnedV3Session().catchError((Object error) {
        if (kDebugMode) {
          debugPrint(
            'Eigene V3-Session konnte beim Beenden nicht '
            'geschlossen werden: $error',
          );
        }
      }),
    );
    final activeSession = _encryptedSession;
    _encryptedSession = null;
    if (activeSession != null) {
      _relay.forgetSession(activeSession.session.channelId);
      activeSession.close();
    }
    aliasController.dispose();
    screenSaverPasswordController.dispose();
    screenSaverConfirmationController.dispose();
    screenSaverUnlockController.dispose();
    super.dispose();
  }

  void touchActivity() {
    if (isScreenSaverVisible || isLocked || _disposed) return;

    _lastActivityAt = clock.now().toUtc();
    _scheduleScreenSaver();
  }

  Future<void> createGroupConversation({
    required String name,
    required List<String> memberContactIds,
  }) async {
    if (_disposed || !groupsReady || !_groupStore.isUnlocked) {
      return;
    }

    final cleanName = name.trim();
    final selectedIds = memberContactIds.toSet();

    if (cleanName.isEmpty || cleanName.length > 48) {
      return;
    }

    final verifiedIds = _contactStore.contacts
        .where(isSignalVerifiedContact)
        .map((contact) => contact.id)
        .toSet();

    if (selectedIds.length < 2 || !verifiedIds.containsAll(selectedIds)) {
      if (!_disposed && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Eine Gruppe benötigt mindestens zwei aktuell verifizierte Kontakte.',
            ),
          ),
        );
      }
      return;
    }

    final random = math.Random.secure();
    final id = List<int>.generate(16, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final now = clock.now().toUtc().millisecondsSinceEpoch ~/ 1000;

    final group = GroupConversation(
      id: id,
      name: cleanName,
      memberContactIds: selectedIds.toList(growable: false),
      createdAtUnixSecs: now,
      updatedAtUnixSecs: now,
      mlsEpoch: 0,
      lifecycle: GroupLifecycle.awaitingMls,
    );

    try {
      await _groupStore.addOrUpdate(group);
      if (_disposed) return;

      notifyListeners();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Gruppe "$cleanName" lokal gespeichert. MLS steht noch aus.'),
          ),
        );
      }
    } catch (_) {
      if (!_disposed && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gruppe konnte nicht sicher gespeichert werden.'),
          ),
        );
      }
    }
  }

  void setSection(int index) {
    selectedSection = index;
    notifyListeners();
  }

  void recordKeyboardActivity(KeyEvent event) {
    if (event is KeyDownEvent) touchActivity();
  }

  void _scheduleScreenSaver() {
    _screenSaverTimer?.cancel();
    _screenSaverTimer = null;

    if (_disposed ||
        isLocked ||
        isScreenSaverVisible ||
        _backgroundStartedAt != null ||
        screenSaverSetupBlocksScreen ||
        screenSaverVerifier == null ||
        screensaverTimeoutSeconds <= 0) {
      return;
    }

    var inactiveFor = clock.now().toUtc().difference(_lastActivityAt);
    if (inactiveFor.isNegative) {
      inactiveFor = Duration.zero;
    }

    final remaining =
        Duration(seconds: screensaverTimeoutSeconds) - inactiveFor;

    if (remaining <= Duration.zero) {
      _showScreenSaver();
      return;
    }

    _screenSaverTimer = Timer(remaining, () {
      if (_disposed || isLocked || _backgroundStartedAt != null) return;
      _showScreenSaver();
    });
  }

  Future<void> loadScreenSaverVerifier() async {
    if (_disposed) return;
    isLoadingVerifier = true;
    screenSaverLoadError = null;
    notifyListeners();
    try {
      final verifier = await _controller.loadScreenSaverVerifier();
      if (_disposed) return;
      if (verifier != null && verifier.isEmpty) {
        throw StateError('Verifier leer');
      }
      screenSaverVerifier = verifier;
      needsScreenSaverSetup = verifier == null;
      isLoadingVerifier = false;
      screenSaverLoadError = null;
      _scheduleScreenSaver();
    } catch (e) {
      if (_disposed) return;
      isLoadingVerifier = false;
      screenSaverLoadError = 'Fehler: $e';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> saveScreenSaverPassword() async {
    final pwd = screenSaverPasswordController.text;
    final conf = screenSaverConfirmationController.text;
    if (!RegExp(r'^[0-9]{6,12}$').hasMatch(pwd)) {
      screenSaverError = 'Verwende 6 bis 12 Ziffern (0-9).';
      notifyListeners();
      return;
    }
    if (pwd != conf) {
      screenSaverError = 'Die Passwörter stimmen nicht überein.';
      notifyListeners();
      return;
    }
    isSavingScreenSaver = true;
    screenSaverError = null;
    notifyListeners();
    try {
      final v = await _controller.hashScreenSaverPassword(pwd);
      await _controller.storeScreenSaverVerifier(v);
      screenSaverVerifier = v;
      needsScreenSaverSetup = false;
      screenSaverError = null;
      _scheduleScreenSaver();
    } catch (e) {
      screenSaverError = 'Fehler: $e';
    } finally {
      if (!_disposed) {
        screenSaverPasswordController.clear();
        screenSaverConfirmationController.clear();
        isSavingScreenSaver = false;
        notifyListeners();
      }
    }
  }

  Future<void> unlockScreenSaver() async {
    final pwd = screenSaverUnlockController.text;
    final v = screenSaverVerifier;
    if (pwd.isEmpty || v == null || isVerifyingScreenSaver) return;
    isVerifyingScreenSaver = true;
    screenSaverError = null;
    notifyListeners();
    try {
      final ok = await _controller.verifyScreenSaverPassword(pwd, v);
      if (ok) {
        isScreenSaverVisible = false;
        _screenSaverOverlayEntry?.remove();
        _screenSaverOverlayEntry = null;

        // Erfolgreicher Unlock beginnt einen neuen Inaktivitätszeitraum.
        _lastActivityAt = clock.now().toUtc();
        _scheduleScreenSaver();
      } else {
        screenSaverError = 'Das Passwort ist falsch.';
      }
    } catch (e) {
      screenSaverError = 'Fehler: $e';
    } finally {
      if (!_disposed) {
        screenSaverUnlockController.clear();
        isVerifyingScreenSaver = false;
        notifyListeners();
      }
    }
  }

  void _showScreenSaver() {
    if (isScreenSaverVisible || screenSaverVerifier == null) return;
    _screenSaverTimer?.cancel();
    screenSaverUnlockController.clear();
    isScreenSaverVisible = true;
    screenSaverError = null;
    notifyListeners();
  }

  bool isSignalVerifiedContact(VaultContact c) =>
      c.verified && RegExp(r'^[A-Fa-f0-9]{66}$').hasMatch(c.signalIdentityKey);

  Future<void> openChannel({String? forContactId}) async {
    touchActivity();
    if (kDebugMode) {
      debugPrint('[openChannel] Start: forContactId=<redacted>');
    }
    var contact = forContactId == null
        ? await _chooseVerifiedContact()
        : _findContact(forContactId);
    if (kDebugMode) {
      debugPrint(
          '[openChannel] contact=$contact (id=${contact?.id}, signalKey=${(contact?.signalIdentityKey.length ?? 0) >= 10 ? contact!.signalIdentityKey.substring(0, 10) : (contact?.signalIdentityKey ?? '')}...)');
    }

    if (contact == null) {
      if (kDebugMode) {
        debugPrint('[openChannel] ABBRUCH: contact ist null');
      }
      if (!_disposed && context.mounted) {
        await AppDialogs.showMessage(context,
            title: 'Kein Kontakt',
            message:
                'Du hast keinen verifizierten Kontakt. Bitte füge zuerst einen Kontakt hinzu.',
            tone: AppDialogTone.warning);
      }
      return;
    }
    if (!isSignalVerifiedContact(contact)) {
      if (kDebugMode) {
        debugPrint(
            '[openChannel] ABBRUCH: contact ist nicht verifiziert. signalKey=${contact.signalIdentityKey}');
      }
      if (!_disposed && context.mounted) {
        await AppDialogs.showMessage(context,
            title: 'Kontakt nicht verifiziert',
            message: 'Der Kontakt hat keinen gültigen Signal-Schlüssel.',
            tone: AppDialogTone.error);
      }
      return;
    }
    final seed = _contactStore.identitySeed;
    if (seed == null || seed.isEmpty) {
      if (kDebugMode) {
        debugPrint('[openChannel] ABBRUCH: identitySeed missing');
      }
      if (!_disposed && context.mounted) {
        await AppDialogs.showMessage(context,
            title: 'Geräteidentität fehlt',
            message: 'Die sichere Geräteidentität ist nicht verfügbar.',
            tone: AppDialogTone.error);
      }
      return;
    }
    if (kDebugMode) {
      debugPrint('[openChannel] Alle Checks OK, starte createChannel...');
    }
    busy = true;
    notifyListeners();
    EphemeralChannelSession? session;
    final peerIdentity = _signalBytes(contact);
    try {
      if (kDebugMode) {
        debugPrint('[openChannel] Rufe createChannel auf...');
      }
      session = await _relay.createChannel(
        ttlSeconds: 900,
        identitySeed: seed,
        expectedPeerIdentity: peerIdentity,
      );

      if (_disposed) {
        session.dispose();
        _relay.forgetSession(session.channelId);
        return;
      }

      if (kDebugMode) {
        debugPrint(
            '[openChannel] createChannel erfolgreich: channelId=${session.channelId}');
      }
      final chatInvite = session.encodeInvitePayload();
      await _contactStore.attachChannelInvite(contact.id, chatInvite);
      await Clipboard.setData(ClipboardData(text: chatInvite));
      if (kDebugMode) {
        debugPrint(
            '[openChannel] Chat-Invite kopiert: ${chatInvite.length} Zeichen');
      }
      if (!_disposed && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Einladung kopiert – teile sie mit deinem Kontakt.'),
            duration: Duration(seconds: 4),
          ),
        );
      }
      if (kDebugMode) {
        debugPrint(
            '[openChannel] attachChannelInvite erfolgreich, rufe _attachSession auf...');
      }
      await _attachSession(session);
      if (kDebugMode) {
        debugPrint('[openChannel] _attachSession abgeschlossen.');
      }
      selectedSection = 1;
    } catch (e) {
      session?.dispose();
      _relay.forgetSession(session?.channelId ?? '');
      final ctx = context;
      if (!_disposed && ctx.mounted) {
        await AppDialogs.showMessage(
          ctx,
          title: 'Fehler',
          message: 'Chat konnte nicht gestartet werden: $e',
          tone: AppDialogTone.error,
        );
      }
    } finally {
      peerIdentity.fillRange(0, peerIdentity.length, 0);
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> _attachSession(EphemeralChannelSession session) async {
    await _shutdownSession();

    if (_disposed) {
      session.dispose();
      return;
    }

    if (kDebugMode) {
      debugPrint(
          '[attachSession] Öffne EncryptedRelaySession für channelId=${session.channelId}');
    }

    final EncryptedRelaySession enc;
    try {
      enc = await _relay.openEncryptedSession(session);
    } catch (_) {
      session.dispose();
      _relay.forgetSession(session.channelId);
      rethrow;
    }

    if (_disposed) {
      await enc.close();
      _relay.forgetSession(session.channelId);
      return;
    }

    if (kDebugMode) {
      debugPrint(
          '[attachSession] EncryptedRelaySession geöffnet, registriere Listener...');
    }

    _frameSub = enc.incomingFrames.listen((frame) {
      try {
        final digest = '${frame.aad}|${base64Encode(frame.payload)}';

        if (!_seenDigests.add(digest)) return;

        if (_seenDigests.length > 2048) {
          _seenDigests.remove(_seenDigests.first);
        }

        final messageText = frame.payloadAsText;

        _feedItems.addFirst(
          ChatMessage(
            text: messageText,
            aad: frame.aad,
            isOutgoing: false,
          ),
        );

        while (_feedItems.length > 500) {
          _feedItems.removeLast();
        }

        if (!_disposed) {
          notifyListeners();
        }
      } finally {
        frame.dispose();
      }
    }, onError: (Object error, StackTrace stackTrace) {
      if (kDebugMode) {
        debugPrint('[frameSub] Stream-Fehler abgefangen: <redacted>');
      }
      unawaited(_handleSessionDisconnect(enc, reason: 'error: $error'));
    }, onDone: () {
      if (kDebugMode) {
        debugPrint(
            '[frameSub] Stream beendet (onDone) für channel=<redacted>nc.session.channelId}.');
      }
      unawaited(_handleSessionDisconnect(enc, reason: 'done'));
    });

    _encryptedSession = enc;
    notifyListeners();
    unawaited(_completeHandshake(enc));
  }

  Future<void> _completeHandshake(EncryptedRelaySession session) async {
    try {
      if (kDebugMode) {
        debugPrint('[completeHandshake] Starte Handshake...');
      }
      await session.establishHandshake(
          timeout: Duration(seconds: session.session.ttlSeconds));
      if (kDebugMode) {
        debugPrint(
            '[completeHandshake] Handshake erfolgreich abgeschlossen (isReady=${session.isReady}, channel=${session.session.channelId}).');
      }
      if (!_disposed && identical(_encryptedSession, session)) {
        notifyListeners();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[completeHandshake] Handshake fehlgeschlagen: <redacted>');
      }
      await session.close();
      _relay.forgetSession(session.session.channelId);

      if (!identical(_encryptedSession, session)) return;

      _encryptedSession = null;
      final failedFrameSub = _frameSub;
      _frameSub = null;
      await failedFrameSub?.cancel();

      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  Future<void> sendMessage() async {
    final enc = _encryptedSession;
    final text = messageController.text.trim();
    if (enc == null || text.isEmpty || !enc.isReady) {
      if (kDebugMode) {
        debugPrint(
            '[sendMessage] Abbruch: enc=<redacted>nc != null}, empty=${text.isEmpty}, isReady=<redacted>nc?.isReady}');
      }
      return;
    }
    busy = true;
    notifyListeners();
    try {
      final socket = enc.ws;
      if (socket == null || !enc.isSocketOpen) {
        throw StateError(
            'Relay-WebSocket ist nicht mehr offen (bitte Kanal neu verbinden).');
      }
      final bytes = Uint8List.fromList(utf8.encode(text));
      final framed = enc.buildFramedPayload(bytes, rotate: rotateOnSend);
      enc.rememberOutgoingFrame(framed);
      if (kDebugMode) {
        debugPrint(
            '[sendMessage] Sende Frame (${framed.length} Bytes) auf channel=<redacted>nc.session.channelId}');
      }
      socket.add(framed);
      final aad = '${enc.session.channelId}:epoch=${enc.frameCounter}';
      final digest = '$aad|${base64Encode(bytes)}';
      if (_seenDigests.add(digest)) {
        _feedItems
            .addFirst(ChatMessage(text: text, aad: aad, isOutgoing: true));
        while (_feedItems.length > 500) {
          _feedItems.removeLast();
        }
      }
      messageController.clear();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Nachricht konnte nicht gesendet werden: $e')),
        );
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _handleSessionDisconnect(
    EncryptedRelaySession enc, {
    required String reason,
  }) async {
    if (!identical(_encryptedSession, enc)) return;
    _encryptedSession = null;
    final sub = _frameSub;
    _frameSub = null;
    await sub?.cancel();
    try {
      await enc.close();
      _relay.forgetSession(enc.session.channelId);
    } catch (_) {}
    if (kDebugMode) {
      debugPrint(
          '[session] Session getrennt ($reason), Verlauf bleibt erhalten.');
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> _shutdownSession() async {
    _screenSaverTimer?.cancel();
    await _frameSub?.cancel();
    _frameSub = null;
    final s = _encryptedSession;
    _encryptedSession = null;
    if (s != null) {
      try {
        await s.close();
        _relay.forgetSession(s.session.channelId);
      } catch (_) {}
    }
    _seenDigests.clear();
    _feedItems.clear();
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<VaultContact?> _chooseVerifiedContact() async {
    final contacts =
        _contactStore.contacts.where(isSignalVerifiedContact).toList();
    if (contacts.isEmpty) return null;
    return showDialog<VaultContact>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kontakt auswählen'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: contacts
                .map((c) => ListTile(
                      title: Text(c.alias),
                      subtitle: Text(c.safetyCode),
                      onTap: () => Navigator.pop(ctx, c),
                    ))
                .toList(),
          ),
        ),
      ),
    );
  }

  VaultContact? _findContact(String? id) {
    if (id == null) return null;
    for (final c in _contactStore.contacts) {
      if (c.id == id) return c;
    }
    return null;
  }

  Uint8List _signalBytes(VaultContact c) {
    final v = c.signalIdentityKey;
    return Uint8List.fromList([
      for (var i = 0; i < v.length; i += 2)
        int.parse(v.substring(i, i + 2), radix: 16)
    ]);
  }

  Future<void> showJoinChannelDialog() async {
    touchActivity();
    if (_disposed || !context.mounted) return;
    final payloadController = TextEditingController();
    String? payload;
    try {
      payload = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kanal per Einladung beitreten'),
          content: TextField(
            controller: payloadController,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Invite-Payload',
              hintText: 'Einladungs-Code oder Payload einfügen',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF7A00),
                foregroundColor: const Color(0xFF1A0D00),
              ),
              onPressed: () {
                final value = payloadController.text.trim();
                Navigator.pop(ctx, value);
              },
              child: const Text('Beitreten'),
            ),
          ],
        ),
      );
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        payloadController.dispose();
      });
    }
    if (payload != null && payload.isNotEmpty) {
      await joinWithInvitePayload(payload);
    }
  }

  String _normalizeOriginForCompare(String? raw) {
    if (raw == null) return '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) {
      return trimmed.replaceAll(RegExp(r'/+$'), '').toLowerCase();
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final defaultPort = (scheme == 'https' && uri.port == 443) ||
        (scheme == 'http' && uri.port == 80);
    final portPart = (uri.hasPort && !defaultPort) ? ':${uri.port}' : '';
    return '$scheme://$host$portPart';
  }

  Future<bool> _confirmInviteRelay(
    String origin, {
    String? configuredOrigin,
  }) async {
    if (_disposed || !context.mounted) return false;

    final normalizedConfigured = _normalizeOriginForCompare(configuredOrigin);
    final isForeignRelay =
        normalizedConfigured.isNotEmpty && normalizedConfigured != origin;
    final displayedOrigin = origin;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(
              isForeignRelay
                  ? 'Fremdes Relay bestätigen'
                  : 'Relay-Beitritt bestätigen',
            ),
            content: Text(
              isForeignRelay
                  ? 'Diese Einladung verwendet ein abweichendes Relay:\n\n'
                      '$displayedOrigin\n\n'
                      'Der Relay-Betreiber kann deine IP-Adresse sowie '
                      'Verbindungszeitpunkte und Verkehrsdaten erkennen und '
                      'die Verbindung blockieren. Die Ende-zu-Ende-verschlüsselten '
                      'Nachrichteninhalte kann er dadurch nicht lesen.\n\n'
                      'Möchtest du diesem Relay für diesen Beitritt vertrauen?'
                  : 'Diese Einladung verwendet dein konfiguriertes Relay:\n\n'
                      '$displayedOrigin\n\n'
                      'Der Relay-Betreiber kann deine IP-Adresse sowie '
                      'Verbindungszeitpunkte und Verkehrsdaten erkennen und '
                      'die Verbindung blockieren. Die Ende-zu-Ende-verschlüsselten '
                      'Nachrichteninhalte kann er dadurch nicht lesen.\n\n'
                      'Möchtest du diesem Relay für diesen Beitritt vertrauen?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Relay bestätigen & beitreten'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> joinWithInvitePayload(String payload,
      {VaultContact? contact}) async {
    touchActivity();
    final target = contact ?? await _chooseVerifiedContact();
    if (target == null || !isSignalVerifiedContact(target)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('Bitte zuerst einen verifizierten Kontakt auswählen.')),
        );
      }
      return;
    }
    final seed = _contactStore.identitySeed;
    if (seed == null || seed.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Keine Identity-Seed im Vault vorhanden.')),
        );
      }
      return;
    }
    // Relay-Origin vor der Sitzungserzeugung validieren und ausdrücklich
    // bestätigen lassen. Bis zur Zustimmung findet kein Netzwerkzugriff statt.
    try {
      final relayOrigin = RelayClient.inviteRelayOrigin(
        payload,
        baseUrl: _relay.baseUrl,
      );
      final confirmed = await _confirmInviteRelay(
        relayOrigin,
        configuredOrigin: _relay.baseUrl,
      );
      if (!confirmed || _disposed || !context.mounted) return;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Einladung ungültig: $e')),
        );
      }
      return;
    }

    busy = true;
    notifyListeners();
    try {
      final peerIdentity = _signalBytes(target);
      late final EphemeralChannelSession session;
      try {
        session = _relay.joinFromInvite(
          payload,
          identitySeed: seed,
          expectedPeerIdentity: peerIdentity,
        );
      } finally {
        // joinFromInvite/fromInvitePayload erstellt eine eigene Kopie.
        peerIdentity.fillRange(0, peerIdentity.length, 0);
      }

      await _attachSession(session);
      selectedSection = 1;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Beitritt fehlgeschlagen: $e')),
        );
      }
    } finally {
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> copyMyContactInvite() async {
    touchActivity();

    if (!contactsReady) {
      _showInviteFeedback('Kontakte sind noch nicht bereit.');
      return;
    }

    try {
      final invite = _contactStore.buildLocalInvite(
        alias: aliasController.text,
      );
      await Clipboard.setData(
        ClipboardData(text: invite.encodeJson()),
      );
      _showInviteFeedback('Kontakt-Code wurde kopiert.');
    } catch (e) {
      _showInviteFeedback('Kontakt-Code konnte nicht kopiert werden: $e');
    }
  }

  Future<void> showAddContactSheet() async {
    touchActivity();
    if (_disposed || !context.mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: MysticPalette.obsidian,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: MysticPalette.mist,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Kontakt hinzufügen',
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner,
                  color: MysticPalette.astralCyan, size: 28),
              title: const Text('QR-Code scannen'),
              subtitle: const Text('Scanne den Code deines Gegenübers'),
              onTap: () {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'QR-Scanner wird in einem zukünftigen Update freigeschaltet.'),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.keyboard,
                  color: MysticPalette.mist, size: 28),
              title: const Text('Manuell eingeben'),
              subtitle: const Text('Prüfcode und Namen eintippen'),
              onTap: () {
                Navigator.pop(ctx);
                showManualContactDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.content_paste,
                  color: MysticPalette.emberGold, size: 28),
              title: const Text('Aus Zwischenablage einfügen'),
              subtitle:
                  const Text('Einladungscode aus einer Nachricht einfügen'),
              onTap: () {
                Navigator.pop(ctx);
                showInviteContactDialog();
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Future<void> showInviteContactDialog() async {
    touchActivity();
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
      } catch (error) {
        setModalState(() {
          previewInvite = null;
          previewError = '$error';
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
                      touchActivity();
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
                        final text = clip?.text;
                        if (text == null) return;
                        final cleaned = sanitizeInviteText(text);
                        rawController.text = cleaned;
                        refreshPreview(setModalState);
                      },
                      icon: const Icon(Icons.paste),
                      label: const Text('Aus Zwischenablage einfügen'),
                    ),
                  ),
                  TextField(
                    controller: aliasOverrideController,
                    onChanged: (_) => touchActivity(),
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

    if (confirmed != true || inviteToSave == null || _disposed) return;

    busy = true;
    notifyListeners();
    try {
      await _contactStore.addOrUpdateFromInvite(
        inviteToSave,
        customAlias: aliasToSave.isEmpty ? inviteToSave.alias : aliasToSave,
        markVerified: verifiedFlag,
      );
      if (_disposed) return;
      final display = aliasToSave.isEmpty ? inviteToSave.alias : aliasToSave;
      busy = false;
      notifyListeners();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kontakt "$display" gespeichert.')),
        );
      }
    } catch (error) {
      if (_disposed) return;
      busy = false;
      notifyListeners();
      if (context.mounted) {
        await AppDialogs.showMessage(
          context,
          title: 'Kontakt konnte nicht gespeichert werden',
          message: 'Die Kontaktdaten wurden nicht übernommen.',
          tone: AppDialogTone.error,
        );
      }
    }
  }

  Future<void> updateContactVerification(VaultContact c, bool verified) async {
    await _contactStore.setVerified(c.id, verified);
    notifyListeners();
  }

  Future<void> confirmRemoveContact(VaultContact c) async {
    await _contactStore.removeContact(c.id);
    notifyListeners();
  }

  Future<void> updateEpochRotation(bool enabled) async {
    if (!enabled && rotateOnSend) {
      if (_disposed || !context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Schlüsselrotation deaktivieren?'),
          content: const Text(
            'Ohne Epoch-Rotation wird der Schlüssel nicht vor jeder Nachricht gewechselt.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Deaktivieren'),
            ),
          ],
        ),
      );
      if (confirmed != true || _disposed) return;
    }
    rotateOnSend = enabled;
    notifyListeners();
  }

  Future<void> confirmCloseActiveChannel() async {
    await _shutdownSession();
    notifyListeners();
  }

  Future<void> lockRealMode() async {
    if (_disposed || isLocked) return;

    _screenSaverTimer?.cancel();
    _screenSaverTimer = null;

    unawaited(_screenProtection.clearClipboard());
    isLocked = true;

    Object? shutdownError;
    Object? v3CloseError;

    try {
      await _shutdownSession();
    } catch (error) {
      shutdownError = error;
    }

    try {
      await _closeOwnedV3Session();
    } catch (error) {
      v3CloseError = error;
    }

    try {
      _groupStore.lock();
      groupsReady = false;
    } catch (error) {
      shutdownError ??= error;
    }

    try {
      _contactStore.lock();
    } catch (error) {
      shutdownError ??= error;
    }

    // Gemeinsamen Salt-Cache erst nach dem Sperren beider Stores löschen.
    VaultCrypto.clearCachedVaultSalt();

    onLock();

    if ((shutdownError != null || v3CloseError != null) && context.mounted) {
      await AppDialogs.showMessage(
        context,
        title: 'Sperren: Sicherheitswarnung',
        message: v3CloseError != null
            ? 'Die App wurde gesperrt, aber die eigene V3-Session konnte '
                'nicht sicher geschlossen werden. Schlüssel könnten noch '
                'im Speicher liegen. Beende die App vollständig. '
                'Technischer Fehler: $v3CloseError'
            : 'Die App wurde gesperrt, aber das Herunterfahren der Sitzung '
                'war nicht vollständig erfolgreich. '
                'Technischer Fehler: $shutdownError',
        tone: AppDialogTone.error,
      );
    }
  }

  Future<void> triggerPanicMode() async {
    unawaited(_screenProtection.clearClipboard());

    isLocked = true;

    // Der persistente native Guard muss vor dem Session-Shutdown bestätigt
    // sein. Bei einem Fehler darf kein Löschvorgang beginnen.
    Object? panicGuardError;
    try {
      await _controller.activatePanicGuard();
    } catch (error) {
      panicGuardError = error;
    }

    Object? shutdownError;
    try {
      await _shutdownSession();
    } catch (error) {
      shutdownError = error;
    }

    try {
      _groupStore.lock();
      groupsReady = false;
    } catch (error) {
      shutdownError ??= error;
    }

    try {
      _contactStore.lock();
    } catch (error) {
      shutdownError ??= error;
    }

    // Salt-Cache vor dem Panic-Wipe aus dem Dart-Prozessspeicher entfernen.
    VaultCrypto.clearCachedVaultSalt();

    // Der Löschvorgang wird auch dann ausgeführt, wenn das Herunterfahren
    // der Sitzung oder das Sperren des Kontaktstores fehlgeschlagen ist.
    Object? wipeError = panicGuardError;
    if (panicGuardError == null) {
      try {
        await _controller.triggerPanicWipe();
      } catch (error) {
        wipeError = error;
      }
    }

    onLock();

    final failure = wipeError ?? shutdownError;
    if (failure != null && context.mounted) {
      await AppDialogs.showMessage(
        context,
        title: 'Panic-Wipe: Fehler',
        message: wipeError != null
            ? 'Die App wurde gesperrt, aber mindestens ein Löschschritt ist fehlgeschlagen. '
                'Verlasse dich nicht darauf, dass alle lokalen Daten gelöscht wurden. '
                'Technischer Fehler: $wipeError'
            : 'Der Löschvorgang wurde ausgeführt, aber das Herunterfahren der Sitzung '
                'war nicht vollständig erfolgreich. Technischer Fehler: $shutdownError',
        tone: AppDialogTone.error,
      );
    }
  }

  Future<void> handleIncomingInvite(String rawInput) async {
    touchActivity();
    final trimmed = _extractInvitePayload(rawInput);
    if (trimmed.isEmpty) {
      _showInviteFeedback('Keine gültige Einladung gefunden.');
      return;
    }

    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {}

    final looksLikeChatInvite = data != null &&
        (data.containsKey('channel_id') ||
            data.containsKey('channelId') ||
            data.containsKey('join_secret') ||
            data.containsKey('joinSecret') ||
            data['type'] == 'chat_invite');

    if (looksLikeChatInvite) {
      await joinWithInvitePayload(trimmed);
      return;
    }

    final looksLikeContactInvite = data != null &&
        (data.containsKey('signalIdentityKey') ||
            data.containsKey('signal_identity_key') ||
            data.containsKey('identityKey') ||
            data['type'] == 'contact_invite');

    if (looksLikeContactInvite) {
      await _importContactFromInvite(trimmed, data);
      return;
    }

    try {
      await joinWithInvitePayload(trimmed);
    } catch (_) {
      _showInviteFeedback(
          'Format nicht erkannt. Bitte Code erneut kopieren oder scannen.');
    }
  }

  String _extractInvitePayload(String raw) {
    var value = raw.trim();
    final uri = Uri.tryParse(value);
    if (uri != null && uri.queryParameters.isNotEmpty) {
      final candidate =
          uri.queryParameters['invite'] ?? uri.queryParameters['code'];
      if (candidate != null && candidate.trim().isNotEmpty) {
        value = Uri.decodeComponent(candidate.trim());
      }
    }
    return value;
  }

  Future<void> _importContactFromInvite(
    String rawPayload,
    Map<String, dynamic> data,
  ) async {
    busy = true;
    notifyListeners();
    try {
      ContactInvite? parsedInvite;
      try {
        parsedInvite = ContactInvite.decodeJson(rawPayload);
      } catch (_) {
        _showInviteFeedback('Kontakt-Code konnte nicht gelesen werden.');
        return;
      }
      await Clipboard.setData(ClipboardData(text: rawPayload));
      _showInviteFeedback(
          'Kontakt-Code für ${parsedInvite.alias} erkannt – bitte im Dialog bestätigen.');
      selectedSection = 2;
      if (!_disposed && context.mounted) {
        await showInviteContactDialog();
      }
    } catch (e) {
      _showInviteFeedback('Kontakt konnte nicht gespeichert werden: $e');
    } finally {
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void _showInviteFeedback(String message) {
    if (_disposed || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }

  Future<void> handleMenuAction(ShadowMenuAction action) async {
    switch (action) {
      case ShadowMenuAction.newChannel:
        await openChannel();
      case ShadowMenuAction.joinChannel:
        await showJoinChannelDialog();
      case ShadowMenuAction.openContacts:
        selectedSection = 2;
        notifyListeners();
      case ShadowMenuAction.toggleEpochRotation:
        await updateEpochRotation(!rotateOnSend);
      case ShadowMenuAction.closeChannel:
        await confirmCloseActiveChannel();
      case ShadowMenuAction.simulateScreenSaver:
        _showScreenSaver();
      case ShadowMenuAction.lockApp:
        await lockRealMode();
      case ShadowMenuAction.panicWipe:
        await triggerPanicMode();
      default:
        break;
    }
  }

  Future<void> _handleChangePin() async {
    touchActivity();
    if (!context.mounted) return;

    final result = await showDialog<(String, String, String, String)?>(
      context: context,
      builder: (_) => const _ChangePinDialog(),
    );

    if (result == null) return;

    final currentPin = result.$1;
    final newPin = result.$2;
    final confirm = result.$3;
    final newDecoyPin = result.$4;

    if (newPin.length < 4 ||
        newDecoyPin.length < 4 ||
        newPin != confirm ||
        newPin == currentPin ||
        newDecoyPin == newPin) {
      if (context.mounted) {
        await AppDialogs.showMessage(
          context,
          title: 'Ungültige PIN-Eingabe',
          message:
              'Real-PIN und Decoy-PIN müssen jeweils mindestens 4 Zeichen lang sein. '
              'Der neue Real-PIN muss bestätigt werden; Real- und Decoy-PIN müssen verschieden sein.',
          tone: AppDialogTone.warning,
        );
      }
      return;
    }

    final validCurrent = await _controller.verifyPin(currentPin);
    if (validCurrent != PinMode.real) {
      if (context.mounted) {
        await AppDialogs.showMessage(
          context,
          title: 'PIN falsch',
          message: 'Der aktuelle Real-PIN konnte nicht bestätigt werden.',
          tone: AppDialogTone.error,
        );
      }
      return;
    }

    final rotated = await _controller.rekeyVault(
      currentRealPin: currentPin,
      newRealPin: newPin,
      decoyPin: newDecoyPin,
    );
    unawaited(_screenProtection.clearClipboard());

    if (!context.mounted) return;
    if (rotated) {
      await AppDialogs.showMessage(
        context,
        title: 'PIN aktualisiert',
        message: 'Der Vault-Schlüssel wurde erfolgreich rotiert.',
        tone: AppDialogTone.info,
      );
    } else {
      await AppDialogs.showMessage(
        context,
        title: 'PIN-Änderung fehlgeschlagen',
        message: 'Der Vault konnte nicht neu verschlüsselt werden. '
            'Der bisherige PIN bleibt bestehen. Prüfe den aktuellen PIN '
            'und ob der native Rust-Core korrekt geladen wurde.',
        tone: AppDialogTone.warning,
      );
    }
  }

  Future<String?> _promptBackupPassphrase() async {
    if (!context.mounted) return null;

    final passController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorText;

    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              return AlertDialog(
                title: const Text('Backup-Passphrase festlegen'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: passController,
                      obscureText: true,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Passphrase (min. 8 Zeichen)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Passphrase bestätigen',
                        errorText: errorText,
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(null),
                    child: const Text('Abbrechen'),
                  ),
                  FilledButton(
                    onPressed: () {
                      final p1 = passController.text;
                      final p2 = confirmController.text;
                      if (p1.length < 8) {
                        setDialogState(() {
                          errorText = 'Mindestens 8 Zeichen erforderlich.';
                        });
                        return;
                      }
                      if (p1 != p2) {
                        setDialogState(() {
                          errorText = 'Passphrasen stimmen nicht überein.';
                        });
                        return;
                      }
                      Navigator.of(dialogContext).pop(p1);
                    },
                    child: const Text('Exportieren'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      passController.dispose();
      confirmController.dispose();
    }
  }

  Future<void> _handleExportBackup() async {
    touchActivity();
    if (!context.mounted) return;

    final passphrase = await _promptBackupPassphrase();
    if (passphrase == null || passphrase.isEmpty) return;
    if (!context.mounted) return;

    try {
      final path = await _controller.exportEncryptedBackup(
        passphrase: passphrase,
      );
      if (!context.mounted) return;

      if (path == null) {
        await AppDialogs.showMessage(
          context,
          title: 'Backup-Export',
          message:
              'Der Export wurde abgebrochen oder konnte nicht gestartet werden.',
          tone: AppDialogTone.warning,
        );
        return;
      }

      await AppDialogs.showMessage(
        context,
        title: 'Backup-Export erfolgreich',
        message: 'Verschlüsselter Container (AEAD/Argon2id, vom System-Backup '
            'ausgeschlossen) gespeichert unter:\n$path',
        tone: AppDialogTone.info,
      );
    } catch (e) {
      if (!context.mounted) return;
      await AppDialogs.showMessage(
        context,
        title: 'Backup-Export fehlgeschlagen',
        message: 'Der Export wurde abgebrochen und unvollständige Dateien '
            'wurden verworfen ($e).',
        tone: AppDialogTone.warning,
      );
    }
  }

  Future<String?> _promptImportPassphrase() async {
    final passController = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Backup-Passphrase eingeben'),
          content: TextField(
            controller: passController,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Passphrase',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(passController.text),
              child: const Text('Entschlüsseln'),
            ),
          ],
        ),
      );
    } finally {
      passController.dispose();
    }
  }

  Future<File?> _pickBackupContainerFile() async {
    final candidates = <FileSystemEntity>[];
    Directory? backupsDir;
    try {
      final supportDir = await getApplicationSupportDirectory();
      backupsDir = Directory('${supportDir.path}/shadowspeak_vault/backups');
    } catch (_) {
      backupsDir = null;
    }
    if (backupsDir != null) {
      if (await backupsDir.exists()) {
        await for (final entity in backupsDir.list()) {
          if (entity is File && entity.path.endsWith('.epkb')) {
            candidates.add(entity);
          }
        }
      }
    }
    candidates.sort((a, b) => b.path.compareTo(a.path));

    if (!context.mounted) return null;
    final pathController = TextEditingController(
      text: candidates.isNotEmpty ? candidates.first.path : '',
    );
    try {
      final selectedPath = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('EPKB-Backup auswählen'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (candidates.isNotEmpty) ...[
                  const Text(
                    'Gefundene Container:',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      itemBuilder: (_, i) {
                        final filePath = candidates[i].path;
                        return ListTile(
                          dense: true,
                          title: Text(
                            filePath.split('/').last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            filePath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          onTap: () => Navigator.of(ctx).pop(filePath),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: pathController,
                  decoration: const InputDecoration(
                    labelText: 'Pfad zur .epkb-Datei',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx).pop(pathController.text.trim()),
              child: const Text('Auswählen'),
            ),
          ],
        ),
      );
      if (selectedPath == null || selectedPath.isEmpty) return null;
      return File(selectedPath);
    } finally {
      pathController.dispose();
    }
  }

  Future<void> _handleImportBackup() async {
    touchActivity();
    if (!context.mounted) return;

    final file = await _pickBackupContainerFile();
    if (file == null) return;
    if (!context.mounted) return;

    final passphrase = await _promptImportPassphrase();
    if (passphrase == null || passphrase.isEmpty) return;
    if (!context.mounted) return;

    try {
      if (!await file.exists()) {
        if (!context.mounted) return;
        await AppDialogs.showMessage(
          context,
          title: 'Backup-Import',
          message: 'Die ausgewählte Datei existiert nicht.',
          tone: AppDialogTone.warning,
        );
        return;
      }

      final containerBytes = await file.readAsBytes();

      try {
        if (containerBytes.isEmpty) {
          if (!context.mounted) return;
          await AppDialogs.showMessage(
            context,
            title: 'Backup-Import',
            message: 'Die ausgewählte Backup-Datei ist leer.',
            tone: AppDialogTone.warning,
          );
          return;
        }

        List<int>? plainBytes;

        try {
          plainBytes = await _controller.importEncryptedBackup(
            passphrase: passphrase,
            containerBytes: containerBytes,
          );

          if (!context.mounted) return;

          if (plainBytes == null || plainBytes.isEmpty) {
            await AppDialogs.showMessage(
              context,
              title: 'Backup-Import fehlgeschlagen',
              message: 'Passphrase ungültig oder Container beschädigt.',
              tone: AppDialogTone.warning,
            );
            return;
          }

          final decoded = jsonDecode(utf8.decode(plainBytes));
          final format =
              decoded is Map<String, dynamic> ? decoded['format'] : null;

          if (format != 'shadowspeak-vault-backup-v1') {
            await AppDialogs.showMessage(
              context,
              title: 'Unbekanntes Backup-Format',
              message:
                  'Erwartet wurde shadowspeak-vault-backup-v1, erhalten: $format.',
              tone: AppDialogTone.warning,
            );
            return;
          }

          final exportedAt = decoded['exportedAtUtc'] ?? 'unbekannt';
          await AppDialogs.showMessage(
            context,
            title: 'Backup erfolgreich entschlüsselt',
            message: 'Format: $format\nExportiert (UTC): $exportedAt\n'
                'Payload-Größe: ${plainBytes.length} Bytes.',
            tone: AppDialogTone.info,
          );
        } finally {
          plainBytes?.fillRange(0, plainBytes.length, 0);
        }
      } finally {
        containerBytes.fillRange(0, containerBytes.length, 0);
      }
    } catch (e) {
      if (!context.mounted) return;
      await AppDialogs.showMessage(
        context,
        title: 'Backup-Import fehlgeschlagen',
        message: 'Der Container konnte nicht verarbeitet werden ($e).',
        tone: AppDialogTone.warning,
      );
    }
  }

  Future<void> restoreBiometricUnlockPreference() async {
    final saved = await _biometricPrefs.readBiometricUnlockEnabled();
    if (!saved) {
      if (biometricUnlock) {
        biometricUnlock = false;
        notifyListeners();
      }
      return;
    }

    final available = await _biometricAuth.isAvailable();
    if (!available) {
      biometricUnlock = false;
      await _biometricPrefs.writeBiometricUnlockEnabled(false);
      notifyListeners();
      return;
    }

    biometricUnlock = true;
    notifyListeners();
  }

  Future<void> _handleBiometricUnlockChanged(bool enabled) async {
    touchActivity();
    if (!enabled) {
      biometricUnlock = false;
      await _biometricPrefs.writeBiometricUnlockEnabled(false);
      notifyListeners();
      return;
    }

    final ok = await _biometricAuth.authenticate(
      reason: 'Biometrische Entsperrung für Epoka aktivieren',
    );
    biometricUnlock = ok;
    await _biometricPrefs.writeBiometricUnlockEnabled(ok);
    notifyListeners();

    if (!ok && context.mounted) {
      await AppDialogs.showMessage(
        context,
        title: 'Biometrie-Entsperrung',
        message:
            'Biometrie ist in diesem Build nicht verfügbar oder wurde abgebrochen. '
            'Der PIN-Fallback bleibt aktiv.',
        tone: AppDialogTone.warning,
      );
    }
  }

  void _clearDebugLogs() {
    // Log-Buffer-Hook (noch kein aktiver Puffer angebunden).
    touchActivity();
    notifyListeners();
  }

  Future<void> registerBackendDevice() async {
    if (_disposed || backendRegistrationInProgress) return;

    if (!contactsReady) {
      backendRegistrationStatus = 'Geräteidentität noch nicht bereit';
      notifyListeners();
      return;
    }

    final identitySeed = _contactStore.identitySeed;
    if (identitySeed == null || identitySeed.isEmpty) {
      backendRegistrationStatus = 'Geräteidentität nicht verfügbar';
      notifyListeners();
      return;
    }

    backendRegistrationInProgress = true;
    backendRegistrationStatus = 'Backend-Verbindung wird geprüft …';
    notifyListeners();

    try {
      final storedTokens = await PrivacyBridge.loadBackendTokens();
      if (_disposed) return;

      if (storedTokens != null) {
        try {
          final session = await _backendAuth.getMe();
          if (_disposed) return;

          final deviceId = session['device_id'];
          backendRegistrationStatus = deviceId is String
              ? 'Bereits registriert · Gerät ${deviceId.substring(0, deviceId.length.clamp(0, 8))}'
              : 'Dieses Gerät ist bereits registriert';
        } catch (_) {
          if (_disposed) return;

          // Nur nach eindeutiger Entfernung der ungültigen Tokens
          // darf die Sitzung mit der Geräteidentität wiederhergestellt werden.
          final remainingTokens = await PrivacyBridge.loadBackendTokens();
          if (_disposed) return;
          if (remainingTokens != null) rethrow;

          final recovered = await _backendAuth.recoverDeviceSession(
            identitySeed: identitySeed,
          );
          if (_disposed) return;

          final deviceId = recovered['device_id'];
          backendRegistrationStatus = deviceId is String
              ? 'Sitzung wiederhergestellt · Gerät ${deviceId.substring(0, deviceId.length.clamp(0, 8))}'
              : 'Backend-Sitzung erfolgreich wiederhergestellt';
        }
      } else {
        try {
          final recovered = await _backendAuth.recoverDeviceSession(
            identitySeed: identitySeed,
          );
          if (_disposed) return;

          final deviceId = recovered['device_id'];
          backendRegistrationStatus = deviceId is String
              ? 'Sitzung wiederhergestellt · Gerät ${deviceId.substring(0, deviceId.length.clamp(0, 8))}'
              : 'Backend-Sitzung erfolgreich wiederhergestellt';
        } on BackendDeviceNotFoundException {
          // Ausschließlich ein 404 der Challenge-Abfrage erlaubt
          // eine erstmalige Registrierung.
          final registered = await _backendAuth.registerDevice(
            identitySeed: identitySeed,
            displayName: aliasController.text.trim(),
          );
          if (_disposed) return;

          final deviceId = registered['device_id'];
          backendRegistrationStatus = deviceId is String
              ? 'Registriert · Gerät ${deviceId.substring(0, deviceId.length.clamp(0, 8))}'
              : 'Gerät erfolgreich registriert';
        }
      }
    } on BackendDeviceNotFoundException {
      if (_disposed) return;
      backendRegistrationStatus =
          'Gerät ist beim Backend unbekannt oder wurde widerrufen';
    } on BackendHttpException catch (error) {
      if (_disposed) return;
      backendRegistrationStatus = error.statusCode == 429
          ? 'Backend begrenzt Anfragen. Bitte später erneut versuchen.'
          : 'Backend antwortet mit HTTP ${error.statusCode}.';
    } catch (_) {
      if (_disposed) return;
      backendRegistrationStatus =
          'Backend-Verbindung oder Geräteprüfung fehlgeschlagen';
    } finally {
      if (!_disposed) {
        backendRegistrationInProgress = false;
        notifyListeners();
      }
    }
  }

  Future<void> _updateScreensaverTimeout(int seconds) async {
    if (isLocked || _disposed) return;

    try {
      await PrivacyBridge.storeScreensaverTimeout(seconds);

      if (_disposed || isLocked) return;

      screensaverTimeoutSeconds = seconds;
      screenSaverLoadError = null;
      notifyListeners();
      _scheduleScreenSaver();
    } catch (error) {
      if (_disposed) return;

      screenSaverLoadError =
          'Inaktivitäts-Timeout konnte nicht gespeichert werden: $error';
      notifyListeners();
    }
  }

  Widget buildSettingsTab() {
    return SettingsScreen(
      busy: busy,
      backendRegistrationStatus: backendRegistrationStatus,
      backendRegistrationInProgress: backendRegistrationInProgress,
      onRegisterBackendDevice: () {
        unawaited(registerBackendDevice());
      },
      rotateOnSend: rotateOnSend,
      showTechnicalDetails: showTechnicalDetails,
      selfDestructSeconds: selfDestructSeconds,
      screensaverTimeoutSeconds: screensaverTimeoutSeconds,
      biometricUnlock: biometricUnlock,
      screenshotProtection: screenshotProtection,
      disableLinkPreviews: disableLinkPreviews,
      readReceipts: readReceipts,
      typingIndicators: typingIndicators,
      hideOnlineStatus: hideOnlineStatus,
      minimizeMetadata: minimizeMetadata,
      onRotateOnSendChanged: updateEpochRotation,
      onShowTechnicalDetailsChanged: (v) {
        showTechnicalDetails = v;
        notifyListeners();
      },
      onSelfDestructChanged: (seconds) {
        selfDestructSeconds = seconds;
        notifyListeners();
      },
      onScreensaverTimeoutChanged: (seconds) {
        unawaited(_updateScreensaverTimeout(seconds));
      },
      onBiometricUnlockChanged: (v) {
        unawaited(_handleBiometricUnlockChanged(v));
      },
      onScreenshotProtectionChanged: (v) {
        unawaited(_handleScreenshotProtectionChanged(v));
      },
      onDisableLinkPreviewsChanged: (v) {
        disableLinkPreviews = v;
        notifyListeners();
      },
      onReadReceiptsChanged: (v) {
        readReceipts = v;
        notifyListeners();
      },
      onTypingIndicatorsChanged: (v) {
        typingIndicators = v;
        notifyListeners();
      },
      onHideOnlineStatusChanged: (v) {
        hideOnlineStatus = v;
        notifyListeners();
      },
      onMinimizeMetadataChanged: (v) {
        minimizeMetadata = v;
        notifyListeners();
      },
      onLockVault: lockRealMode,
      onChangePin: () {
        unawaited(_handleChangePin());
      },
      onExportBackup: () {
        unawaited(_handleExportBackup());
      },
      onImportBackup: () {
        unawaited(_handleImportBackup());
      },
      onPanicWipe: triggerPanicMode,
      onClearDebugLogs: _clearDebugLogs,
    );
  }

  Future<void> showManualContactDialog() async {
    touchActivity();
    final nameController = TextEditingController();
    final codeController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kontakt manuell anlegen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Gib den Namen und den Safety-Code (Prüfcode) des Kontakts ein.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Name / Spitzname',
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: codeController,
              decoration: const InputDecoration(
                labelText: 'Prüfcode (z.B. 1234-5678-90AB)',
                prefixIcon: Icon(Icons.security),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );

    if (confirmed != true || _disposed) return;

    final name = nameController.text.trim();
    final code = codeController.text.trim().toUpperCase();

    if (name.isEmpty || code.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Name und Prüfcode dürfen nicht leer sein.')),
        );
      }
      return;
    }

    busy = true;
    notifyListeners();
    try {
      final newContact = VaultContact(
        id: 'manual-${DateTime.now().millisecondsSinceEpoch}',
        alias: name,
        fingerprint: code,
        verified: false,
        updatedAtUnixSecs: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );

      await _contactStore.addManualContact(newContact);
      if (_disposed) return;
      busy = false;
      notifyListeners();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kontakt "$name" lokal gespeichert.')),
        );
      }
    } catch (e) {
      if (_disposed) return;
      busy = false;
      notifyListeners();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fehler beim Speichern: $e')),
        );
      }
    }
  }

  String sanitizeInviteText(String raw) {
    try {
      final fixed = utf8.decode(latin1.encode(raw));
      if (fixed.contains('{"v":') || fixed.contains('channel_id')) {
        return _cleanWhitespace(fixed);
      }
    } catch (_) {}
    try {
      final codeUnits = raw.codeUnits;
      final bytes = <int>[];
      for (var i = 0; i < codeUnits.length; i += 2) {
        if (i + 1 < codeUnits.length) {
          bytes.add(codeUnits[i + 1]);
          bytes.add(codeUnits[i]);
        }
      }
      final fixed = utf8.decode(bytes, allowMalformed: true);
      if (fixed.contains('{"v":') || fixed.contains('channel_id')) {
        return _cleanWhitespace(fixed);
      }
    } catch (_) {}
    return _cleanWhitespace(raw);
  }

  String _cleanWhitespace(String raw) {
    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      if (rune == 0x0a ||
          rune == 0x0d ||
          rune == 0x09 ||
          (rune >= 0x20 && rune <= 0x7e)) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString().trim();
  }
}

/// Eigenständiger PIN-Dialog.
/// Die Controller gehören ausschließlich diesem Widget und werden
/// beim Entfernen des Dialogs aus dem Widget-Baum freigegeben.
class _ChangePinDialog extends StatefulWidget {
  const _ChangePinDialog();

  @override
  State<_ChangePinDialog> createState() => _ChangePinDialogState();
}

class _ChangePinDialogState extends State<_ChangePinDialog> {
  final _currentCtrl = TextEditingController();
  final _nextCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _decoyCtrl = TextEditingController();

  @override
  void dispose() {
    _currentCtrl.dispose();
    _nextCtrl.dispose();
    _confirmCtrl.dispose();
    _decoyCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop((
      _currentCtrl.text,
      _nextCtrl.text,
      _confirmCtrl.text,
      _decoyCtrl.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('PIN ändern'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _currentCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Aktueller Real-PIN',
              ),
            ),
            TextField(
              controller: _nextCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Neuer Real-PIN (min. 4 Zeichen)',
              ),
            ),
            TextField(
              controller: _confirmCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Neuen Real-PIN bestätigen',
              ),
            ),
            TextField(
              controller: _decoyCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Neuer Decoy-PIN (min. 4 Zeichen)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Rotieren'),
        ),
      ],
    );
  }
}
