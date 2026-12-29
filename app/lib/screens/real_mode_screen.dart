import 'package:flutter/material.dart';
import '../services/contact_store.dart';
import '../services/group_store.dart';
import '../services/relay_client.dart';
import '../services/vault_bridge.dart';
import '../theme/mystic_theme.dart';
import '../widgets/shadow_app_bar.dart';
import 'real_mode/real_mode_controller.dart';
import 'real_mode/panels/chat_panel.dart';
import 'real_mode/panels/contacts_panel.dart';
import 'real_mode/panels/dashboard_panel.dart';
import 'real_mode/widgets/screensaver_overlay.dart';

class RealModeScreen extends StatefulWidget {
  final VoidCallback onLock;
  final VaultController? controller;
  final String? realPin;
  final VaultV3Session? v3Session;
  final RelayClient? relayClient;
  final ContactStore? contactStore;
  final GroupStore? groupStore;
  final int inactivityThresholdSecs;

  const RealModeScreen({
    super.key,
    required this.onLock,
    this.controller,
    this.realPin,
    this.v3Session,
    this.relayClient,
    this.contactStore,
    this.groupStore,
    this.inactivityThresholdSecs = 120,
  });

  @override
  State<RealModeScreen> createState() => _RealModeScreenState();
}

class _RealModeScreenState extends State<RealModeScreen>
    with WidgetsBindingObserver {
  late final RealModeController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = RealModeController(
        widget: widget, onLock: widget.onLock, context: context);
    WidgetsBinding.instance.addObserver(this);
    _ctrl.addListener(_onCtrlChanged);
  }

  void _onCtrlChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _ctrl.handleAppLifecycleState(state);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onCtrlChanged);
    WidgetsBinding.instance.removeObserver(this);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _ctrl.canPop,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _ctrl.touchActivity(),
        onPointerMove: (_) => _ctrl.touchActivity(),
        onPointerSignal: (_) => _ctrl.touchActivity(),
        child: Focus(
          onKeyEvent: (_, event) {
            _ctrl.recordKeyboardActivity(event);
            return KeyEventResult.ignored;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Scaffold(
                appBar: ShadowAppBar(
                  title: _ctrl.currentTitle,
                  subtitle: '',
                  hasActiveChannel: _ctrl.hasSession,
                  rotateOnSend: _ctrl.rotateOnSend,
                  busy: _ctrl.busy,
                  onAction: _ctrl.handleMenuAction,
                ),
                body: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [MysticPalette.arcaneIndigo, MysticPalette.abyss],
                    ),
                  ),
                  child: IndexedStack(
                    index: _ctrl.selectedSection,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: DashboardPanel(
                          hasSession: _ctrl.hasSession,
                          isReady: _ctrl.isReady,
                          contacts: _ctrl.contactStore.contacts,
                          verifiedCount: _ctrl.verifiedCount,
                          inactivityThresholdSecs:
                              widget.inactivityThresholdSecs,
                          rotateOnSend: _ctrl.rotateOnSend,
                          busy: _ctrl.busy,
                          isVerified: _ctrl.isSignalVerifiedContact,
                          onOpenChat: (contact) =>
                              _ctrl.openChannel(forContactId: contact.id),
                        ),
                      ),
                      ChatPanel(
                        controller: _ctrl,
                        hasSession: _ctrl.hasSession,
                        isReady: _ctrl.isReady,
                        messageController: _ctrl.messageController,
                        rotateOnSend: _ctrl.rotateOnSend,
                        busy: _ctrl.busy,
                        onSend: _ctrl.sendMessage,
                        onOpenChannel: () => _ctrl.openChannel(),
                        onJoinChannel: _ctrl.showJoinChannelDialog,
                        onToggleRotation: _ctrl.updateEpochRotation,
                        onCloseChannel: _ctrl.confirmCloseActiveChannel,
                        feedItems: _ctrl.feedItems,
                        contacts: _ctrl.contactStore.contacts,
                        isVerifiedContact: _ctrl.isSignalVerifiedContact,
                        onOpenContactChat: (contact) =>
                            _ctrl.openChannel(forContactId: contact.id),
                        groups: _ctrl.groupStore.groups,
                        groupsReady: _ctrl.groupsReady,
                        groupStoreError: _ctrl.groupStoreError,
                        onCreateGroup: (name, memberIds) =>
                            _ctrl.createGroupConversation(
                          name: name,
                          memberContactIds: memberIds,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: ContactsPanel(
                          contacts: _ctrl.contactStore.contacts,
                          mySafetyCode: _ctrl.mySafetyCode,
                          aliasController: _ctrl.aliasController,
                          onUpdateAlias: _ctrl.updateAlias,
                          busy: _ctrl.busy,
                          onShareProfile: _ctrl.copyMyContactInvite,
                          onShowAddContactSheet: _ctrl.showAddContactSheet,
                          onUpdateVerification: _ctrl.updateContactVerification,
                          onRemoveContact: _ctrl.confirmRemoveContact,
                          onOpenChat: (c) =>
                              _ctrl.openChannel(forContactId: c.id),
                          onJoinChat: (c) => _ctrl.joinWithInvitePayload(
                              c.lastChannelInvite!,
                              contact: c),
                          onShowInviteDialog: _ctrl.showInviteContactDialog,
                          isVerified: _ctrl.isSignalVerifiedContact,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: _ctrl.buildSettingsTab(),
                      ),
                    ],
                  ),
                ),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _ctrl.selectedSection,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  onDestinationSelected: (i) {
                    _ctrl.touchActivity();
                    _ctrl.setSection(i);
                  },
                  destinations: [
                    const NavigationDestination(
                        icon: Icon(Icons.dashboard_outlined),
                        selectedIcon: Icon(Icons.dashboard_rounded),
                        label: 'Dashboard'),
                    NavigationDestination(
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      selectedIcon: const Icon(Icons.chat_bubble_rounded),
                      label: _ctrl.hasSession ? 'Chat aktiv' : 'Chat',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.people_outline_rounded),
                      selectedIcon: const Icon(Icons.people_rounded),
                      label:
                          'Kontakte${_ctrl.contactStore.contacts.isNotEmpty ? ' (${_ctrl.contactStore.contacts.length})' : ''}',
                    ),
                    const NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings_rounded),
                        label: 'Einstellungen'),
                  ],
                ),
              ),
              if (_ctrl.screenSaverSetupBlocksScreen)
                ScreenSaverSetupOverlay(
                  isLoading: _ctrl.isLoadingVerifier,
                  hasLoadError: _ctrl.screenSaverLoadError != null,
                  passwordController: _ctrl.screenSaverPasswordController,
                  confirmationController:
                      _ctrl.screenSaverConfirmationController,
                  isSaving: _ctrl.isSavingScreenSaver,
                  error: _ctrl.screenSaverError,
                  loadError: _ctrl.screenSaverLoadError,
                  onRetry: _ctrl.loadScreenSaverVerifier,
                  onSave: _ctrl.saveScreenSaverPassword,
                  inactivityThresholdSecs: widget.inactivityThresholdSecs,
                  onChanged: (_) => _ctrl.touchActivity(),
                ),
              if (_ctrl.isScreenSaverVisible)
                ScreenSaverUnlockOverlay(
                  unlockController: _ctrl.screenSaverUnlockController,
                  isVerifying: _ctrl.isVerifyingScreenSaver,
                  error: _ctrl.screenSaverError,
                  isNumericCode: _ctrl.isNumericScreenSaver,
                  onUnlock: _ctrl.unlockScreenSaver,
                  onActivity: _ctrl.touchActivity,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
