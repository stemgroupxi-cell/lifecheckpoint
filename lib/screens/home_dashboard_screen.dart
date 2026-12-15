import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/kit_budget_catalog.dart';
import '../models/emergency_contact.dart';
import '../models/evacuation_center.dart';
import '../models/kit_item.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/kit_provider.dart';
import '../providers/monitoring_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/action_feedback.dart';
import '../utils/app_strings.dart';
import '../utils/app_theme.dart';
import '../utils/pwa_bridge.dart';
import '../widgets/advisory_banner.dart';
import '../widgets/kit_barcode_scanner_sheet.dart';
import '../widgets/responsive_container.dart';
import 'account_sync_screen.dart';
import 'admin_dashboard_screen.dart';
import 'disaster_guide_screen.dart';
import 'emergency_plan_screen.dart';
import 'notifications_screen.dart';
import 'self_assessment_screen.dart';

class HomeDashboardScreen extends StatelessWidget {
  final Function(int) onNavigateTab;

  const HomeDashboardScreen({
    super.key,
    required this.onNavigateTab,
  });

  @override
  Widget build(BuildContext context) {
    final kit = context.watch<KitProvider>();
    final monitoring = context.watch<MonitoringProvider>();
    final settings = context.watch<SettingsProvider>();
    final emergency = context.watch<EmergencyProvider>();
    final auth = context.watch<AuthProvider>();

    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);
    final s = AppStrings(isFil);

    final readiness = kit.readinessPercentage;
    final expiredCount = kit.expiredItemsCount;
    final expiringSoonCount = kit.expiringSoonItemsCount;
    final missingCount = kit.missingItemsCount;
    final alertCount = expiredCount + expiringSoonCount;

    Color heroScoreColor;
    if (readiness >= 85) {
      heroScoreColor = const Color(0xFF4ADE80);
    } else if (readiness >= 50) {
      heroScoreColor = const Color(0xFFFBBF24);
    } else {
      heroScoreColor = const Color(0xFFF87171);
    }

    final isHazardAlert = monitoring.isHazardActive;
    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final appBarIconColor = isDark ? Colors.white : AppTheme.darkSlate;
    final chipBg = isDark ? AppTheme.darkElevated : AppTheme.surfaceBg;
    final chipBorder = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;

    return Scaffold(
      appBar: isDesktop
          ? null
          : AppBar(
              titleSpacing: 16,
              title: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppTheme.primaryNavy, AppTheme.primaryAccent],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.health_and_safety_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'LifeCheckpoint',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            letterSpacing: -0.3,
                            color: headingColor,
                          ),
                        ),
                        Text(
                          s.appSubtitle,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: subtleText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: InkWell(
                    onTap: () => settings.toggleLanguage(),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      constraints:
                          const BoxConstraints(minWidth: 42, minHeight: 34),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: chipBorder),
                      ),
                      child: Text(
                        isFil ? 'FIL' : 'EN',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: headingColor,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  icon: Icon(
                    isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    color: appBarIconColor,
                  ),
                  tooltip:
                      isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                  onPressed: () => settings.toggleDarkMode(),
                ),
                if (auth.isAdmin)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    icon: Icon(
                      Icons.admin_panel_settings_outlined,
                      color: isDark
                          ? Colors.lightBlue.shade200
                          : AppTheme.primaryAccent,
                    ),
                    tooltip: 'Admin & DRRM Portal',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminDashboardScreen(),
                        ),
                      );
                    },
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  icon: auth.pendingSyncCount > 0
                      ? Badge(
                          label: Text('${auth.pendingSyncCount}'),
                          backgroundColor: AppTheme.warningAmber,
                          child: Icon(
                            auth.isAuthenticated
                                ? Icons.cloud_sync_outlined
                                : Icons.person_outline_rounded,
                            color: appBarIconColor,
                          ),
                        )
                      : Icon(
                          auth.isAuthenticated
                              ? Icons.cloud_done_outlined
                              : Icons.person_outline_rounded,
                          color: auth.isAuthenticated
                              ? AppTheme.safeGreen
                              : appBarIconColor,
                        ),
                  tooltip: isFil ? 'Family Backup' : 'Family Backup & Sync',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AccountSyncScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  icon: alertCount > 0
                      ? Badge(
                          label: Text('$alertCount'),
                          backgroundColor: AppTheme.dangerRed,
                          child: Icon(
                            Icons.notifications_outlined,
                            color: appBarIconColor,
                          ),
                        )
                      : Icon(
                          Icons.notifications_outlined,
                          color: appBarIconColor,
                        ),
                  tooltip: s.replacementAlerts,
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 4),
              ],
            ),
      body: kit.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () async {
                await kit.loadItems();
                await monitoring.refreshLiveFeeds(
                  lat: emergency.userLat,
                  lng: emergency.userLng,
                );
                await emergency.refreshPublicShelters();
                if (auth.isAuthenticated) {
                  await auth.syncNow();
                }
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 32 : 16,
                  isDesktop ? 28 : 16,
                  isDesktop ? 32 : 16,
                  isDesktop ? 40 : 112,
                ),
                child: ResponsiveContainer(
                  maxWidth: 980,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Clean Desktop Header
                      if (isDesktop) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isFil
                                        ? 'Kahandaan ng Pamilya'
                                        : 'Family Preparedness',
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                      color: headingColor,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isFil
                                        ? 'Suriin ang Go-Bag, lagay ng panahon, at plano ng pamilya kahit walang internet.'
                                        : 'Track your emergency supplies, local alerts, and family plan — even offline.',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      color: subtleText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton.icon(
                              icon: alertCount > 0
                                  ? Badge(
                                      label: Text('$alertCount'),
                                      backgroundColor: AppTheme.dangerRed,
                                      child: const Icon(
                                        Icons.notifications_outlined,
                                        size: 19,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.notifications_outlined,
                                      size: 19,
                                    ),
                              label: Text(s.replacementAlerts),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const NotificationsScreen(),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 10),
                            FilledButton.icon(
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: Text(isFil ? 'I-update' : 'Refresh'),
                              onPressed: () async {
                                await monitoring.refreshLiveFeeds(
                                  lat: emergency.userLat,
                                  lng: emergency.userLng,
                                );
                                await emergency.refreshPublicShelters();
                                if (auth.isAuthenticated) {
                                  await auth.syncNow();
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                      ],

                      // Active Official DRRM Advisories (only shown when published by Admin)
                      if (monitoring.advisories.isNotEmpty) ...[
                        DrrmAdvisoryBannerList(
                          advisories: monitoring.advisories,
                          isDark: isDark,
                          isFil: isFil,
                          maxItems: 2,
                        ),
                        const SizedBox(height: 6),
                      ],

                      // Hero Go-Bag Readiness Card
                      _buildHeroReadinessCard(
                        context,
                        kit: kit,
                        auth: auth,
                        s: s,
                        readiness: readiness,
                        scoreColor: heroScoreColor,
                        missingCount: missingCount,
                        alertCount: alertCount,
                        isDesktop: isDesktop,
                        isFil: isFil,
                      ),
                      const SizedBox(height: 16),

                      // Today's Local Status Card
                      _buildLocalStatusCard(
                        context,
                        monitoring: monitoring,
                        emergency: emergency,
                        isHazardAlert: isHazardAlert,
                        isDark: isDark,
                        isFil: isFil,
                        headingColor: headingColor,
                        subtleText: subtleText,
                      ),

                      const SizedBox(height: 12),

                      // 1-Tap Quick Family Safety Check-In Strip (Home)
                      _buildQuickCheckInStrip(
                        context,
                        monitoring: monitoring,
                        emergency: emergency,
                        auth: auth,
                        isHazardAlert: isHazardAlert,
                        isDark: isDark,
                        isFil: isFil,
                        headingColor: headingColor,
                        subtleText: subtleText,
                      ),

                      const SizedBox(height: 12),

                      // Nearest Open Manila Shelter + Official Manila DRRMO Quick Card
                      _buildManilaQuickAccessCard(
                        context,
                        emergency: emergency,
                        isDark: isDark,
                        isFil: isFil,
                        headingColor: headingColor,
                        subtleText: subtleText,
                      ),

                      if (expiredCount > 0 || expiringSoonCount > 0) ...[
                        const SizedBox(height: 12),
                        _buildAlertBanner(
                          context,
                          kit,
                          expiredCount,
                          expiringSoonCount,
                          isDark,
                          isFil,
                        ),
                      ],

                      const SizedBox(height: 12),

                      // Smart "Next Best Step" Card (never duplicates the expiry banner above)
                      _buildNextBestStepCard(
                        context,
                        kit: kit,
                        emergency: emergency,
                        skipExpiredStep:
                            expiredCount > 0 || expiringSoonCount > 0,
                        isDark: isDark,
                        isFil: isFil,
                        headingColor: headingColor,
                        subtleText: subtleText,
                      ),

                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            s.quickToolsTitle,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: headingColor,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.safeGreen
                                  .withAlpha(isDark ? 36 : 18),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.offline_pin_outlined,
                                  size: 14,
                                  color: AppTheme.safeGreen,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isFil
                                      ? 'Gumagana Offline'
                                      : 'Works Offline',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.safeGreen,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      _buildQuickToolsGrid(
                        context,
                        s: s,
                        missingCount: missingCount,
                        alertCount: alertCount,
                        isDark: isDark,
                        isDesktop: isDesktop,
                        isFil: isFil,
                        headingColor: headingColor,
                        subtleText: subtleText,
                      ),

                      if (kIsWeb) ...[
                        const SizedBox(height: 16),
                        _PwaInstallBanner(
                          isDark: isDark,
                          isFil: isFil,
                          headingColor: headingColor,
                          subtleText: subtleText,
                        ),
                      ],

                      const SizedBox(height: 28),
                      Center(
                        child: Text(
                          isFil
                              ? 'LifeCheckpoint • Gabay ng Pamilya sa Lungsod ng Maynila'
                              : 'LifeCheckpoint • City of Manila Family Preparedness',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: subtleText.withAlpha(180),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildHeroReadinessCard(
    BuildContext context, {
    required KitProvider kit,
    required AuthProvider auth,
    required AppStrings s,
    required double readiness,
    required Color scoreColor,
    required int missingCount,
    required int alertCount,
    required bool isDesktop,
    required bool isFil,
  }) {
    final totalMembers = kit.householdProfile.totalPeople;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primaryNavy, AppTheme.primaryNavyDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryNavy.withAlpha(38),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: EdgeInsets.all(isDesktop ? 24 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Family size pill + Cloud Backup pill
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                onTap: () {
                  kit.setFilterStatus(ItemFilterStatus.all);
                  onNavigateTab(1);
                },
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(20),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.groups_outlined,
                        size: 15,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          isFil
                              ? 'Kit ($totalMembers tao • ${kit.budgetTier.shortBadge(true)} • ${KitBudgetCatalog.formatPhp(kit.estimatedRemainingCostPhp)})'
                              : 'Kit ($totalMembers • ${kit.budgetTier.shortBadge(false)} • ${KitBudgetCatalog.formatPhp(kit.estimatedRemainingCostPhp)} left)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => auth.isAdmin
                          ? const AdminDashboardScreen()
                          : const AccountSyncScreen(),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: auth.isAdmin
                        ? AppTheme.primaryAccent.withAlpha(200)
                        : (auth.isAuthenticated
                            ? AppTheme.safeGreen.withAlpha(160)
                            : Colors.white.withAlpha(18)),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: auth.isAdmin
                          ? const Color(0xFF93C5FD)
                          : (auth.isAuthenticated
                              ? const Color(0xFF86EFAC)
                              : Colors.white30),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        auth.isAdmin
                            ? Icons.admin_panel_settings_rounded
                            : (auth.isAuthenticated
                                ? Icons.cloud_done_rounded
                                : Icons.cloud_outlined),
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          auth.isAdmin
                              ? 'Admin Signed In • Open Portal'
                              : (auth.isAuthenticated
                                  ? (isFil
                                      ? 'Naka-sync • Code: ${auth.inviteCode ?? '-'}'
                                      : 'Synced • Family Code: ${auth.inviteCode ?? '-'}')
                                  : (auth.pendingSyncCount > 0
                                      ? (isFil
                                          ? 'Naka-save dito (${auth.pendingSyncCount} naghihintay)'
                                          : 'Saved on device (${auth.pendingSyncCount} pending)')
                                      : (isFil
                                          ? 'Naka-save • Mag-sign in'
                                          : 'Saved on device • Sign in'))),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Main Radial Score + Clear Action
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: isDesktop ? 112 : 94,
                height: isDesktop ? 112 : 94,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: (readiness / 100).clamp(0.0, 1.0),
                      strokeWidth: 9,
                      backgroundColor: Colors.white.withAlpha(24),
                      color: scoreColor,
                      strokeCap: StrokeCap.round,
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${readiness.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: isDesktop ? 27 : 23,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isFil ? 'HANDA' : 'READY',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.0,
                              color: scoreColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: isDesktop ? 24 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.weightedScoreLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.readinessStatus(readiness),
                      style: TextStyle(
                        fontSize: isDesktop ? 22 : 19,
                        fontWeight: FontWeight.w800,
                        color: scoreColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isFil
                          ? '${kit.packedItemsCount} sa ${kit.totalItemsCount} gamit ang handa na. $missingCount pa ang kulang.'
                          : '${kit.packedItemsCount} of ${kit.totalItemsCount} essentials packed • $missingCount left to pack.',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Colors.white70,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppTheme.primaryNavy,
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                          ),
                          icon: const Icon(Icons.backpack_outlined, size: 17),
                          label: Text(
                            isFil ? 'Go-Bag' : 'Update Go-Bag',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onPressed: () {
                            kit.setFilterStatus(ItemFilterStatus.all);
                            onNavigateTab(1);
                          },
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 9,
                            ),
                          ),
                          icon: const Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 17,
                          ),
                          label: Text(
                            isFil ? 'I-scan' : 'Scan Item',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onPressed: () => KitBarcodeScannerSheet.show(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 3 Clean KPI Mini-Tiles
          Row(
            children: [
              Expanded(
                child: _buildHeroMetricTile(
                  icon: Icons.check_circle_outline_rounded,
                  label: isFil ? 'Handa' : 'Packed',
                  value: '${kit.packedItemsCount}/${kit.totalItemsCount}',
                  sub: isFil ? 'nakahanda' : 'items ready',
                  accent: const Color(0xFF38BDF8),
                  onTap: () {
                    kit.setFilterStatus(ItemFilterStatus.packed);
                    onNavigateTab(1);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildHeroMetricTile(
                  icon: Icons.playlist_add_outlined,
                  label: isFil ? 'Kulang' : 'To Pack',
                  value: '$missingCount',
                  sub: isFil ? 'i-tap dito' : 'tap to view',
                  accent: const Color(0xFFFBBF24),
                  onTap: () {
                    kit.setFilterStatus(ItemFilterStatus.missing);
                    onNavigateTab(1);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildHeroMetricTile(
                  icon: Icons.schedule_rounded,
                  label: isFil ? 'Palitan' : 'Expiring',
                  value: '$alertCount',
                  sub: alertCount > 0
                      ? (isFil ? 'suriin agad' : 'needs review')
                      : (isFil ? 'maayos' : 'all good'),
                  accent: alertCount > 0
                      ? const Color(0xFFF87171)
                      : const Color(0xFF4ADE80),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroMetricTile({
    required IconData icon,
    required String label,
    required String value,
    required String sub,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withAlpha(22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: accent),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalStatusCard(
    BuildContext context, {
    required MonitoringProvider monitoring,
    required EmergencyProvider emergency,
    required bool isHazardAlert,
    required bool isDark,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    final accent = isHazardAlert
        ? (isDark ? Colors.red.shade300 : AppTheme.dangerRed)
        : (isDark ? Colors.green.shade300 : AppTheme.safeGreen);

    final isInMetroManila = emergency.userLat >= 14.35 &&
        emergency.userLat <= 14.85 &&
        emergency.userLng >= 120.80 &&
        emergency.userLng <= 121.20;
    final areaName = emergency.hasLiveGps
        ? (isInMetroManila
            ? (isFil ? 'Iyong Lokasyon (Maynila)' : 'Your Area (Manila)')
            : (isFil ? 'Iyong Live GPS' : 'Your Live GPS'))
        : (isFil ? 'Lungsod ng Maynila' : 'City of Manila');

    final w = monitoring.weather;
    final String weatherLine;
    if (w != null) {
      final feels = isFil
          ? 'Ramdam ${w.apparentTemperatureC.toStringAsFixed(0)}°C'
          : 'Feels ${w.apparentTemperatureC.toStringAsFixed(0)}°C';
      final rainPart = w.rainChance6hPct >= 30
          ? ' • ${w.rainChance6hPct}% ${isFil ? 'ulan (6h)' : 'rain (6h)'}'
          : '';
      weatherLine =
          '$areaName • ${w.temperatureC.toStringAsFixed(0)}°C ($feels) • ${monitoring.localizedWeatherCondition(isFil)}$rainPart';
    } else {
      weatherLine = isFil
          ? 'I-tap para makita ang panahon, heat index, lindol, at family check-in'
          : 'Tap to view Manila weather, heat index, earthquakes & check-in';
    }

    return Material(
      color: isHazardAlert
          ? (isDark
              ? AppTheme.dangerRed.withAlpha(36)
              : const Color(0xFFFEF2F2))
          : (isDark ? AppTheme.darkCard : Colors.white),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => onNavigateTab(2),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isHazardAlert
                  ? AppTheme.dangerRed.withAlpha(150)
                  : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withAlpha(isDark ? 45 : 22),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isHazardAlert
                      ? Icons.warning_amber_rounded
                      : Icons.wb_sunny_outlined,
                  color: accent,
                  size: 23,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            monitoring.friendlyStatusLabel(isFil),
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      weatherLine,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: subtleText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: subtleText,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlertBanner(
    BuildContext context,
    KitProvider kit,
    int expired,
    int expiringSoon,
    bool isDark,
    bool isFil,
  ) {
    final hasExpired = expired > 0;
    final accent = hasExpired
        ? (isDark ? Colors.red.shade300 : AppTheme.dangerRed)
        : (isDark ? Colors.amber.shade300 : AppTheme.warningAmber);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: hasExpired
            ? (isDark
                ? AppTheme.dangerRed.withAlpha(38)
                : const Color(0xFFFEF2F2))
            : (isDark
                ? AppTheme.warningAmber.withAlpha(38)
                : const Color(0xFFFFFBEB)),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withAlpha(130)),
      ),
      child: Row(
        children: [
          Icon(
            hasExpired ? Icons.error_outline_rounded : Icons.schedule_rounded,
            color: accent,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasExpired
                      ? (isFil
                          ? '$expired paso at $expiringSoon malapit ma-expire'
                          : '$expired expired & $expiringSoon expiring soon')
                      : (isFil
                          ? '$expiringSoon gamit ang malapit ma-expire'
                          : '$expiringSoon item(s) expiring within ${kit.expiryAlertDays} days'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isFil
                      ? 'Palitan ang lumang tubig, pagkain, o gamot sa Go-Bag.'
                      : 'Check and replace old food, water, or medicine.',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white70 : AppTheme.mutedSlate,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  hasExpired ? AppTheme.dangerRed : AppTheme.warningAmber,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NotificationsScreen()),
              );
            },
            child: Text(
              isFil ? 'Tingnan' : 'Review',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickToolsGrid(
    BuildContext context, {
    required AppStrings s,
    required int missingCount,
    required int alertCount,
    required bool isDark,
    required bool isDesktop,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    final cards = [
      _buildToolCard(
        isDark: isDark,
        headingColor: headingColor,
        subtleText: subtleText,
        icon: Icons.menu_book_rounded,
        iconColor: isDark ? Colors.purple.shade200 : const Color(0xFF7C3AED),
        title: s.disasterGuides,
        subtitle: isFil
            ? 'Pangkalahatan, Baha, Sunog, Lindol'
            : 'General, Flood, Fire, Quake',
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DisasterGuideScreen()),
          );
        },
      ),
      _buildToolCard(
        isDark: isDark,
        headingColor: headingColor,
        subtleText: subtleText,
        icon: Icons.home_work_outlined,
        iconColor: isDark ? Colors.lightBlue.shade200 : AppTheme.primaryAccent,
        title: s.householdPlan,
        subtitle: isFil
            ? 'Tagpuan, shutoff at ICE card'
            : 'Meeting points, shutoffs & ICE',
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const EmergencyPlanScreen()),
          );
        },
      ),
      _buildToolCard(
        isDark: isDark,
        headingColor: headingColor,
        subtleText: subtleText,
        icon: Icons.event_repeat_rounded,
        iconColor: alertCount > 0
            ? (isDark ? Colors.red.shade300 : AppTheme.dangerRed)
            : (isDark ? Colors.amber.shade300 : AppTheme.warningAmber),
        title: s.replacementAlerts,
        subtitle: alertCount > 0
            ? (isFil
                ? '$alertCount palitan • Eat & Rotate / LGU'
                : '$alertCount alerts • Eat & Rotate / LGU')
            : (isFil
                ? '$missingCount kulang • LGU Kit Support'
                : '$missingCount left • Eat & Rotate / LGU'),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          );
        },
      ),
      _buildToolCard(
        isDark: isDark,
        headingColor: headingColor,
        subtleText: subtleText,
        icon: Icons.fact_check_outlined,
        iconColor: isDark ? Colors.tealAccent : const Color(0xFF0F766E),
        title: s.readinessAudit,
        subtitle: isFil
            ? 'Suriin ang handa at mag-rate'
            : 'Category breakdown & feedback',
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SelfAssessmentScreen()),
          );
        },
      ),
    ];

    if (isDesktop) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 14),
            Expanded(child: cards[1]),
            const SizedBox(width: 14),
            Expanded(child: cards[2]),
            const SizedBox(width: 14),
            Expanded(child: cards[3]),
          ],
        ),
      );
    }

    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 12),
              Expanded(child: cards[1]),
            ],
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: 12),
              Expanded(child: cards[3]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToolCard({
    required bool isDark,
    required Color headingColor,
    required Color subtleText,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isDark ? AppTheme.darkCard : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            ),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: iconColor.withAlpha(isDark ? 42 : 20),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: iconColor, size: 22),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: subtleText.withAlpha(150),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: headingColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: subtleText),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickCheckInStrip(
    BuildContext context, {
    required MonitoringProvider monitoring,
    required EmergencyProvider emergency,
    required AuthProvider auth,
    required bool isHazardAlert,
    required bool isDark,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    final latest =
        monitoring.safetyLog.isNotEmpty ? monitoring.safetyLog.first : null;
    final latestStatus = latest?['status'];
    final isAssisted = (latest?['acknowledgedAt'] ?? '').isNotEmpty;
    final activeReplyEntry = monitoring.latestActiveDispatchReply;
    final activeReply = (activeReplyEntry?['dispatchReply'] ?? '').trim();
    final activeReplyBy =
        (activeReplyEntry?['dispatchRepliedBy'] ?? 'Manila DRRMO').trim();
    final activeReplyAt =
        DateTime.tryParse(activeReplyEntry?['dispatchRepliedAt'] ?? '');
    final statusBadgeColor = isAssisted
        ? (isDark ? Colors.tealAccent : Colors.teal.shade700)
        : (latestStatus == 'SAFE' ? AppTheme.safeGreen : AppTheme.dangerRed);
    final statusBadgeLabel = isAssisted
        ? (isFil ? 'DRRM Tinugunan ✓' : 'DRRM Assisted ✓')
        : (latestStatus == 'SAFE'
            ? (isFil ? 'Huli: Ligtas' : 'Last: Safe')
            : (isFil ? 'Huli: Humingi ng Tulong' : 'Last: Help Sent'));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: activeReply.isNotEmpty
              ? Colors.teal.shade600.withAlpha(180)
              : (isHazardAlert
                  ? AppTheme.warningAmber.withAlpha(170)
                  : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder)),
          width: (activeReply.isNotEmpty || isHazardAlert) ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.family_restroom_rounded,
                size: 19,
                color: isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isFil
                      ? 'Mabilisang Family Check-In'
                      : 'Quick Family Check-In',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: headingColor,
                  ),
                ),
              ),
              if (latestStatus != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusBadgeColor.withAlpha(isDark ? 45 : 20),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    statusBadgeLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: statusBadgeColor,
                    ),
                  ),
                ),
            ],
          ),
          if (activeReply.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Colors.teal.withAlpha(isDark ? 45 : 18),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.teal.shade600.withAlpha(140)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.support_agent_rounded,
                        size: 17,
                        color:
                            isDark ? Colors.tealAccent : Colors.teal.shade800,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          isFil
                              ? 'TUGON MULA SA MANILA DRRMO'
                              : 'MANILA DRRMO RESCUE UPDATE',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.3,
                            color: isDark
                                ? Colors.tealAccent
                                : Colors.teal.shade800,
                          ),
                        ),
                      ),
                      if (activeReplyAt != null)
                        Text(
                          DateFormat('h:mm a').format(activeReplyAt.toLocal()),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: subtleText,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    activeReply,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: headingColor,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '— $activeReplyBy',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: subtleText,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.safeGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isFil ? 'Ligtas Kami' : "I'm Safe",
                      maxLines: 1,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  onPressed: () async {
                    if (!emergency.hasLiveGps && !emergency.isLocating) {
                      await emergency.detectLiveGps().timeout(
                            const Duration(milliseconds: 2500),
                            onTimeout: () => false,
                          );
                    }
                    await monitoring.addSafetyCheckIn(
                      'SAFE',
                      isFil
                          ? 'Ligtas ang lahat ng kasama sa bahay.'
                          : 'Everyone in the household is safe.',
                      latitude: emergency.userLat,
                      longitude: emergency.userLng,
                      authorName: auth.fullName ?? 'Family Member',
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: AppTheme.safeGreen,
                        content: Text(
                          isFil
                              ? 'Naitala: Ligtas kami!'
                              : "Check-in saved: I'm Safe!",
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.dangerRed,
                    side: BorderSide(color: AppTheme.dangerRed.withAlpha(160)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.sos_rounded, size: 18),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isFil ? 'Kailangan ng Tulong' : 'Need Help',
                      maxLines: 1,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  onPressed: () => _confirmQuickHelpDialog(
                    context,
                    monitoring,
                    emergency,
                    auth,
                    isFil,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _confirmQuickHelpDialog(
    BuildContext context,
    MonitoringProvider monitoring,
    EmergencyProvider emergency,
    AuthProvider auth,
    bool isFil,
  ) {
    final presets = isFil
        ? const [
            (
              label: 'Baha — 2nd Floor',
              text:
                  'Tumataas ang baha — nasa 2nd floor / bubong kami. Kailangan ng rescue.',
            ),
            (
              label: 'Medikal / Ambulansya',
              text:
                  'Medikal na emergency (senior / bata / sugatan) — kailangan ng ambulansya.',
            ),
            (
              label: 'Na-trap / Kailangan ng Bangka',
              text:
                  'Na-trap sa baha o debris — kailangan ng bangka o Manila DRRMO rescue team.',
            ),
            (
              label: 'Kulang Tubig / Pagkain',
              text:
                  'Paubos na ang inuming tubig, pagkain, o gamot — kailangan ng relief supplies.',
            ),
            (
              label: 'Low Battery (<15%)',
              text:
                  'Mababa na ang baterya (<15%) — baka ma-offline maya-maya. Pakitingnan ang GPS namin.',
            ),
          ]
        : const [
            (
              label: 'Flooded — 2nd Floor',
              text:
                  'Floodwater rising — stranded on 2nd floor / rooftop. Need rescue.',
            ),
            (
              label: 'Medical Emergency',
              text:
                  'Medical emergency (senior / child / injury) — need urgent ambulance.',
            ),
            (
              label: 'Trapped / Need Boat',
              text:
                  'Trapped by flood or debris — need Manila DRRMO boat / rescue team.',
            ),
            (
              label: 'Need Water / Meds',
              text:
                  'Running low on drinking water, food, or medicine — need relief supplies.',
            ),
            (
              label: 'Low Battery (<15%)',
              text:
                  'Phone battery below 15% — may go offline soon. Please check our GPS.',
            ),
          ];
    final noteCtrl = TextEditingController(
      text: isFil
          ? 'Nangangailangan ng tulong o suplay sa aming lokasyon.'
          : 'Need urgent assistance or supplies at our current location.',
    );
    final rawDefaultPhone = (auth.phoneNumber ?? '').trim().isNotEmpty
        ? auth.phoneNumber!.trim()
        : (emergency.personalContacts.isNotEmpty
            ? emergency.personalContacts.first.phoneNumber
            : '');
    final defaultDigits = rawDefaultPhone.replaceAll(RegExp(r'\D'), '');
    final phoneCtrl = TextEditingController(
      text: defaultDigits.length > 11
          ? defaultDigits.substring(0, 11)
          : defaultDigits,
    );
    final dialogScrollCtrl = ScrollController();
    String? phoneError;
    int? selectedPreset;

    if (!emergency.hasLiveGps && !emergency.isLocating) {
      emergency.detectLiveGps();
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Consumer<EmergencyProvider>(
          builder: (ctx, em, _) {
            final acc = em.gpsAccuracyMeters != null
                ? ' (±${em.gpsAccuracyMeters!.round()}m)'
                : '';
            final gpsColor = em.hasLiveGps
                ? AppTheme.safeGreen
                : (em.isLocating
                    ? AppTheme.primaryAccent
                    : AppTheme.warningAmber);
            final gpsLabel = em.hasLiveGps
                ? (isFil
                    ? 'Live GPS naka-lock$acc • ${em.userLat.toStringAsFixed(4)}, ${em.userLng.toStringAsFixed(4)}'
                    : 'Live GPS locked$acc • ${em.userLat.toStringAsFixed(4)}, ${em.userLng.toStringAsFixed(4)}')
                : (em.isLocating
                    ? (isFil
                        ? 'Kinukuha ang live GPS mo...'
                        : 'Locking live GPS...')
                    : (isFil
                        ? 'Manila Ref (walang GPS) — I-tap para subukan ulit'
                        : 'Manila Ref (GPS off) — Tap to retry live GPS'));

            return AlertDialog(
              title: Text(
                isFil ? 'Magpadala ng Need Help Alert?' : 'Send Need Help Alert?',
              ),
              content: SingleChildScrollView(
                controller: dialogScrollCtrl,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isFil
                          ? 'Ipapaalam nito sa iyong pamilya at sa DRRM Portal ang iyong lokasyon at mensahe.'
                          : 'This notifies your synced family and the DRRM Admin Portal with your GPS location.',
                      style: const TextStyle(fontSize: 13.5),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: em.isLocating ? null : () => em.detectLiveGps(),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: gpsColor.withAlpha(24),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: gpsColor.withAlpha(95)),
                        ),
                        child: Row(
                          children: [
                            if (em.isLocating)
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: gpsColor,
                                ),
                              )
                            else
                              Icon(
                                em.hasLiveGps
                                    ? Icons.gps_fixed_rounded
                                    : Icons.gps_not_fixed_rounded,
                                size: 15,
                                color: gpsColor,
                              ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                gpsLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: gpsColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isFil ? '1-Tap Sitwasyon:' : '1-Tap Quick Situation:',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.dangerRed,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(presets.length, (i) {
                        final isSel = selectedPreset == i;
                        return ChoiceChip(
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          selected: isSel,
                          selectedColor: AppTheme.dangerRed,
                          label: Text(
                            presets[i].label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  isSel ? FontWeight.w700 : FontWeight.w500,
                              color: isSel ? Colors.white : null,
                            ),
                          ),
                          onSelected: (_) {
                            setDialogState(() {
                              selectedPreset = i;
                              noteCtrl.text = presets[i].text;
                            });
                          },
                        );
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      onChanged: (_) {
                        if (selectedPreset != null) {
                          setDialogState(() => selectedPreset = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: isFil ? 'Detalye / Mensahe' : 'Situation Note',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(11),
                      ],
                      onChanged: (_) {
                        if (phoneError != null) {
                          setDialogState(() => phoneError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: isFil
                            ? 'Mobile (11 digits, Opsyonal)'
                            : 'Mobile (11 digits, Optional)',
                        hintText: '09171234567',
                        errorText: phoneError,
                        errorMaxLines: 2,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(isFil ? 'Kanselahin' : 'Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.dangerRed,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final msg = noteCtrl.text.trim();
                    final phone = phoneCtrl.text.trim();
                    if (phone.isNotEmpty &&
                        !RegExp(r'^09\d{9}$').hasMatch(phone)) {
                      setDialogState(
                        () => phoneError = isFil
                            ? 'Maglagay ng 11-digit PH mobile na nagsisimula sa 09 (hal. 09171234567).'
                            : 'Enter an 11-digit PH mobile starting with 09 (e.g. 09171234567).',
                      );
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (dialogScrollCtrl.hasClients) {
                          dialogScrollCtrl.animateTo(
                            dialogScrollCtrl.position.maxScrollExtent,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          );
                        }
                      });
                      return;
                    }
                    final lat = em.userLat;
                    final lng = em.userLng;
                    final lockedGps = em.hasLiveGps;
                    Navigator.pop(ctx);
                    if (phone.isNotEmpty && em.personalContacts.isEmpty) {
                      em.addPersonalContact(
                        EmergencyContact(
                          id: 'sos_callback_${DateTime.now().millisecondsSinceEpoch}',
                          name: (auth.fullName ?? 'Household Mobile').trim(),
                          agencyOrRelationship: isFil
                              ? 'Sariling Mobile (SOS Callback)'
                              : 'Household Mobile (SOS Callback)',
                          phoneNumber: phone,
                          category: ContactCategory.familyAndPersonal,
                          isDefault: false,
                        ),
                      );
                    }
                    await monitoring.addSafetyCheckIn(
                      'NEED ASSISTANCE',
                      msg,
                      latitude: lat,
                      longitude: lng,
                      contactPhone: phone.isNotEmpty ? phone : null,
                      authorName: auth.fullName ?? 'Family Member',
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: AppTheme.dangerRed,
                          content: Text(
                            isFil
                                ? (lockedGps
                                    ? 'Naipadala ang Need Help alert gamit ang Live GPS!'
                                    : 'Naipadala ang Need Help alert!')
                                : (lockedGps
                                    ? 'Need Help alert logged with Live GPS!'
                                    : 'Need Help alert logged!'),
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(isFil ? 'Ipadala Ngayon' : 'Send Alert'),
                ),
              ],
            );
          },
        ),
      ),
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 350), () {
        noteCtrl.dispose();
        phoneCtrl.dispose();
        dialogScrollCtrl.dispose();
      });
    });
  }

  Widget _buildManilaQuickAccessCard(
    BuildContext context, {
    required EmergencyProvider emergency,
    required bool isDark,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    final openShelters = emergency.allEvacuationCenters
        .where(
          (c) => c.facilityType == FacilityType.evacuationShelter && c.isOpen,
        )
        .toList();
    openShelters.sort(
      (a, b) => emergency
          .distanceToCenterKm(a)
          .compareTo(emergency.distanceToCenterKm(b)),
    );
    final nearest = openShelters.isNotEmpty ? openShelters.first : null;
    final distKm =
        nearest != null ? emergency.distanceToCenterKm(nearest) : null;
    final bearing = nearest != null ? emergency.bearingToCenter(nearest) : null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (nearest != null) ...[
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onNavigateTab(3),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Colors.teal.withAlpha(isDark ? 45 : 20),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.roofing_rounded,
                      size: 20,
                      color: isDark ? Colors.tealAccent : Colors.teal.shade700,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFil
                              ? 'Pinakamalapit na Bukas na Shelter (Maynila)'
                              : 'Nearest Open Manila Shelter',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.tealAccent
                                : Colors.teal.shade700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          nearest.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: headingColor,
                          ),
                        ),
                        Text(
                          '${distKm!.toStringAsFixed(1)} km $bearing • ${nearest.occupancyStatusLabel(isFil)}${nearest.capacityPeople > 0 ? ' (${nearest.currentOccupancy}/${nearest.capacityPeople})' : ''} • ${nearest.address}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: subtleText),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: subtleText,
                  ),
                ],
              ),
            ),
            const Divider(height: 18),
          ],
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryNavy,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.call_rounded, size: 16),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Manila DRRMO (02) 8568-6909',
                      maxLines: 1,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  onPressed: () => ActionFeedback.callWithFeedback(
                    context,
                    emergency,
                    '(02) 8568-6909',
                    'Manila DRRMO',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? Colors.white : AppTheme.darkSlate,
                  side: BorderSide(
                    color: isDark ? Colors.white38 : AppTheme.lightBorder,
                  ),
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                icon: const Icon(Icons.phone_in_talk_rounded, size: 16),
                label: Text(
                  isFil ? 'Hotlines' : 'Hotlines',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => onNavigateTab(4),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNextBestStepCard(
    BuildContext context, {
    required KitProvider kit,
    required EmergencyProvider emergency,
    required bool skipExpiredStep,
    required bool isDark,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    late final String title;
    late final String subtitle;
    late final String ctaLabel;
    late final IconData icon;
    late final Color accent;
    late final VoidCallback onTap;

    if (!skipExpiredStep && kit.expiredItems.isNotEmpty) {
      final firstExp = kit.expiredItems.first;
      title = isFil
          ? 'Susunod na Hakbang: Palitan ang ${firstExp.name}'
          : 'Next Best Step: Replace ${firstExp.name}';
      subtitle = isFil
          ? 'Paso na ito — palitan agad para tumaas ang kahandaan ng Go-Bag.'
          : 'Expired supplies reduce your readiness score — mark restocked in 1 tap.';
      ctaLabel = isFil ? 'Palitan' : 'Fix Now';
      icon = Icons.autorenew_rounded;
      accent = AppTheme.dangerRed;
      onTap = () {
        kit.setFilterStatus(ItemFilterStatus.expired);
        onNavigateTab(1);
      };
    } else if (kit.missingItems.isNotEmpty) {
      final sortedMissing = List<KitItem>.from(kit.missingItems)
        ..sort(
          (a, b) =>
              b.category.priorityWeight.compareTo(a.category.priorityWeight),
        );
      final top = sortedMissing.first;
      title = isFil
          ? 'Susunod na Hakbang: I-pack ang ${top.name}'
          : 'Next Best Step: Pack ${top.name}';
      subtitle = isFil
          ? 'Kailangan ng ${top.targetQuantity} ${top.unit} (${sortedMissing.length} gamit pa ang kulang).'
          : 'Target: ${top.targetQuantity} ${top.unit} • High-priority survival item.';
      ctaLabel = isFil ? 'Buksan' : 'Pack Now';
      icon = Icons.tips_and_updates_rounded;
      accent = AppTheme.primaryAccent;
      onTap = () {
        kit.setFilterStatus(ItemFilterStatus.missing);
        onNavigateTab(1);
      };
    } else if (emergency.emergencyPlan.primaryMeetingPoint.trim().isEmpty) {
      title = isFil
          ? 'Susunod na Hakbang: Itakda ang Tagpuan ng Pamilya'
          : 'Next Best Step: Set Your Family Meeting Point';
      subtitle = isFil
          ? 'Ilagay kung saan magkikita ang pamilya kung magkahiwalay o mawalan ng signal.'
          : 'Save your assembly point, utility shutoffs & ICE blood types offline.';
      ctaLabel = isFil ? 'Itakda' : 'Set Plan';
      icon = Icons.flag_outlined;
      accent = Colors.teal.shade700;
      onTap = () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const EmergencyPlanScreen()),
        );
      };
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withAlpha(isDark ? 32 : 14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withAlpha(isDark ? 110 : 70)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: accent.withAlpha(isDark ? 50 : 26),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: headingColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: subtleText),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: onTap,
            child: Text(
              ctaLabel,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _PwaInstallBanner extends StatefulWidget {
  final bool isDark;
  final bool isFil;
  final Color headingColor;
  final Color subtleText;

  const _PwaInstallBanner({
    required this.isDark,
    required this.isFil,
    required this.headingColor,
    required this.subtleText,
  });

  @override
  State<_PwaInstallBanner> createState() => _PwaInstallBannerState();
}

class _PwaInstallBannerState extends State<_PwaInstallBanner> {
  static const String _dismissKey = 'lifecheckpoint_pwa_install_dismissed_v1';
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _checkVisibility();
  }

  Future<void> _checkVisibility() async {
    if (isRunningAsInstalledPwa()) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getBool(_dismissKey) ?? false;
      if (!dismissed && mounted) {
        setState(() => _visible = true);
      }
    } catch (_) {}
  }

  Future<void> _dismiss() async {
    setState(() => _visible = false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_dismissKey, true);
    } catch (_) {}
  }

  Future<void> _handleInstall() async {
    if (canTriggerNativePwaInstall()) {
      final accepted = await triggerNativePwaInstall();
      if (accepted && mounted) {
        setState(() => _visible = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppTheme.safeGreen,
            content: Text('LifeCheckpoint installed on your device!'),
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    final ios = isIosBrowser();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.isFil
              ? 'I-install ang LifeCheckpoint sa Telepono'
              : 'Install LifeCheckpoint (Works Offline)',
        ),
        content: Text(
          ios
              ? (widget.isFil
                  ? 'Sa iPhone Safari:\n1. I-tap ang Share button sa ibaba.\n2. Piliin ang "Add to Home Screen" at i-tap ang Add.'
                  : 'On iPhone Safari:\n1. Tap the Share button at the bottom.\n2. Tap "Add to Home Screen", then tap Add.')
              : (widget.isFil
                  ? 'Sa Chrome / Edge:\n1. I-tap ang Menu (⋮) o Install icon sa address bar.\n2. Piliin ang "Install app" o "Add to Home screen".'
                  : 'On Android Chrome / Desktop:\n1. Tap the browser Menu (⋮) or Install icon in the address bar.\n2. Select "Install app" or "Add to Home screen".'),
          style: const TextStyle(height: 1.45),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(widget.isFil ? 'Naintindihan' : 'Got It'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppTheme.primaryNavy.withAlpha(widget.isDark ? 65 : 18),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.install_mobile_rounded,
                color: widget.isDark
                    ? Colors.lightBlue.shade200
                    : AppTheme.primaryNavy,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isFil
                        ? 'I-save sa Home Screen (Gumagana Offline)'
                        : 'Save App to Home Screen (Works Offline)',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: widget.headingColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.isFil
                        ? 'Buksan agad kahit walang signal o kuryente.'
                        : 'Launch instantly like a native app during brownouts.',
                    style: TextStyle(fontSize: 12.5, color: widget.subtleText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: _handleInstall,
              child: Text(widget.isFil ? 'I-install' : 'Install'),
            ),
            IconButton(
              icon: Icon(Icons.close_rounded, size: 18, color: widget.subtleText),
              tooltip: widget.isFil ? 'Isara' : 'Dismiss',
              onPressed: _dismiss,
            ),
          ],
        ),
      ),
    );
  }
}
