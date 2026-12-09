import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/emergency_contact.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/monitoring_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/action_feedback.dart';
import '../utils/app_theme.dart';
import '../utils/pwa_bridge.dart';
import '../widgets/advisory_banner.dart';
import '../widgets/data_source_disclaimer.dart';
import '../widgets/responsive_container.dart';
import 'disaster_guide_screen.dart';

class EmergencyMonitoringScreen extends StatelessWidget {
  final VoidCallback? onOpenNearbyShelters;

  const EmergencyMonitoringScreen({super.key, this.onOpenNearbyShelters});

  String _formatCachedAge(DateTime? ts, bool isFil) {
    if (ts == null) return '';
    final diff = DateTime.now().difference(ts);
    if (diff.inMinutes < 1) return isFil ? 'ngayon lang' : 'just now';
    if (diff.inMinutes < 60) {
      return isFil ? '${diff.inMinutes} min nakalipas' : '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24) {
      return isFil ? '${diff.inHours} oras nakalipas' : '${diff.inHours}h ago';
    }
    return DateFormat('MMM d, h:mm a').format(ts.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final mon = context.watch<MonitoringProvider>();
    final settings = context.watch<SettingsProvider>();
    final emergency = context.watch<EmergencyProvider>();
    final auth = context.watch<AuthProvider>();
    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;

    final isAlert = mon.isHazardActive;
    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final accentNavy = isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;

    final isInMetroManila = emergency.userLat >= 14.35 &&
        emergency.userLat <= 14.85 &&
        emergency.userLng >= 120.80 &&
        emergency.userLng <= 121.20;
    final areaLabel = emergency.hasLiveGps
        ? (isInMetroManila
            ? (isFil ? 'Iyong Lokasyon (Maynila)' : 'Your Location (Manila)')
            : (isFil ? 'Iyong Live GPS' : 'Your Live GPS'))
        : (isFil ? 'Lungsod ng Maynila' : 'City of Manila');

    final isOffline = mon.isOfflineMode || !isDeviceOnline();
    final cachedAge = _formatCachedAge(mon.lastUpdated, isFil);
    final syncText = isOffline
        ? (mon.lastUpdated != null
            ? (isFil
                ? 'Offline • Naka-save $cachedAge'
                : 'Offline • Saved $cachedAge')
            : (isFil
                ? 'Offline • Naka-save na datos'
                : 'Offline • Showing saved info'))
        : (isFil
            ? 'Na-update ${mon.lastUpdated != null ? DateFormat('h:mm a').format(mon.lastUpdated!.toLocal()) : 'Ngayon'}'
            : 'Updated ${mon.lastUpdated != null ? DateFormat('h:mm a').format(mon.lastUpdated!.toLocal()) : 'Just now'}');

    return Scaffold(
      appBar: AppBar(
        title: Text(isFil ? 'Panahon at Alerto' : 'Weather & Alerts'),
        actions: [
          IconButton(
            icon: mon.isRefreshing
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accentNavy,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            tooltip: isFil ? 'I-update ang Alerto' : 'Refresh Weather & Alerts',
            onPressed: mon.isRefreshing
                ? null
                : () => mon.refreshLiveFeeds(
                      lat: emergency.userLat,
                      lng: emergency.userLng,
                    ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => mon.refreshLiveFeeds(
          lat: emergency.userLat,
          lng: emergency.userLng,
        ),
        child: ResponsiveContainer(
          maxWidth: 960,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
            children: [
              // 1. Clean Top Status Banner
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isAlert
                        ? [const Color(0xFF991B1B), AppTheme.dangerRed]
                        : [const Color(0xFF065F46), AppTheme.safeGreen],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(28),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            isAlert
                                ? Icons.warning_amber_rounded
                                : Icons.verified_user_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                mon.friendlyStatusLabel(isFil),
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    isOffline
                                        ? Icons.cloud_off_rounded
                                        : Icons.check_circle_outline_rounded,
                                    size: 14,
                                    color: Colors.white70,
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      '$areaLabel • $syncText',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (isAlert) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: AppTheme.dangerRed,
                              minimumSize: const Size(0, 42),
                            ),
                            icon: const Icon(Icons.menu_book_rounded, size: 18),
                            label: Text(
                              isFil
                                  ? 'Gabay sa Pagtugon'
                                  : 'What To Do Guide',
                            ),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const DisasterGuideScreen(),
                                ),
                              );
                            },
                          ),
                          if (onOpenNearbyShelters != null)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                minimumSize: const Size(0, 42),
                              ),
                              icon: const Icon(Icons.roofing_rounded, size: 18),
                              label: Text(
                                isFil
                                    ? 'Pinakamalapit na Shelter'
                                    : 'Nearest Manila Shelter',
                              ),
                              onPressed: onOpenNearbyShelters,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Official Manila DRRMO Advisories + Live Alert Notification Control
              if (mon.advisories.isNotEmpty) ...[
                DrrmAdvisoryBannerList(
                  advisories: mon.advisories,
                  isDark: isDark,
                  isFil: isFil,
                  maxItems: 5,
                ),
                const SizedBox(height: 6),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.darkCard : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: AppTheme.safeGreen.withAlpha(isDark ? 45 : 20),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Icon(
                          Icons.campaign_outlined,
                          size: 18,
                          color: AppTheme.safeGreen,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isFil
                                  ? 'Opisyal na Abiso (Manila DRRMO)'
                                  : 'Manila DRRMO Official Advisories',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: headingColor,
                              ),
                            ),
                            Text(
                              isOffline
                                  ? (isFil
                                      ? 'Offline • Walang naka-save na abiso${mon.lastUpdated != null ? ' ($cachedAge)' : ''}. Mag-online para mag-update.'
                                      : 'Offline • Showing last saved advisories${mon.lastUpdated != null ? ' ($cachedAge)' : ''}. Reconnect to refresh.')
                                  : (isFil
                                      ? 'Live auto-check (10s) • Walang kasalukuyang babala sa Maynila.'
                                      : 'Live auto-check (10s) • No active Manila advisories right now.'),
                              style: TextStyle(fontSize: 12.5, color: subtleText),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: mon.liveAlertsEnabled
                      ? AppTheme.safeGreen.withAlpha(isDark ? 36 : 16)
                      : (isDark ? AppTheme.darkCard : Colors.white),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: mon.liveAlertsEnabled
                        ? AppTheme.safeGreen.withAlpha(110)
                        : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      mon.liveAlertsEnabled
                          ? Icons.notifications_active_rounded
                          : Icons.notifications_none_rounded,
                      size: 19,
                      color: mon.liveAlertsEnabled
                          ? AppTheme.safeGreen
                          : accentNavy,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mon.liveAlertsEnabled
                                ? (mon.webPushActive
                                    ? (isFil
                                        ? 'Background Push + Live Alerts: AKTIBO'
                                        : 'Background Push + Live Alerts: ON')
                                    : (isFil
                                        ? 'Live Browser Alerts: AKTIBO'
                                        : 'Live Browser Alerts: ON'))
                                : (isFil
                                    ? 'Live DRRM Push & Alert Notifications'
                                    : 'Live DRRM Push & Alert Notifications'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: headingColor,
                            ),
                          ),
                          Text(
                            mon.liveAlertsEnabled
                                ? (mon.webPushActive
                                    ? (isFil
                                        ? 'Background Web Push aktibo — makakatanggap ng abiso kahit sarado ang tab.'
                                        : 'Background Web Push + 10s live check active even when the tab is closed.')
                                    : (isFil
                                        ? 'Kusang magpapaalala at tutunog kapag may bagong abiso (10s).'
                                        : 'Auto-notifies with alert chime when Manila DRRMO posts (10s).'))
                                : (mon.browserNotificationsSupported
                                    ? (isFil
                                        ? 'I-on para makatanggap ng Background Web Push alert kahit sarado ang app.'
                                        : 'Enable background push alerts for Manila DRRMO advisories even when closed.')
                                    : (isFil
                                        ? 'Aktibo ang in-app live alerts kada 10 segundo habang bukas ang app.'
                                        : 'In-app live alerts active every 10s while the app is open.')),
                            style: TextStyle(fontSize: 11.5, color: subtleText),
                          ),
                        ],
                      ),
                    ),
                    if (mon.browserNotificationsSupported) ...[
                      const SizedBox(width: 8),
                      mon.liveAlertsEnabled
                          ? OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () => mon.disableLiveBrowserAlerts(),
                              child: Text(
                                isFil ? 'I-off' : 'Mute',
                                style: const TextStyle(fontSize: 12),
                              ),
                            )
                          : FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              onPressed: () async {
                                final perm = await mon.enableLiveBrowserAlerts(
                                  isFil: isFil,
                                );
                                if (!context.mounted) return;
                                if (perm == 'granted') {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      backgroundColor: AppTheme.safeGreen,
                                      content: Text(
                                        isFil
                                            ? 'Aktibo na ang Live DRRM Browser Alerts!'
                                            : 'Live DRRM Browser Alerts enabled!',
                                      ),
                                    ),
                                  );
                                } else if (perm == 'denied') {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      backgroundColor: AppTheme.warningAmber,
                                      content: Text(
                                        isFil
                                            ? 'Naka-block ang notifications sa browser settings. Aktibo pa rin ang in-app alerts.'
                                            : 'Notifications are blocked in browser settings. In-app alerts remain active.',
                                      ),
                                    ),
                                  );
                                }
                              },
                              child: Text(
                                isFil ? 'I-on' : 'Enable',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2b. Live Manila DRRMO Rescue Update (Direct Dispatch Reply to this Household)
              if (mon.latestActiveDispatchReply != null) ...[
                Builder(
                  builder: (_) {
                    final r = mon.latestActiveDispatchReply!;
                    final replyText = (r['dispatchReply'] ?? '').trim();
                    final replyBy =
                        (r['dispatchRepliedBy'] ?? 'Manila DRRMO').trim();
                    final replyAt =
                        DateTime.tryParse(r['dispatchRepliedAt'] ?? '');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.teal.withAlpha(isDark ? 48 : 18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.teal.shade600.withAlpha(165),
                          width: 1.4,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: Colors.teal.shade700,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: const Icon(
                                  Icons.support_agent_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isFil
                                          ? 'DIREKTANG TUGON NG MANILA DRRMO'
                                          : 'MANILA DRRMO RESCUE UPDATE',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.3,
                                        color: isDark
                                            ? Colors.tealAccent
                                            : Colors.teal.shade800,
                                      ),
                                    ),
                                    Text(
                                      '$replyBy${replyAt != null ? ' • ${DateFormat('MMM d, h:mm a').format(replyAt.toLocal())}' : ''}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: subtleText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            replyText,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: headingColor,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: isDark
                                  ? Colors.tealAccent
                                  : Colors.teal.shade800,
                              side: BorderSide(
                                color: Colors.teal.shade600.withAlpha(140),
                              ),
                              minimumSize: const Size(0, 36),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            icon: const Icon(Icons.call_rounded, size: 16),
                            label: Text(
                              isFil
                                  ? 'Tawagan ang Manila DRRMO (02) 8568-6909'
                                  : 'Call Manila DRRMO (02) 8568-6909',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: () => ActionFeedback.callWithFeedback(
                              context,
                              emergency,
                              '(02) 8568-6909',
                              'Manila DRRMO',
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],

              // 3. 1-Tap Family Safety Check-In Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.family_restroom_rounded,
                            size: 20,
                            color: accentNavy,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isFil
                                  ? 'Check-In ng Pamilya'
                                  : 'Family Safety Check-In',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: headingColor,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _showCheckInDialog(
                              context,
                              mon,
                              emergency,
                              auth,
                              isFil,
                            ),
                            child: Text(isFil ? '+ Magdagdag' : '+ Add Note'),
                          ),
                        ],
                      ),
                      Text(
                        isFil
                            ? 'Ipaalam sa pamilya kung ligtas ka o kailangan ng tulong (naka-save kahit offline).'
                            : 'Let your family know your status with one tap — works offline and syncs automatically.',
                        style: TextStyle(fontSize: 13.5, color: subtleText),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppTheme.safeGreen,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                              ),
                              label: Text(
                                isFil ? 'Ligtas Kami' : "I'm Safe",
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () async {
                                await mon.addSafetyCheckIn(
                                  'SAFE',
                                  isFil
                                      ? 'Ligtas ang lahat ng kasama sa bahay.'
                                      : 'Everyone is safe and accounted for.',
                                  latitude: emergency.userLat,
                                  longitude: emergency.userLng,
                                  authorName:
                                      auth.fullName ?? 'Family Member',
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isFil
                                          ? 'Naitala: Ligtas kami.'
                                          : "Check-in saved: I'm Safe.",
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
                                side: BorderSide(
                                  color: AppTheme.dangerRed.withAlpha(160),
                                ),
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                              ),
                              icon: const Icon(Icons.emergency_rounded, size: 20),
                              label: Text(
                                isFil ? 'Kailangan ng Tulong' : 'Need Help',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _showCheckInDialog(
                                context,
                                mon,
                                emergency,
                                auth,
                                isFil,
                                initialStatus: 'NEED ASSISTANCE',
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (mon.safetyLog.isNotEmpty) ...[
                        const Divider(height: 24),
                        ...mon.safetyLog.take(4).map((entry) {
                          final ts = DateTime.tryParse(entry['timestamp'] ?? '');
                          final isSafe = entry['status'] == 'SAFE';
                          final isAssisted =
                              (entry['acknowledgedAt'] ?? '').isNotEmpty;
                          final ackBy = (entry['acknowledgedBy'] ?? '').trim();
                          final author = (entry['authorName'] ?? '').trim();
                          final badgeColor = isAssisted
                              ? Colors.teal.shade700
                              : (isSafe
                                  ? AppTheme.safeGreen
                                  : AppTheme.dangerRed);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  isAssisted
                                      ? Icons.verified_rounded
                                      : (isSafe
                                          ? Icons.check_circle_rounded
                                          : Icons.error_rounded),
                                  size: 20,
                                  color: badgeColor,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            author.isNotEmpty
                                                ? '$author • ${entry['status']}'
                                                : '${entry['status']}',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: headingColor,
                                            ),
                                          ),
                                          if (isAssisted)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Colors.teal
                                                    .withAlpha(isDark ? 55 : 24),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                isFil
                                                    ? 'DRRM Tinugunan ✓'
                                                    : 'DRRM Assisted ✓',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: isDark
                                                      ? Colors.tealAccent
                                                      : Colors.teal.shade800,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if ((entry['note'] ?? '').isNotEmpty)
                                        Text(
                                          entry['note']!,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            color: subtleText,
                                          ),
                                        ),
                                      if ((entry['dispatchReply'] ?? '')
                                          .trim()
                                          .isNotEmpty)
                                        Container(
                                          margin: const EdgeInsets.only(top: 6),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.teal
                                                .withAlpha(isDark ? 45 : 18),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: Colors.teal.shade600
                                                  .withAlpha(110),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isFil
                                                    ? 'Tugon ng ${(entry['dispatchRepliedBy'] ?? 'Manila DRRMO').trim()}:'
                                                    : 'Rescue Update from ${(entry['dispatchRepliedBy'] ?? 'Manila DRRMO').trim()}:',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: isDark
                                                      ? Colors.tealAccent
                                                      : Colors.teal.shade800,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                entry['dispatchReply']!.trim(),
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: headingColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (isAssisted && ackBy.isNotEmpty)
                                        Text(
                                          isFil
                                              ? 'Kinumpirma ni $ackBy'
                                              : 'Acknowledged by $ackBy',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? Colors.tealAccent
                                                : Colors.teal.shade700,
                                          ),
                                        ),
                                      if (ts != null)
                                        Text(
                                          DateFormat('MMM d • h:mm a')
                                              .format(ts.toLocal()),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: subtleText.withAlpha(180),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 4. Local Weather, PAGASA Heat Index & Next 6-Hour Rain Risk
              Text(
                isFil
                    ? 'Panahon at Heat Index ($areaLabel)'
                    : 'Local Weather & Heat Index ($areaLabel)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: headingColor,
                ),
              ),
              const SizedBox(height: 8),
              _buildWeatherCard(
                mon: mon,
                isDark: isDark,
                isFil: isFil,
                headingColor: headingColor,
                subtleText: subtleText,
              ),
              const SizedBox(height: 14),

              // 5. City of Manila Flood-Watch Hotspots Card (Offline-Ready)
              _buildManilaFloodWatchCard(
                context: context,
                mon: mon,
                isDark: isDark,
                isFil: isFil,
                headingColor: headingColor,
                subtleText: subtleText,
              ),
              const SizedBox(height: 18),

              // 6. Recent Earthquakes (Manila & Luzon with Distance from Manila)
              Text(
                isFil
                    ? 'Mga Lindol Malapit sa Maynila (Luzon)'
                    : 'Recent Earthquakes (Manila & Luzon)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: headingColor,
                ),
              ),
              const SizedBox(height: 8),
              if (mon.earthquakes.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      isFil
                          ? 'Walang naitalang lindol malapit sa Maynila.'
                          : 'No recent earthquakes recorded near Manila.',
                      style: TextStyle(fontSize: 14, color: subtleText),
                    ),
                  ),
                )
              else
                ...mon.earthquakes.map((q) {
                  final strong = q.magnitude >= 5.0;
                  final distKm = q.distanceFromManilaKm();
                  final bearing = q.bearingFromManila();
                  final isNearManila = distKm != null && distKm <= 160;
                  final magColor = strong
                      ? (isDark ? Colors.red.shade300 : AppTheme.dangerRed)
                      : (isDark
                          ? Colors.amber.shade300
                          : AppTheme.warningAmber);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      leading: Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: magColor.withAlpha(isDark ? 45 : 22),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'M${q.magnitude.toStringAsFixed(1)}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: magColor,
                          ),
                        ),
                      ),
                      title: Text(
                        q.place,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: headingColor,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            '${isFil ? 'Lalim' : 'Depth'}: ${q.depthKm.toStringAsFixed(0)} km • ${DateFormat('MMM d, h:mm a').format(q.time.toLocal())}',
                            style: TextStyle(fontSize: 12.5, color: subtleText),
                          ),
                          if (distKm != null) ...[
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: (isNearManila
                                        ? AppTheme.warningAmber
                                        : AppTheme.mutedSlate)
                                    .withAlpha(isDark ? 45 : 20),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                distKm < 5
                                    ? (isFil
                                        ? 'Sa loob ng Maynila'
                                        : 'City of Manila Area')
                                    : '${distKm.toStringAsFixed(0)} km${bearing != null ? ' $bearing' : ''} ${isFil ? 'mula sa Maynila' : 'from Manila'}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isNearManila
                                      ? (isDark
                                          ? Colors.amber.shade200
                                          : const Color(0xFFB45309))
                                      : subtleText,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),

              const SizedBox(height: 16),

              // 7. PAGASA Rainfall & Typhoon Guide (Offline)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                            color: accentNavy,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isFil
                                ? 'Gabay sa Babala ng PAGASA'
                                : 'PAGASA Rainfall & Storm Guide',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: headingColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildPagasaLegendRow(
                        color: const Color(0xFFCA8A04),
                        badge: 'YELLOW',
                        description: isFil
                            ? 'Posibleng bumaha sa mabababang lugar ng Maynila — magbantay.'
                            : 'Flooding possible in low-lying Manila streets — stay alert.',
                        subtleText: subtleText,
                      ),
                      const SizedBox(height: 8),
                      _buildPagasaLegendRow(
                        color: const Color(0xFFEA580C),
                        badge: 'ORANGE',
                        description: isFil
                            ? 'Nagbabanta ang baha — ihanda ang Go-Bag at ruta.'
                            : 'Flooding threatening — prepare Go-Bag & evacuation route.',
                        subtleText: subtleText,
                      ),
                      const SizedBox(height: 8),
                      _buildPagasaLegendRow(
                        color: AppTheme.dangerRed,
                        badge: 'RED',
                        description: isFil
                            ? 'Matinding baha — lumikas agad sa pinakamalapit na shelter sa Maynila.'
                            : 'Severe flooding imminent — evacuate to nearest Manila shelter.',
                        subtleText: subtleText,
                      ),
                      const SizedBox(height: 8),
                      _buildPagasaLegendRow(
                        color: const Color(0xFF7C3AED),
                        badge: 'SIGNAL #3+',
                        description: isFil
                            ? 'Malakas na hangin ng bagyo — manatili sa matibay na silungan.'
                            : 'Damaging typhoon winds — stay indoors away from windows.',
                        subtleText: subtleText,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              DataSourceDisclaimer(
                isDark: isDark,
                isFil: isFil,
                includeRouting: false,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeatherCard({
    required MonitoringProvider mon,
    required bool isDark,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    final w = mon.weather;
    if (w == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            isFil ? 'Kinukuha ang lagay ng panahon...' : 'Checking local weather...',
            style: TextStyle(fontSize: 14, color: subtleText),
          ),
        ),
      );
    }

    final hi = w.apparentTemperatureC;
    final Color hiColor;
    final String hiLabel;
    if (hi >= 42) {
      hiColor = AppTheme.dangerRed;
      hiLabel = isFil ? 'DANGER HEAT INDEX' : 'DANGER HEAT';
    } else if (hi >= 33) {
      hiColor = AppTheme.warningAmber;
      hiLabel = isFil ? 'EXTREME CAUTION' : 'EXTREME CAUTION';
    } else {
      hiColor = AppTheme.safeGreen;
      hiLabel = isFil ? 'NORMAL NA INIT' : 'NORMAL HEAT';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildWeatherMetric(
                  Icons.thermostat_rounded,
                  '${w.temperatureC.toStringAsFixed(0)}°C',
                  mon.localizedWeatherCondition(isFil),
                  Colors.orange.shade500,
                  headingColor,
                  subtleText,
                ),
                _buildWeatherMetric(
                  Icons.wb_sunny_rounded,
                  '${hi.toStringAsFixed(0)}°C',
                  isFil ? 'Init (Feels Like)' : 'Heat Index',
                  hiColor,
                  headingColor,
                  subtleText,
                ),
                _buildWeatherMetric(
                  Icons.air_rounded,
                  '${w.windSpeedKmh.toStringAsFixed(0)} km/h',
                  isFil ? 'Hangin' : 'Wind',
                  Colors.blue.shade500,
                  headingColor,
                  subtleText,
                ),
                _buildWeatherMetric(
                  Icons.water_drop_outlined,
                  '${w.precipitationMm.toStringAsFixed(1)} mm',
                  isFil ? 'Ulan Ngayon' : 'Rain Now',
                  Colors.teal.shade500,
                  headingColor,
                  subtleText,
                ),
              ],
            ),
            const Divider(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: hiColor.withAlpha(isDark ? 45 : 22),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.device_thermostat_rounded,
                          size: 14, color: hiColor),
                      const SizedBox(width: 5),
                      Text(
                        'PAGASA $hiLabel (${hi.toStringAsFixed(0)}°C)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: hiColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.blue.withAlpha(isDark ? 40 : 18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.umbrella_rounded,
                        size: 14,
                        color: isDark
                            ? Colors.lightBlue.shade200
                            : Colors.blue.shade700,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isFil
                            ? 'Susunod na 6h Ulan: ${w.rainChance6hPct}%${w.rainExpected6hMm > 0 ? ' (${w.rainExpected6hMm} mm)' : ''} • RH ${w.humidityPct}%'
                            : 'Next 6h Rain: ${w.rainChance6hPct}%${w.rainExpected6hMm > 0 ? ' (${w.rainExpected6hMm} mm)' : ''} • RH ${w.humidityPct}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? Colors.lightBlue.shade200
                              : Colors.blue.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _floodStatusColor(String status) {
    switch (status) {
      case 'impassable':
        return AppTheme.dangerRed;
      case 'knee_deep':
        return Colors.deepOrange;
      case 'gutter_deep':
        return AppTheme.warningAmber;
      default:
        return AppTheme.safeGreen;
    }
  }

  Widget _buildManilaFloodWatchCard({
    required BuildContext context,
    required MonitoringProvider mon,
    required bool isDark,
    required bool isFil,
    required Color headingColor,
    required Color subtleText,
  }) {
    final corridors = mon.floodCorridors;
    final hasImpassable = mon.hasImpassableCorridor;
    final floodedCount = corridors.where((c) => c.isFlooded).length;
    final elevated = mon.isFloodRiskElevated;
    final riskColor = hasImpassable
        ? AppTheme.dangerRed
        : (elevated ? AppTheme.warningAmber : AppTheme.safeGreen);
    final riskBadge = hasImpassable
        ? (isFil ? 'MAY HINDI MADAANAN' : 'IMPASSABLE ALERT')
        : (floodedCount > 0
            ? (isFil ? '$floodedCount MAY BAHA' : '$floodedCount FLOODED')
            : (elevated
                ? (isFil ? 'MAGBANTAY SA BAHA' : 'FLOOD WATCH')
                : (isFil ? 'MADAANAN LAHAT' : 'ALL PASSABLE')));

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: elevated || floodedCount > 0,
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: riskColor.withAlpha(isDark ? 45 : 22),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.water_rounded, color: riskColor, size: 20),
          ),
          title: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isFil ? 'Manila Flood Watch' : 'Manila Flood-Watch',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: headingColor,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: riskColor.withAlpha(isDark ? 45 : 22),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  riskBadge,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: riskColor,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Builder(
            builder: (_) {
              final offlineNow = mon.isOfflineMode || !isDeviceOnline();
              DateTime? latestFloodTs;
              for (final c in corridors) {
                if (c.updatedAt != null &&
                    (latestFloodTs == null ||
                        c.updatedAt!.isAfter(latestFloodTs))) {
                  latestFloodTs = c.updatedAt;
                }
              }
              final refTs = latestFloodTs ?? mon.lastUpdated;
              final ageText = _formatCachedAge(refTs, isFil);
              return Text(
                offlineNow
                    ? (isFil
                        ? 'Offline • Huling naka-save na ulat sa baha${refTs != null ? ' ($ageText)' : ''}. Suriin ang kalsada bago tumawid.'
                        : 'Offline • Last saved flood status${refTs != null ? ' ($ageText)' : ''}. Reconnect to verify live roads.')
                    : (isFil
                        ? 'Live status ng mga kalsada sa Maynila (Manila DRRMO) at malapit na shelter'
                        : 'Live Manila corridor passability (Manila DRRMO) & nearest official shelters'),
                style: TextStyle(fontSize: 12.5, color: subtleText),
              );
            },
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          children: [
            ...corridors.map((h) {
              final cColor = _floodStatusColor(h.status);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      h.status == 'impassable'
                          ? Icons.block_rounded
                          : (h.isFlooded
                              ? Icons.water_rounded
                              : Icons.check_circle_outline_rounded),
                      size: 18,
                      color: cColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${h.corridor} (${h.district})',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: headingColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cColor.withAlpha(isDark ? 45 : 20),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  h.localizedStatusLabel(isFil),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: cColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (h.notes.isNotEmpty)
                            Text(
                              h.notes,
                              style: TextStyle(
                                fontSize: 12,
                                color: subtleText,
                              ),
                            ),
                          Text(
                            '${isFil ? 'Malapit na Shelter' : 'Nearest Shelter'}: ${h.nearestShelter}${h.updatedAt != null ? ' • ${DateFormat('h:mm a').format(h.updatedAt!.toLocal())}' : ''}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: subtleText.withAlpha(200),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
            if (onOpenNearbyShelters != null) ...[
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: Text(
                    isFil
                        ? 'Buksan ang Mapa ng Manila Shelters'
                        : 'Open City of Manila Evacuation Map',
                  ),
                  onPressed: onOpenNearbyShelters,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPagasaLegendRow({
    required Color color,
    required String badge,
    required String description,
    required Color subtleText,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 86,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withAlpha(28),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: color.withAlpha(120)),
          ),
          child: Text(
            badge,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            description,
            style: TextStyle(fontSize: 13.5, height: 1.35, color: subtleText),
          ),
        ),
      ],
    );
  }

  Widget _buildWeatherMetric(
    IconData icon,
    String value,
    String label,
    Color color,
    Color headingColor,
    Color subtleText,
  ) {
    return Expanded(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withAlpha(24),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: headingColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: subtleText),
          ),
        ],
      ),
    );
  }

  void _showCheckInDialog(
    BuildContext context,
    MonitoringProvider mon,
    EmergencyProvider emergency,
    AuthProvider auth,
    bool isFil, {
    String initialStatus = 'SAFE',
  }) {
    String selectedStatus = initialStatus;
    int? selectedPreset;
    final noteCtrl = TextEditingController(
      text: initialStatus == 'SAFE'
          ? (isFil
              ? 'Ligtas ang lahat ng miyembro ng pamilya sa bahay.'
              : 'Everyone in the household is safe at home.')
          : (isFil
              ? 'Kailangan ng tulong o gamit sa aming lokasyon.'
              : 'Need assistance or supplies at our current location.'),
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
    String? phoneError;

    List<({String label, String text})> presetsFor(String status) {
      if (status == 'NEED ASSISTANCE') {
        return isFil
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
                  label: 'Na-trap / Bangka',
                  text:
                      'Na-trap sa baha o debris — kailangan ng bangka o Manila DRRMO rescue team.',
                ),
                (
                  label: 'Kulang Tubig / Gamot',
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
      }
      if (status == 'EVACUATING') {
        return isFil
            ? const [
                (
                  label: 'Papunta sa Shelter',
                  text: 'Lumilikas na kami papunta sa pinakamalapit na Manila shelter.',
                ),
                (
                  label: 'Nasa Shelter Na',
                  text: 'Ligtas kaming nakarating sa evacuation shelter.',
                ),
                (
                  label: 'Naglalakad — May Baha',
                  text: 'Naglalakad papuntang shelter; may baha sa ilang kalsada.',
                ),
              ]
            : const [
                (
                  label: 'Heading to Shelter',
                  text: 'Evacuating now toward the nearest City of Manila shelter.',
                ),
                (
                  label: 'Arrived at Shelter',
                  text: 'Safely arrived at the evacuation shelter with our Go-Bag.',
                ),
                (
                  label: 'On Foot — Flooded Road',
                  text: 'Evacuating on foot; encountering flooded streets along the way.',
                ),
              ];
      }
      return isFil
          ? const [
              (
                label: 'Ligtas sa Bahay',
                text: 'Ligtas ang lahat ng miyembro ng pamilya sa bahay.',
              ),
              (
                label: 'Ligtas sa Shelter',
                text: 'Ligtas kami sa evacuation center at kumpleto ang pamilya.',
              ),
              (
                label: 'Brownout — Ligtas',
                text: 'Walang kuryente dito pero ligtas at handa ang aming pamilya.',
              ),
            ]
          : const [
              (
                label: 'Safe at Home',
                text: 'Everyone in the household is safe at home.',
              ),
              (
                label: 'Safe at Shelter',
                text: 'Everyone in our family is safe and accounted for at the shelter.',
              ),
              (
                label: 'Power Out — Safe',
                text: 'Power is out in our area, but our family is safe and prepared.',
              ),
            ];
    }

    if (!emergency.hasLiveGps && !emergency.isLocating) {
      emergency.detectLiveGps();
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => Consumer<EmergencyProvider>(
          builder: (context, em, _) {
            final presets = presetsFor(selectedStatus);
            final accentColor = selectedStatus == 'NEED ASSISTANCE'
                ? AppTheme.dangerRed
                : (selectedStatus == 'EVACUATING'
                    ? AppTheme.warningAmber
                    : AppTheme.safeGreen);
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
                isFil ? 'Check-In ng Pamilya' : 'Family Safety Check-In',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedStatus,
                      decoration: InputDecoration(
                        labelText: isFil ? 'Kalagayan' : 'Status',
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'SAFE',
                          child: Text(isFil ? 'Ligtas Kami' : "I'm Safe"),
                        ),
                        DropdownMenuItem(
                          value: 'EVACUATING',
                          child: Text(
                            isFil ? 'Lumilikas na sa Shelter' : 'Moving to Shelter',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'NEED ASSISTANCE',
                          child: Text(
                            isFil ? 'Kailangan ng Tulong' : 'Need Help / Supplies',
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            selectedStatus = v;
                            selectedPreset = null;
                          });
                        }
                      },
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
                      isFil ? '1-Tap Sitwasyon:' : '1-Tap Quick Presets:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accentColor,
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
                          selectedColor: accentColor,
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
                            setState(() {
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
                          setState(() => selectedPreset = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: isFil ? 'Mensahe (Opsyonal)' : 'Note (Optional)',
                      ),
                    ),
                    if (selectedStatus != 'SAFE') ...[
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
                            setState(() => phoneError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: isFil
                              ? 'Mobile Number (11 digits, Opsyonal)'
                              : 'Mobile Number (11 digits, Optional)',
                          hintText: '09171234567',
                          errorText: phoneError,
                        ),
                      ),
                    ],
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
                    backgroundColor: accentColor,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final phone =
                        selectedStatus != 'SAFE' ? phoneCtrl.text.trim() : '';
                    if (phone.isNotEmpty &&
                        !RegExp(r'^09\d{9}$').hasMatch(phone)) {
                      setState(
                        () => phoneError = isFil
                            ? 'Maglagay ng 11-digit PH mobile na nagsisimula sa 09 (hal. 09171234567).'
                            : 'Enter an 11-digit PH mobile starting with 09 (e.g. 09171234567).',
                      );
                      return;
                    }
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
                    mon.addSafetyCheckIn(
                      selectedStatus,
                      noteCtrl.text.trim(),
                      latitude: em.userLat,
                      longitude: em.userLng,
                      contactPhone: phone.isNotEmpty ? phone : null,
                      authorName: auth.fullName ?? 'Family Member',
                    );
                    Navigator.pop(ctx);
                  },
                  child: Text(isFil ? 'I-save' : 'Save Check-In'),
                ),
              ],
            );
          },
        ),
      ),
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 400), () {
        noteCtrl.dispose();
        phoneCtrl.dispose();
      });
    });
  }
}
