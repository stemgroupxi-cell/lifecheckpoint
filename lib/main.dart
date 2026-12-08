import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/auth_provider.dart';
import 'providers/emergency_provider.dart';
import 'providers/kit_provider.dart';
import 'providers/monitoring_provider.dart';
import 'providers/settings_provider.dart';
import 'screens/account_sync_screen.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/emergency_monitoring_screen.dart';
import 'screens/evacuation_map_screen.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/kit_management_screen.dart';
import 'screens/safety_hub_screen.dart';
import 'utils/app_strings.dart';
import 'utils/app_theme.dart';
import 'utils/pwa_bridge.dart';
import 'utils/sos_sheet.dart';
import 'utils/voice_call_bridge.dart';
import 'widgets/responsive_container.dart';
import 'widgets/voice_call_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LifeCheckpointApp());
}

class LifeCheckpointApp extends StatelessWidget {
  const LifeCheckpointApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => KitProvider()),
        ChangeNotifierProvider(create: (_) => EmergencyProvider()),
        ChangeNotifierProvider(create: (_) => MonitoringProvider()),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) => MaterialApp(
          title: 'LifeCheckpoint',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: settings.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            final scale = settings.isLargeText ? 1.18 : 1.0;
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const MainNavigationScreen(),
        ),
      ),
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  final GlobalKey _indexedStackKey = GlobalKey();
  int _currentIndex = 0;
  bool _syncWired = false;
  bool _isOnline = true;
  void Function()? _disposeConnectivity;
  void Function()? _disposeVisibility;
  DateTime? _lastFocusRefreshAt;
  Timer? _incomingCallTimer;
  bool _checkingIncomingCall = false;
  bool _voiceCallDialogOpen = false;
  String? _lastHandledCallId;

  Future<void> _checkIncomingVoiceCall() async {
    if (!mounted ||
        !_isOnline ||
        !isDocumentVisible() ||
        _checkingIncomingCall ||
        _voiceCallDialogOpen ||
        !isWebRtcVoiceSupported()) {
      return;
    }
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated || auth.isAdmin) return;
    _checkingIncomingCall = true;
    try {
      final call = await auth.fetchIncomingVoiceCall();
      if (!mounted || call == null || _voiceCallDialogOpen) return;
      final id = (call['id'] ?? '').toString().trim();
      if (id.isEmpty || id == _lastHandledCallId) return;
      _lastHandledCallId = id;
      _voiceCallDialogOpen = true;
      try {
        await VoiceCallDialog.showIncomingResidentCall(context, call: call);
      } finally {
        _voiceCallDialogOpen = false;
      }
    } finally {
      _checkingIncomingCall = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _isOnline = isDeviceOnline();
    _disposeConnectivity = listenConnectivity((online) {
      if (!mounted) return;
      final wasOffline = !_isOnline;
      setState(() => _isOnline = online);
      if (online && wasOffline) {
        final auth = context.read<AuthProvider>();
        final monitoring = context.read<MonitoringProvider>();
        final emergency = context.read<EmergencyProvider>();
        final isFil = context.read<SettingsProvider>().isFilipino;
        final pending = auth.pendingSyncCount;
        if (auth.isAuthenticated || pending > 0) {
          auth.syncNow(pushLocalKitFirst: false);
        }
        monitoring.refreshLiveFeeds(
          lat: emergency.userLat,
          lng: emergency.userLng,
        );
        emergency.refreshPublicShelters();
        _checkIncomingVoiceCall();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.safeGreen,
            content: Text(
              pending > 0
                  ? (isFil
                      ? 'May signal na — sini-sync ang $pending naka-save na update!'
                      : 'Back online — syncing $pending saved update${pending == 1 ? '' : 's'}!')
                  : (isFil
                      ? 'May signal na — ina-update ang mga live na alerto sa Maynila!'
                      : 'Back online — refreshing live Manila alerts!'),
            ),
          ),
        );
      }
    });
    _disposeVisibility = listenVisibility((visible) {
      if (!mounted || !visible || !isDeviceOnline()) return;
      final now = DateTime.now();
      if (_lastFocusRefreshAt != null &&
          now.difference(_lastFocusRefreshAt!).inSeconds < 4) {
        return;
      }
      _lastFocusRefreshAt = now;
      final auth = context.read<AuthProvider>();
      if (auth.isAdmin) return;
      final monitoring = context.read<MonitoringProvider>();
      final emergency = context.read<EmergencyProvider>();
      monitoring.refreshAdvisoriesOnly(notify: true, detectNew: true);
      monitoring.refreshFloodCorridors(notify: true);
      monitoring.refreshCheckinsOnly(notify: true, detectNewReply: true);
      emergency.refreshPublicShelters();
      _checkIncomingVoiceCall();
    });
    _incomingCallTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _checkIncomingVoiceCall(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _syncWired) return;
      _syncWired = true;
      final auth = context.read<AuthProvider>();
      final kit = context.read<KitProvider>();
      final emergency = context.read<EmergencyProvider>();
      final monitoring = context.read<MonitoringProvider>();

      kit.onKitChanged = (payload) => auth.enqueueMutation('upsert_kit', payload);
      kit.onItemDeleted =
          (id) => auth.enqueueMutation('delete_kit', {'id': id});
      emergency.onPlanSaved =
          (planMap) => auth.enqueueMutation('save_plan', planMap);
      emergency.onShelterAdded =
          (shelterMap) => auth.enqueueMutation('add_shelter', shelterMap);
      emergency.onShelterDeleted =
          (id) => auth.enqueueMutation('delete_shelter', {'id': id});
      emergency.publicSheltersFetcher = auth.fetchPublicShelters;
      monitoring.telemetryProxyFetcher = auth.fetchTelemetryProxy;
      monitoring.advisoriesFetcher = auth.fetchPublicAdvisories;
      monitoring.floodCorridorsFetcher = auth.fetchFloodCorridors;
      monitoring.checkinsFetcher = auth.fetchHouseholdCheckins;
      monitoring.pushPublicKeyFetcher = auth.fetchPushPublicKey;
      monitoring.pushSubscriber = auth.registerPushSubscription;
      monitoring.pushUnsubscriber = auth.unregisterPushSubscription;
      monitoring.onCheckinAdded =
          (checkin) => auth.enqueueMutation('add_checkin', checkin);
      monitoring.onNewDispatchReplyReceived = (checkin) {
        if (!mounted) return;
        final currentAuth = context.read<AuthProvider>();
        if (currentAuth.isAdmin) return;
        final isFil = context.read<SettingsProvider>().isFilipino;
        final reply = (checkin['dispatchReply'] ?? '').trim();
        if (reply.isEmpty) return;
        final by = (checkin['dispatchRepliedBy'] ?? 'Manila DRRMO').trim();

        if (monitoring.liveAlertsEnabled) {
          showBrowserNotification(
            title: isFil
                ? 'TUGON MULA SA MANILA DRRMO'
                : 'MANILA DRRMO RESCUE UPDATE',
            body: '$reply — $by',
            tag: 'dispatch-${checkin['id'] ?? 'latest'}',
          );
          playAlertChime(isCritical: true);
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 9),
            backgroundColor: Colors.teal.shade800,
            content: Text(
              '${isFil ? 'Tugon ng Manila DRRMO' : 'Manila DRRMO Rescue Update'}: $reply',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            action: SnackBarAction(
              label: isFil ? 'Tingnan' : 'View',
              textColor: Colors.white,
              onPressed: () => _onNavigateTab(2),
            ),
          ),
        );
      };
      monitoring.onNewAdvisoryReceived = (advisory) {
        if (!mounted) return;
        final currentAuth = context.read<AuthProvider>();
        if (currentAuth.isAdmin) return;
        final isFil = context.read<SettingsProvider>().isFilipino;
        final isCritical = advisory.severity == 'critical';
        final isWarning = advisory.severity == 'warning';
        final prefix = isCritical
            ? (isFil ? 'KRITIKAL (Manila DRRMO)' : 'CRITICAL — Manila DRRMO')
            : (isWarning
                ? (isFil ? 'BABALA (Manila DRRMO)' : 'WARNING — Manila DRRMO')
                : (isFil ? 'ABISO (Manila DRRMO)' : 'Manila DRRMO Advisory'));

        if (monitoring.liveAlertsEnabled) {
          showBrowserNotification(
            title: '$prefix: ${advisory.title}',
            body: '${advisory.area} — ${advisory.message}',
            tag: 'advisory-${advisory.id}',
          );
          playAlertChime(isCritical: isCritical);
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 7),
            backgroundColor: isCritical
                ? AppTheme.dangerRed
                : (isWarning ? AppTheme.warningAmber : AppTheme.primaryNavy),
            content: Text(
              '$prefix: ${advisory.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            action: SnackBarAction(
              label: isFil ? 'Tingnan' : 'View',
              textColor: Colors.white,
              onPressed: () => _onNavigateTab(2),
            ),
          ),
        );
      };
      monitoring.refreshAdvisoriesOnly();
      monitoring.refreshFloodCorridors();
      monitoring.refreshCheckinsOnly();
      emergency.refreshPublicShelters();
      if (monitoring.liveAlertsEnabled) {
        monitoring.ensureWebPushSubscribed();
      }
      monitoring.startAdvisoryPolling(
        shouldPoll: () =>
            mounted && _isOnline && !context.read<AuthProvider>().isAdmin,
      );

      auth.attachSyncHandlers(
        kitPayloadReader: kit.exportSyncPayload,
        kitBundleApplier: kit.applyRemoteSync,
        planApplier: emergency.applyRemotePlan,
        sheltersApplier: emergency.applyRemoteShelters,
        checkinsApplier: monitoring.applyRemoteCheckins,
        onLoggedOut: () async {
          await kit.resetLocalSession();
          await emergency.resetLocalSession();
          await monitoring.clearLocalSafetyLog();
        },
      );
    });
  }

  @override
  void dispose() {
    _incomingCallTimer?.cancel();
    _disposeConnectivity?.call();
    _disposeVisibility?.call();
    super.dispose();
  }

  void _onNavigateTab(int index) {
    setState(() {
      _currentIndex = index.clamp(0, 4);
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    // Strict RBAC UI separation: Admin sessions open directly into the dedicated
    // Admin & DRRM Operations Portal (never mixed with resident Go-Bag / Check-In UI).
    if (auth.isAdmin) {
      return const AdminDashboardScreen(isRootShell: true);
    }

    final kit = context.watch<KitProvider>();
    final monitoring = context.watch<MonitoringProvider>();
    final settings = context.watch<SettingsProvider>();

    final isDark = settings.isDarkMode;
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);
    final s = AppStrings(settings.isFilipino);

    final alertCount = kit.expiredItemsCount + kit.expiringSoonItemsCount;
    final hasActiveHazard = monitoring.isHazardActive;

    final selectedColor =
        isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;
    final navBg = isDark ? AppTheme.darkCard : Colors.white;
    final indicatorColor = isDark
        ? Colors.lightBlue.shade200.withAlpha(36)
        : AppTheme.primaryNavy.withAlpha(22);

    final List<Widget> screens = [
      HomeDashboardScreen(onNavigateTab: _onNavigateTab),
      const KitManagementScreen(),
      EmergencyMonitoringScreen(
        onOpenNearbyShelters: () => _onNavigateTab(3),
      ),
      const EvacuationMapScreen(),
      const SafetyHubScreen(),
    ];

    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 80;
    final showOfflineBanner = !_isOnline && !keyboardOpen;
    final showSyncRetryBanner = _isOnline &&
        !keyboardOpen &&
        (auth.sessionExpired ||
            (auth.isAuthenticated &&
                auth.pendingSyncCount > 0 &&
                !auth.isSyncing));

    final indexedBody = IndexedStack(
      key: _indexedStackKey,
      index: _currentIndex,
      children: screens,
    );

    // Keep a stable widget tree shape when connectivity or keyboard toggles,
    // and use a Builder *below* the outer Scaffold so nested tab Scaffolds
    // never double-subtract viewInsets.bottom (mobile keyboard height).
    final bodyContent = Column(
      children: [
        if (showOfflineBanner)
          _OfflineModeBanner(
            isFil: settings.isFilipino,
            pendingCount: auth.pendingSyncCount,
          )
        else if (showSyncRetryBanner)
          _PendingSyncBanner(
            isFil: settings.isFilipino,
            sessionExpired: auth.sessionExpired,
            pendingCount: auth.pendingSyncCount,
            onRetrySync: () => auth.syncNow(pushLocalKitFirst: false),
            onSignInAgain: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AccountSyncScreen()),
              );
            },
          ),
        Expanded(
          child: Builder(
            builder: (innerContext) {
              var mq = MediaQuery.of(innerContext).removeViewInsets(
                removeBottom: true,
              );
              if (showOfflineBanner || showSyncRetryBanner) {
                mq = mq.removePadding(removeTop: true);
              }
              return MediaQuery(
                data: mq,
                child: indexedBody,
              );
            },
          ),
        ),
      ],
    );

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            _DesktopSidebar(
              currentIndex: _currentIndex,
              onSelectTab: _onNavigateTab,
              alertCount: alertCount,
              hasActiveHazard: hasActiveHazard,
              isDark: isDark,
              settings: settings,
              auth: auth,
              s: s,
            ),
            VerticalDivider(
              width: 1,
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            ),
            Expanded(child: bodyContent),
          ],
        ),
      );
    }

    return Scaffold(
      body: bodyContent,
      floatingActionButton: keyboardOpen
          ? null
          : SizedBox(
              width: 54,
              height: 54,
              child: FloatingActionButton(
                heroTag: 'global_sos_fab',
                tooltip: s.sosDispatchTitle,
                backgroundColor: AppTheme.dangerRed,
                foregroundColor: Colors.white,
                elevation: 3,
                shape: const CircleBorder(),
                onPressed: () => SosSheet.show(context),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.emergency_rounded, size: 19),
                    const SizedBox(height: 1),
                    Text(
                      s.sosButtonLabel,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: navBg,
          border: Border(
            top: BorderSide(
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            height: 66,
            elevation: 0,
            selectedIndex: _currentIndex,
            onDestinationSelected: _onNavigateTab,
            backgroundColor: navBg,
            indicatorColor: indicatorColor,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded, color: selectedColor),
                label: s.navHome,
              ),
              NavigationDestination(
                icon: alertCount > 0
                    ? Badge(
                        label: Text('$alertCount'),
                        backgroundColor: AppTheme.dangerRed,
                        child: const Icon(Icons.backpack_outlined),
                      )
                    : const Icon(Icons.backpack_outlined),
                selectedIcon:
                    Icon(Icons.backpack_rounded, color: selectedColor),
                label: s.navKit,
              ),
              NavigationDestination(
                icon: hasActiveHazard
                    ? const Badge(
                        backgroundColor: AppTheme.dangerRed,
                        child: Icon(Icons.notifications_active_outlined),
                      )
                    : const Icon(Icons.notifications_active_outlined),
                selectedIcon: Icon(
                  Icons.notifications_active_rounded,
                  color: selectedColor,
                ),
                label: s.navMonitor,
              ),
              NavigationDestination(
                icon: const Icon(Icons.location_on_outlined),
                selectedIcon:
                    Icon(Icons.location_on_rounded, color: selectedColor),
                label: s.navMap,
              ),
              NavigationDestination(
                icon: const Icon(Icons.shield_outlined),
                selectedIcon: Icon(Icons.shield_rounded, color: selectedColor),
                label: s.navSafety,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelectTab;
  final int alertCount;
  final bool hasActiveHazard;
  final bool isDark;
  final SettingsProvider settings;
  final AuthProvider auth;
  final AppStrings s;

  const _DesktopSidebar({
    required this.currentIndex,
    required this.onSelectTab,
    required this.alertCount,
    required this.hasActiveHazard,
    required this.isDark,
    required this.settings,
    required this.auth,
    required this.s,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? AppTheme.darkCard : Colors.white;
    final subtle = isDark ? Colors.white60 : AppTheme.mutedSlate;

    final navItems = [
      (
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
        label: s.navHome,
        badgeCount: 0,
        showDot: false,
      ),
      (
        icon: Icons.backpack_outlined,
        selectedIcon: Icons.backpack_rounded,
        label: s.navKit,
        badgeCount: alertCount,
        showDot: false,
      ),
      (
        icon: Icons.notifications_active_outlined,
        selectedIcon: Icons.notifications_active_rounded,
        label: s.navMonitor,
        badgeCount: 0,
        showDot: hasActiveHazard,
      ),
      (
        icon: Icons.location_on_outlined,
        selectedIcon: Icons.location_on_rounded,
        label: s.navMap,
        badgeCount: 0,
        showDot: false,
      ),
      (
        icon: Icons.shield_outlined,
        selectedIcon: Icons.shield_rounded,
        label: s.navSafety,
        badgeCount: 0,
        showDot: false,
      ),
    ];

    return Container(
      width: 244,
      color: bg,
      padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand Logo Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppTheme.primaryNavy, AppTheme.primaryAccent],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.health_and_safety_rounded,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LifeCheckpoint',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: isDark ? Colors.white : AppTheme.primaryNavy,
                        ),
                      ),
                      Text(
                        s.appSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: subtle),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Prominent Panic-Proof Emergency SOS Button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.dangerRed,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.emergency_rounded, size: 20),
              label: Text(
                settings.isFilipino ? 'Tawag SOS / 911' : 'Emergency SOS',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => SosSheet.show(context),
            ),
          ),
          const SizedBox(height: 18),

          // Clean Nav Items
          Expanded(
            child: ListView.separated(
              itemCount: navItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, idx) {
                final item = navItems[idx];
                final active = currentIndex == idx;
                final activeBg = isDark
                    ? Colors.lightBlue.shade200.withAlpha(28)
                    : AppTheme.primaryNavy.withAlpha(14);
                final activeFg =
                    isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;
                final idleFg = isDark ? Colors.white60 : AppTheme.mutedSlate;

                return Material(
                  color: active ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onSelectTab(idx),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            active ? item.selectedIcon : item.icon,
                            size: 21,
                            color: active ? activeFg : idleFg,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              item.label,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: active
                                    ? (isDark
                                        ? Colors.white
                                        : AppTheme.primaryNavy)
                                    : (isDark
                                        ? Colors.white70
                                        : AppTheme.darkSlate),
                              ),
                            ),
                          ),
                          if (item.badgeCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.dangerRed,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '${item.badgeCount}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            )
                          else if (item.showDot)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppTheme.dangerRed,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          const Divider(height: 18),

          // Admin Portal Shortcut (ONLY visible when signed in as Admin)
          if (auth.isAdmin) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryAccent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.admin_panel_settings_rounded, size: 19),
                label: const Text(
                  'Admin Portal',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AdminDashboardScreen(),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Family Backup & Sync Tile
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () async {
              final goHome = await Navigator.push<bool>(
                context,
                MaterialPageRoute(builder: (_) => const AccountSyncScreen()),
              );
              if (goHome == true) {
                onSelectTab(0);
              }
            },
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    auth.isAdmin
                        ? Icons.admin_panel_settings_rounded
                        : (auth.isAuthenticated
                            ? Icons.cloud_done_rounded
                            : Icons.person_outline_rounded),
                    size: 19,
                    color: auth.isAdmin
                        ? AppTheme.primaryAccent
                        : (auth.isAuthenticated ? AppTheme.safeGreen : subtle),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          auth.isAdmin
                              ? (auth.fullName ?? 'Admin Account')
                              : (auth.isAuthenticated
                                  ? (auth.householdName ?? 'Family Synced')
                                  : (settings.isFilipino
                                      ? 'I-save sa Cloud'
                                      : 'Family Backup')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : AppTheme.darkSlate,
                          ),
                        ),
                        Text(
                          auth.isAdmin
                              ? 'Administrator'
                              : (auth.isAuthenticated
                                  ? 'Code: ${auth.inviteCode ?? '-'}'
                                  : (settings.isFilipino
                                      ? 'Mag-sign in o mag-sync'
                                      : 'Sign in to share & sync')),
                          style: TextStyle(fontSize: 11.5, color: subtle),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: subtle),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Language, Theme & Accessibility Controls
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => settings.toggleLanguage(),
                  child: Text(
                    settings.isFilipino ? 'FIL' : 'EN',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => settings.toggleDarkMode(),
                  child: Icon(
                    isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 18,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Tooltip(
                  message: settings.isFilipino
                      ? 'Malaking Teksto (Accessibility)'
                      : 'Large Text Mode (Accessibility)',
                  child: settings.isLargeText
                      ? FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.primaryAccent,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () => settings.toggleLargeText(),
                          child: const Text(
                            'A+',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () => settings.toggleLargeText(),
                          child: const Text(
                            'A+',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfflineModeBanner extends StatelessWidget {
  final bool isFil;
  final int pendingCount;

  const _OfflineModeBanner({
    required this.isFil,
    this.pendingCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: const Color(0xFF1E3A5F),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: Color(0xFF93C5FD),
                size: 17,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isFil
                      ? 'Offline Mode • Gumagana pa rin ang Go-Bag, Gabay, Hotlines at Plano. Awtomatikong magsi-sync kapag may signal.'
                      : 'Offline Mode • Your Go-Bag, Guides, Hotlines & Plan still work. Updates will sync when signal returns.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              if (pendingCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.warningAmber,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    isFil ? '$pendingCount nakapila' : '$pendingCount pending',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingSyncBanner extends StatelessWidget {
  final bool isFil;
  final bool sessionExpired;
  final int pendingCount;
  final VoidCallback onRetrySync;
  final VoidCallback onSignInAgain;

  const _PendingSyncBanner({
    required this.isFil,
    required this.sessionExpired,
    required this.pendingCount,
    required this.onRetrySync,
    required this.onSignInAgain,
  });

  @override
  Widget build(BuildContext context) {
    final bg = sessionExpired ? AppTheme.dangerRed : const Color(0xFFB45309);
    final msg = sessionExpired
        ? (isFil
            ? 'Nag-expire ang session — mag-sign in ulit upang ma-sync ang ${pendingCount > 0 ? '$pendingCount nakapilang update' : 'iyong account'}.'
            : 'Session expired — sign in again to sync ${pendingCount > 0 ? '$pendingCount queued update${pendingCount == 1 ? '' : 's'}' : 'your family data'}.')
        : (isFil
            ? '$pendingCount naka-save na update ang naghihintay ma-sync sa cloud.'
            : '$pendingCount saved update${pendingCount == 1 ? '' : 's'} waiting to sync to cloud.');
    return Container(
      width: double.infinity,
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              Icon(
                sessionExpired
                    ? Icons.lock_clock_rounded
                    : Icons.sync_problem_rounded,
                color: Colors.white,
                size: 17,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white.withAlpha(34),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: sessionExpired ? onSignInAgain : onRetrySync,
                child: Text(
                  sessionExpired
                      ? (isFil ? 'Mag-sign In' : 'Sign In')
                      : (isFil ? 'I-sync Ulit' : 'Retry Sync'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
