import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/evacuation_center.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/kit_provider.dart';
import '../providers/monitoring_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/app_theme.dart';
import '../utils/csv_download.dart';
import '../utils/location_service.dart';
import '../utils/manila_route_service.dart';
import '../utils/pwa_bridge.dart';
import '../widgets/privacy_notice_dialog.dart';
import '../widgets/responsive_container.dart';
import 'admin_dashboard_screen.dart';

class AccountSyncScreen extends StatefulWidget {
  const AccountSyncScreen({super.key});

  @override
  State<AccountSyncScreen> createState() => _AccountSyncScreenState();
}

class _AccountSyncScreenState extends State<AccountSyncScreen> {
  bool _isRegisterMode = false;
  bool _isSubmitting = false;
  bool _acceptedPrivacy = false;
  bool _obscurePassword = true;
  bool _loadingMembers = false;
  bool _rotatingCode = false;
  bool _leavingHousehold = false;
  String? _loadedMembersHouseholdId;
  List<Map<String, dynamic>> _members = [];
  bool _pwaCacheActive = false;
  String _pwaCacheVersion = '';
  int _pwaCachedAssets = 0;
  int _cachedMapTiles = 0;
  bool _isDownloadingOfflineMap = false;
  int _mapDownloadDone = 0;
  int _mapDownloadTotal = 0;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _householdCtrl = TextEditingController();
  final _inviteCtrl = TextEditingController();
  final _joinCodeCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refreshOfflineReadiness();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeLoadHouseholdMembers();
    });
  }

  Future<void> _refreshOfflineReadiness() async {
    final pwa = await getLivePwaCacheStatus();
    final tiles =
        supportsOfflineMapDownload ? await getCachedMapTileCount() : 0;
    if (!mounted) return;
    setState(() {
      _pwaCacheActive = pwa.active;
      _pwaCacheVersion = pwa.version;
      _pwaCachedAssets = pwa.assetCount;
      _cachedMapTiles = tiles;
    });
  }

  Future<void> _downloadManilaOfflineBundle(bool isFil) async {
    if (_isDownloadingOfflineMap) return;
    if (!isDeviceOnline()) {
      _showSnack(
        isFil
            ? 'Offline ka ngayon — kumonekta muna sa internet para ma-download ang mapa ng Maynila.'
            : 'You are currently offline — reconnect once to download the Manila offline map.',
        isError: true,
      );
      return;
    }
    final emergency = context.read<EmergencyProvider>();
    final userPoint = LatLng(emergency.userLat, emergency.userLng);
    final openShelters = emergency.allEvacuationCenters
        .where(
          (c) =>
              c.facilityType == FacilityType.evacuationShelter && c.isOpen,
        )
        .toList()
      ..sort(
        (a, b) => LocationService.distanceInKm(
          userPoint.latitude,
          userPoint.longitude,
          a.latitude,
          a.longitude,
        ).compareTo(
          LocationService.distanceInKm(
            userPoint.latitude,
            userPoint.longitude,
            b.latitude,
            b.longitude,
          ),
        ),
      );
    final topShelters = openShelters.take(3).toList();

    setState(() {
      _isDownloadingOfflineMap = true;
      _mapDownloadDone = 0;
      _mapDownloadTotal = 53;
    });
    final cached = await downloadManilaOfflineMap(
      onProgress: (done, total) {
        if (!mounted) return;
        setState(() {
          _mapDownloadDone = done;
          _mapDownloadTotal = total;
        });
      },
    );
    if (!mounted) return;

    int cachedRoutes = 0;
    for (int i = 0; i < topShelters.length; i++) {
      if (!mounted) break;
      final s = topShelters[i];
      final route = await ManilaRouteService.getStreetRoute(
        from: userPoint,
        to: LatLng(s.latitude, s.longitude),
      );
      if (route != null && route.isStreetRoute) cachedRoutes++;
      if (i + 1 < topShelters.length) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
    if (!mounted) return;

    final finalCount = await getCachedMapTileCount();
    if (!mounted) return;
    setState(() {
      _isDownloadingOfflineMap = false;
      _cachedMapTiles = finalCount > cached ? finalCount : cached;
    });
    final ok = _cachedMapTiles >= 20;
    _showSnack(
      ok
          ? (isFil
              ? 'Handa na offline ang mapa ng Maynila ($_cachedMapTiles tiles${cachedRoutes > 0 ? ' + $cachedRoutes ruta' : ''})!'
              : 'City of Manila offline map ready ($_cachedMapTiles tiles${cachedRoutes > 0 ? ' + $cachedRoutes street routes' : ''})!')
          : (isFil
              ? 'Hindi ma-download ang mapa ngayon. Suriin ang iyong internet connection.'
              : 'Could not cache Manila map tiles right now. Check your connection.'),
      isError: !ok,
    );
  }

  Future<void> _maybeLoadHouseholdMembers({bool force = false}) async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated || auth.isAdmin) {
      if (_members.isNotEmpty || _loadedMembersHouseholdId != null) {
        setState(() {
          _members = [];
          _loadedMembersHouseholdId = null;
        });
      }
      return;
    }
    final targetHouseholdId = auth.householdId;
    final householdChanged = _loadedMembersHouseholdId != targetHouseholdId;
    if (!force && !householdChanged && _members.isNotEmpty) {
      return;
    }
    if (_loadingMembers && !householdChanged) return;
    setState(() {
      _loadingMembers = true;
      if (force || householdChanged) {
        _members = [];
        _loadedMembersHouseholdId = null;
      }
    });
    final res = await auth.fetchHouseholdMembers();
    if (!mounted) return;
    // Discard stale responses if the user signed out or switched households mid-flight
    if (!auth.isAuthenticated || auth.householdId != targetHouseholdId) {
      setState(() => _loadingMembers = false);
      return;
    }
    setState(() {
      _loadingMembers = false;
      if (res.ok) {
        _members = res.members;
        _loadedMembersHouseholdId = targetHouseholdId;
      }
    });
  }

  Future<void> _confirmRegenerateInviteCode(
    AuthProvider auth,
    bool isFil,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isFil ? 'Palitan ang Family Code?' : 'Rotate Family Invite Code?',
        ),
        content: Text(
          isFil
              ? 'Gagawa ito ng bagong 6-digit Family Code at hindi na gagana ang lumang code. Ang mga kasalukuyang miyembro ng pamilya ay mananatiling konektado.'
              : 'This generates a new 6-character Family Invite Code and invalidates the old one. Existing household members remain connected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isFil ? 'Kanselahin' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isFil ? 'Palitan ang Code' : 'Rotate Code'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _rotatingCode = true);
    final res = await auth.regenerateInviteCode();
    if (!mounted) return;
    setState(() => _rotatingCode = false);
    if (res.ok && res.inviteCode != null) {
      _showSnack(
        isFil
            ? 'Bagong Family Code: ${res.inviteCode}'
            : 'New Family Code generated: ${res.inviteCode}',
      );
    } else {
      _showSnack(
        res.error ??
            (isFil ? 'Hindi mapalitan ang code.' : 'Could not rotate code.'),
        isError: true,
      );
    }
  }

  Future<void> _confirmLeaveHousehold(AuthProvider auth, bool isFil) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isFil ? 'Umalis sa Kasalukuyang Pamilya?' : 'Leave This Household?',
        ),
        content: Text(
          isFil
              ? 'Ililipat ang iyong account sa sariling bagong household na may bagong Family Code. Hindi mabubura ang datos ng ibang miyembro.'
              : 'Your account will move into your own new solo household with a fresh Family Code. Other members\' shared household stays intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isFil ? 'Kanselahin' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isFil ? 'Umalis' : 'Leave Household'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _leavingHousehold = true;
      _members = [];
      _loadedMembersHouseholdId = null;
    });
    final res = await auth.leaveHousehold();
    if (!mounted) return;
    setState(() => _leavingHousehold = false);
    if (res.ok) {
      _showSnack(
        isFil
            ? 'Lumipat ka na sa sariling household!'
            : 'Moved to your own fresh household!',
      );
      _maybeLoadHouseholdMembers(force: true);
    } else {
      _showSnack(
        res.error ??
            (isFil
                ? 'Hindi makaalis sa household.'
                : 'Could not leave household.'),
        isError: true,
      );
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _householdCtrl.dispose();
    _inviteCtrl.dispose();
    _joinCodeCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppTheme.dangerRed : AppTheme.safeGreen,
      ),
    );
  }

  bool _isStrongPassword(String password) {
    return password.length >= 8 &&
        password.length <= 128 &&
        RegExp(r'[A-Za-z]').hasMatch(password) &&
        RegExp(r'\d').hasMatch(password);
  }

  Widget _buildPasswordStrengthMeter(
    String password,
    bool isFil,
    Color subtleText,
  ) {
    if (password.isEmpty) return const SizedBox.shrink();
    final hasLen = password.length >= 8;
    final hasLetter = RegExp(r'[A-Za-z]').hasMatch(password);
    final hasDigit = RegExp(r'\d').hasMatch(password);
    final hasExtra =
        password.length >= 12 || RegExp(r'[^A-Za-z0-9]').hasMatch(password);
    int score = 0;
    if (hasLen) score++;
    if (hasLetter) score++;
    if (hasDigit) score++;
    if (hasExtra) score++;

    final Color barColor;
    final String label;
    if (!hasLen || !hasLetter || !hasDigit) {
      barColor = AppTheme.dangerRed;
      label = isFil ? 'Mahina' : 'Weak';
    } else if (score >= 4) {
      barColor = AppTheme.safeGreen;
      label = isFil ? 'Malakas' : 'Strong';
    } else {
      barColor = AppTheme.warningAmber;
      label = isFil ? 'Katamtaman' : 'Good';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (score / 4.0).clamp(0.15, 1.0),
                    minHeight: 5,
                    color: barColor,
                    backgroundColor: barColor.withAlpha(35),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: barColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${hasLen ? '✓' : '○'} 8+ ${isFil ? 'karakter' : 'chars'}  •  '
            '${hasLetter ? '✓' : '○'} ${isFil ? 'Letra' : 'Letter'}  •  '
            '${hasDigit ? '✓' : '○'} ${isFil ? 'Numero' : 'Number'}',
            style: TextStyle(fontSize: 11.5, color: subtleText),
          ),
        ],
      ),
    );
  }

  bool _isValidContactPhone(String phone) {
    return RegExp(r'^09\d{9}$').hasMatch(phone.trim());
  }

  Future<void> _showEditPhoneDialog(AuthProvider auth, bool isFil) async {
    final ctrl = TextEditingController(
      text: (auth.phoneNumber ?? '').replaceAll(RegExp(r'\D'), ''),
    );
    String? errorMsg;
    bool saving = false;

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.phone_rounded, color: AppTheme.primaryNavy),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isFil
                      ? 'Numero ng Telepono (Emergency)'
                      : 'Emergency Contact Number',
                  style: const TextStyle(fontSize: 17.5),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFil
                      ? 'Ginagamit ito ng Manila DRRMO upang matawagan o ma-SMS ka agad kapag nagpadala ka ng SOS.'
                      : 'Used by Manila DRRMO to Call or SMS you directly during an SOS emergency.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.mutedSlate,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(11),
                  ],
                  onChanged: (_) {
                    if (errorMsg != null) setDialogState(() => errorMsg = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Mobile Number (11 digits) *',
                    hintText: '09171234567',
                    errorText: errorMsg,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: Text(isFil ? 'Kanselahin' : 'Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final raw = ctrl.text.trim();
                      if (!_isValidContactPhone(raw)) {
                        setDialogState(
                          () => errorMsg = isFil
                              ? 'Maglagay ng 11-digit PH mobile na nagsisimula sa 09 (hal. 09171234567).'
                              : 'Enter an 11-digit PH mobile starting with 09 (e.g. 09171234567).',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        errorMsg = null;
                      });
                      final res = await auth.updatePhoneNumber(raw);
                      if (!ctx.mounted) return;
                      if (res.ok) {
                        Navigator.pop(ctx, true);
                      } else {
                        setDialogState(() {
                          saving = false;
                          errorMsg = res.error ?? 'Could not update number.';
                        });
                      }
                    },
              child: Text(
                saving
                    ? (isFil ? 'Sini-save...' : 'Saving...')
                    : (isFil ? 'I-save' : 'Save Number'),
              ),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (updated == true && mounted) {
      _showSnack(
        isFil
            ? 'Nai-save ang iyong emergency mobile number!'
            : 'Emergency contact number updated!',
      );
      auth.syncNow(pushLocalKitFirst: false);
    }
  }

  Future<void> _submitAuth(AuthProvider auth, bool isFil) async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final fullName = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    if (_isRegisterMode && fullName.isEmpty) {
      _showSnack(
        isFil ? 'Ilagay ang iyong buong pangalan.' : 'Please enter your full name.',
        isError: true,
      );
      return;
    }
    if (_isRegisterMode && !_isValidContactPhone(phone)) {
      _showSnack(
        isFil
            ? 'Maglagay ng 11-digit PH mobile na nagsisimula sa 09 (hal. 09171234567).'
            : 'Please enter an 11-digit PH mobile starting with 09 (e.g. 09171234567).',
        isError: true,
      );
      return;
    }
    if (email.isEmpty || password.isEmpty) {
      _showSnack(
        isFil
            ? 'Ilagay ang iyong email at password.'
            : 'Please enter your email and password.',
        isError: true,
      );
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      _showSnack(
        isFil
            ? 'Maglagay ng wastong email address.'
            : 'Please enter a valid email address.',
        isError: true,
      );
      return;
    }
    if (_isRegisterMode && !_isStrongPassword(password)) {
      _showSnack(
        isFil
            ? 'Ang password ay dapat may 8+ karakter na may letra at numero.'
            : 'Password must be at least 8 characters with a letter and a number.',
        isError: true,
      );
      return;
    }
    if (_isRegisterMode && !_acceptedPrivacy) {
      _showSnack(
        isFil
            ? 'Paki-suri at sang-ayunan muna ang RA 10173 Data Privacy Notice.'
            : 'Please review and accept the RA 10173 Data Privacy Notice first.',
        isError: true,
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isSubmitting = true);
    final res = _isRegisterMode
        ? await auth.register(
            email: _emailCtrl.text,
            password: _passwordCtrl.text,
            fullName: fullName,
            phoneNumber: phone,
            householdName: _householdCtrl.text,
            inviteCode: _inviteCtrl.text,
          )
        : await auth.login(
            email: _emailCtrl.text,
            password: _passwordCtrl.text,
          );
    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (res.ok) {
      final monitoring = context.read<MonitoringProvider>();
      if (monitoring.liveAlertsEnabled) {
        monitoring.ensureWebPushSubscribed();
      }
      if (auth.isAdmin) {
        _showSnack('Signed in as Admin! Opening Admin Portal...');
        Navigator.popUntil(context, (route) => route.isFirst);
      } else {
        final code = auth.inviteCode;
        _showSnack(
          _isRegisterMode
              ? (code != null && code.isNotEmpty
                  ? (isFil
                      ? 'Nagawa at na-sync ang account! Family Code: $code'
                      : 'Account created & synced! Family Code: $code')
                  : (isFil
                      ? 'Nagawa at na-sync ang account sa iyong pamilya!'
                      : 'Account created and synced with your family!'))
              : (isFil ? 'Naka-sign in at na-sync na!' : 'Signed in and synced!'),
        );
        if (Navigator.canPop(context)) {
          Navigator.pop(context, true);
        } else {
          _maybeLoadHouseholdMembers(force: true);
        }
      }
    } else {
      _showSnack(
        res.error ??
            (isFil
                ? 'Hindi nakapag-sign in. Suriin ang iyong email at password.'
                : 'Sign in failed. Please check your email and password.'),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final settings = context.watch<SettingsProvider>();
    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;

    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final accentNavy = isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          auth.isAdmin
              ? 'Admin Account'
              : (isFil ? 'Family Backup at Sync' : 'Family Backup & Sync'),
        ),
      ),
      body: ResponsiveContainer(
        maxWidth: 740,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            // 1. Clean Sync Status Card (Households only — Admins don't need Family Sync)
            if (!auth.isAdmin) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: (auth.isAuthenticated
                                      ? AppTheme.safeGreen
                                      : AppTheme.primaryAccent)
                                  .withAlpha(isDark ? 45 : 20),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              auth.isAuthenticated
                                  ? Icons.cloud_done_rounded
                                  : Icons.smartphone_rounded,
                              color: auth.isAuthenticated
                                  ? AppTheme.safeGreen
                                  : accentNavy,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  auth.isAuthenticated
                                      ? (isFil
                                          ? 'Naka-sync sa Iyong Pamilya'
                                          : 'Synced with Your Family')
                                      : (isFil
                                          ? 'Naka-save sa Device na Ito'
                                          : 'Saved on This Device'),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: headingColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  auth.lastSyncedAt != null
                                      ? (isFil
                                          ? 'Huling sync: ${DateFormat('MMM d, h:mm a').format(auth.lastSyncedAt!.toLocal())}'
                                          : 'Last synced: ${DateFormat('MMM d, h:mm a').format(auth.lastSyncedAt!.toLocal())}')
                                      : (auth.pendingSyncCount > 0
                                          ? (isFil
                                              ? '${auth.pendingSyncCount} pagbabago ang naghihintay i-sync'
                                              : '${auth.pendingSyncCount} change(s) ready to sync')
                                          : (isFil
                                              ? 'Gumagana offline — opsyonal ang pag-sign in'
                                              : 'Works offline — sign in anytime to back up')),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: subtleText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (auth.lastSyncError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          auth.lastSyncError!,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.warningAmber,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (auth.isAuthenticated) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            icon: auth.isSyncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: Text(
                              auth.isSyncing
                                  ? (isFil ? 'Nagsi-sync...' : 'Syncing...')
                                  : (isFil ? 'I-sync Ngayon' : 'Sync Now'),
                            ),
                            onPressed: auth.isSyncing
                                ? null
                                : () async {
                                    final res = await auth.syncNow();
                                    _showSnack(
                                      res.ok
                                          ? 'Everything is up to date!'
                                          : (res.error ??
                                              'Saved offline. Will sync when online.'),
                                      isError: !res.ok,
                                    );
                                  },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 2. Signed-In Household/Admin Card OR Unified Sign In / Create Account Card
            if (auth.isAuthenticated)
              _buildSignedInCard(
                auth,
                isDark,
                isFil,
                headingColor,
                subtleText,
                accentNavy,
              )
            else
              _buildAuthFormCard(
                auth,
                isDark,
                isFil,
                headingColor,
                subtleText,
              ),

            const SizedBox(height: 16),

            // 3. Offline Readiness Check (App Shell, Manila Map Cache & Sync Queue)
            if (!auth.isAdmin) ...[
              _buildOfflineReadinessCard(
                auth,
                isDark,
                isFil,
                headingColor,
                subtleText,
                accentNavy,
              ),
              const SizedBox(height: 12),
            ],

            // 4. Accessibility & Data Privacy (RA 10173)
            _buildAccessibilityCard(
              settings,
              isDark,
              isFil,
              headingColor,
              subtleText,
              accentNavy,
            ),
            const SizedBox(height: 12),
            _buildPrivacyComplianceCard(
              auth,
              isFil,
              headingColor,
              subtleText,
              accentNavy,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineReadinessCard(
    AuthProvider auth,
    bool isDark,
    bool isFil,
    Color headingColor,
    Color subtleText,
    Color accentNavy,
  ) {
    final mapReady = _cachedMapTiles >= 20;
    final hasPending = auth.pendingSyncCount > 0;
    final allReady =
        _pwaCacheActive && (!supportsOfflineMapDownload || mapReady) && !hasPending;

    Widget checkRow({
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      Widget? trailing,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: headingColor,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: subtleText),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing,
            ],
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: (allReady ? AppTheme.safeGreen : accentNavy)
                        .withAlpha(isDark ? 45 : 20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    allReady
                        ? Icons.offline_pin_rounded
                        : Icons.download_for_offline_outlined,
                    size: 20,
                    color: allReady ? AppTheme.safeGreen : accentNavy,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isFil
                            ? 'Kahandaan sa Offline Mode'
                            : 'Offline Readiness Check',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: headingColor,
                        ),
                      ),
                      Text(
                        isFil
                            ? 'Ihanda ang telepono bago mawalan ng signal o kuryente'
                            : 'Prepare your phone before power or signal goes out',
                        style: TextStyle(fontSize: 12.5, color: subtleText),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            checkRow(
              icon: _pwaCacheActive
                  ? Icons.check_circle_rounded
                  : Icons.cloud_queue_rounded,
              color: _pwaCacheActive ? AppTheme.safeGreen : AppTheme.warningAmber,
              title: isFil
                  ? 'Offline App Engine & Gabay'
                  : 'Offline App Shell & Guides',
              subtitle: _pwaCacheActive
                  ? (isFil
                      ? 'Handa offline (${_pwaCacheVersion.isNotEmpty ? '$_pwaCacheVersion • ' : ''}$_pwaCachedAssets files)'
                      : 'Cached offline (${_pwaCacheVersion.isNotEmpty ? '$_pwaCacheVersion • ' : ''}$_pwaCachedAssets files)')
                  : (isFil
                      ? 'Naka-standby — gumagana ang lokal na Go-Bag, Plano sa Paglikas at Hotlines'
                      : 'Standby — local Go-Bag, Evacuation Plan & Hotlines remain saved'),
            ),
            if (supportsOfflineMapDownload)
              checkRow(
                icon: mapReady
                    ? Icons.check_circle_rounded
                    : Icons.map_outlined,
                color: mapReady ? AppTheme.safeGreen : AppTheme.warningAmber,
                title: isFil
                    ? 'Offline na Mapa ng Lungsod ng Maynila'
                    : 'City of Manila Offline Map & Routes',
                subtitle: _isDownloadingOfflineMap
                    ? (isFil
                        ? 'Dina-download ang mapa ($_mapDownloadDone/$_mapDownloadTotal)...'
                        : 'Downloading Manila map tiles ($_mapDownloadDone/$_mapDownloadTotal)...')
                    : (mapReady
                        ? (isFil
                            ? 'Handa offline ($_cachedMapTiles map tiles naka-save)'
                            : 'Offline ready ($_cachedMapTiles map tiles cached)')
                        : (isFil
                            ? 'Hindi pa na-download — i-tap bago dumating ang bagyo'
                            : 'Not cached yet — download before a storm hits')),
                trailing: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: _isDownloadingOfflineMap
                      ? null
                      : () => _downloadManilaOfflineBundle(isFil),
                  child: _isDownloadingOfflineMap
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          mapReady
                              ? (isFil ? 'I-update' : 'Update')
                              : (isFil ? 'I-download' : 'Download'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            checkRow(
              icon: hasPending
                  ? Icons.sync_problem_rounded
                  : Icons.check_circle_rounded,
              color: hasPending ? AppTheme.warningAmber : AppTheme.safeGreen,
              title: isFil ? 'Status ng Cloud Sync' : 'Offline Sync Queue',
              subtitle: hasPending
                  ? (isFil
                      ? '${auth.pendingSyncCount} pagbabago ang nakapila — awtomatikong isi-sync kapag may signal'
                      : '${auth.pendingSyncCount} update(s) queued — will auto-sync once signal returns')
                  : (auth.isAuthenticated
                      ? (isFil
                          ? 'Lahat ng pagbabago ay naka-sync sa cloud'
                          : 'All changes are synced to your family cloud')
                      : (isFil
                          ? 'Ligtas na naka-save sa device na ito'
                          : 'Saved locally on this device (no account required)')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignedInCard(
    AuthProvider auth,
    bool isDark,
    bool isFil,
    Color headingColor,
    Color subtleText,
    Color accentNavy,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: auth.isAdmin
                      ? AppTheme.primaryAccent
                      : AppTheme.primaryNavy,
                  child: Icon(
                    auth.isAdmin
                        ? Icons.admin_panel_settings_rounded
                        : Icons.family_restroom_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              auth.fullName ?? 'Family Member',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: headingColor,
                              ),
                            ),
                          ),
                          if (auth.isAdmin) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryAccent
                                    .withAlpha(isDark ? 60 : 22),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                'Admin',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? Colors.lightBlue.shade200
                                      : AppTheme.primaryAccent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        auth.email ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: subtleText),
                      ),
                      if (!auth.isAdmin) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.phone_rounded,
                              size: 14,
                              color: (auth.phoneNumber ?? '').trim().isNotEmpty
                                  ? AppTheme.safeGreen
                                  : AppTheme.warningAmber,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                (auth.phoneNumber ?? '').trim().isNotEmpty
                                    ? auth.phoneNumber!.trim()
                                    : (isFil
                                        ? 'Wala pang mobile number'
                                        : 'No emergency mobile saved yet'),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: (auth.phoneNumber ?? '').trim().isNotEmpty
                                      ? headingColor
                                      : AppTheme.warningAmber,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => _showEditPhoneDialog(auth, isFil),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  (auth.phoneNumber ?? '').trim().isNotEmpty
                                      ? (isFil ? 'Palitan' : 'Edit')
                                      : (isFil ? '+ Magdagdag' : '+ Add'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: accentNavy,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            // Admin Portal Shortcut (ONLY visible when signed in as Admin)
            if (auth.isAdmin) ...[
              const SizedBox(height: 12),
              Text(
                'Signed in as an authorized DRRM Administrator. Manage official City of Manila shelters, monitor family check-ins, and export ISO/IEC 25010 surveys.',
                style: TextStyle(fontSize: 13.5, color: subtleText, height: 1.4),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryAccent,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.admin_panel_settings_rounded, size: 19),
                  label: Text(
                    isFil
                        ? 'Buksan ang Admin & DRRM Portal'
                        : 'Open Admin & DRRM Portal',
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
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(
                    Icons.logout_rounded,
                    color: AppTheme.dangerRed,
                  ),
                  label: const Text(
                    'Sign Out of Admin Account',
                    style: TextStyle(color: AppTheme.dangerRed),
                  ),
                  onPressed: () => auth.logout(),
                ),
              ),
            ] else ...[
              const Divider(height: 24),
              Text(
                '${isFil ? 'Pamilya' : 'Household'}: ${auth.householdName ?? 'My Family'}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: headingColor,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFil
                                ? 'FAMILY INVITE CODE (IBAHAGI SA PAMILYA)'
                                : 'FAMILY INVITE CODE (SHARE WITH RELATIVES)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: subtleText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            auth.inviteCode ?? '------',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 3,
                              color: accentNavy,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.copy_rounded),
                      tooltip: isFil ? 'Kopyahin ang Code' : 'Copy Code',
                      onPressed: () {
                        final code = auth.inviteCode ?? '';
                        if (code.isNotEmpty) {
                          Clipboard.setData(ClipboardData(text: code));
                          _showSnack(
                            isFil
                                ? 'Nakopya ang Family Code: $code!'
                                : 'Family code $code copied!',
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      icon: _rotatingCode
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      tooltip: isFil
                          ? 'Palitan ang Invite Code'
                          : 'Rotate Invite Code',
                      onPressed: _rotatingCode
                          ? null
                          : () => _confirmRegenerateInviteCode(auth, isFil),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Household Members List & Leave Household Control
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isFil
                          ? 'Mga Miyembro sa Household (${_members.isEmpty ? 1 : _members.length})'
                          : 'Household Members (${_members.isEmpty ? 1 : _members.length})',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: headingColor,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: _loadingMembers
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 17),
                    tooltip: isFil ? 'I-refresh ang miyembro' : 'Refresh members',
                    onPressed: _loadingMembers
                        ? null
                        : () => _maybeLoadHouseholdMembers(force: true),
                  ),
                ],
              ),
              if (_members.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                    ),
                  ),
                  child: Column(
                    children: _members.map((m) {
                      final isMe = m['isCurrentUser'] == true;
                      final memberEmail = (m['email'] ?? '').toString().trim();
                      final memberPhone =
                          (m['phoneNumber'] ?? '').toString().trim();
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                isMe
                                    ? Icons.person_rounded
                                    : Icons.person_outline_rounded,
                                size: 18,
                                color: isMe ? accentNavy : subtleText,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m['fullName'] ?? 'Member'}${isMe ? (isFil ? ' (Ikaw)' : ' (You)') : ''}',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: isMe
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: headingColor,
                                    ),
                                  ),
                                  if (memberEmail.isNotEmpty) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      memberEmail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtleText,
                                      ),
                                    ),
                                  ],
                                  if (memberPhone.isNotEmpty) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      memberPhone,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? Colors.tealAccent
                                            : Colors.teal.shade700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              if (_members.length > 1) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.warningAmber,
                      side: BorderSide(
                        color: AppTheme.warningAmber.withAlpha(150),
                      ),
                    ),
                    icon: _leavingHousehold
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.exit_to_app_rounded, size: 18),
                    label: Text(
                      isFil
                          ? 'Umalis sa Household na Ito'
                          : 'Leave This Household',
                    ),
                    onPressed: _leavingHousehold
                        ? null
                        : () => _confirmLeaveHousehold(auth, isFil),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _joinCodeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: isFil
                            ? 'Sumali sa ibang Family Code'
                            : 'Join another family code',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      if (_joinCodeCtrl.text.trim().isEmpty) return;
                      final res = await auth.joinHousehold(_joinCodeCtrl.text);
                      if (res.ok) {
                        _joinCodeCtrl.clear();
                        _maybeLoadHouseholdMembers(force: true);
                      }
                      _showSnack(
                        res.ok
                            ? (isFil
                                ? 'Sumali sa pamilya at na-sync ang Go-Bag!'
                                : 'Joined household and synced supplies!')
                            : (res.error ??
                                (isFil
                                    ? 'Hindi wastong Family Code.'
                                    : 'Invalid family code.')),
                        isError: !res.ok,
                      );
                    },
                    child: Text(isFil ? 'Sumali' : 'Join'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.key_outlined, size: 19),
                  label: Text(
                    isFil ? 'Palitan ang Password' : 'Change Password',
                  ),
                  onPressed: () => _showChangePasswordDialog(auth, isFil),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(
                    Icons.logout_rounded,
                    color: AppTheme.dangerRed,
                  ),
                  label: Text(
                    isFil
                        ? 'Mag-sign Out (Ligtas ang Data sa Cloud)'
                        : 'Sign Out (Cloud Backup Stays Safe)',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.dangerRed),
                  ),
                  onPressed: () => auth.logout(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAuthFormCard(
    AuthProvider auth,
    bool isDark,
    bool isFil,
    Color headingColor,
    Color subtleText,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isRegisterMode
                  ? (isFil
                      ? 'Gumawa ng Family Account'
                      : 'Create a Family Account')
                  : (isFil
                      ? 'Mag-sign In para sa Backup'
                      : 'Sign In to Back Up & Share'),
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: headingColor,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isFil
                  ? 'Opsyonal: Gamitin ang app nang offline kahit walang account, o mag-sign in para maibahagi ang Go-Bag checklist at safety check-ins sa buong pamilya.'
                  : 'Optional: Use LifeCheckpoint offline without an account, or sign in with your family account to sync across devices.',
              style: TextStyle(fontSize: 13.5, color: subtleText, height: 1.4),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    showCheckmark: false,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    label: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(isFil ? 'Mag-sign In' : 'Sign In'),
                      ),
                    ),
                    selected: !_isRegisterMode,
                    selectedColor: AppTheme.primaryNavy,
                    labelStyle: TextStyle(
                      color: !_isRegisterMode ? Colors.white : headingColor,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(() => _isRegisterMode = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    showCheckmark: false,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    label: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(isFil ? 'Magrehistro' : 'Create Account'),
                      ),
                    ),
                    selected: _isRegisterMode,
                    selectedColor: AppTheme.primaryNavy,
                    labelStyle: TextStyle(
                      color: _isRegisterMode ? Colors.white : headingColor,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(() => _isRegisterMode = true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_isRegisterMode) ...[
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: isFil ? 'Buong Pangalan *' : 'Your Name *',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
                decoration: InputDecoration(
                  labelText: isFil
                      ? 'Mobile Number (11 digits) *'
                      : 'Mobile Number (11 digits) *',
                  hintText: '09171234567',
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email Address *',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              onChanged: (_) {
                if (_isRegisterMode) setState(() {});
              },
              onSubmitted: (_) {
                if (!_isRegisterMode && !_isSubmitting) {
                  _submitAuth(auth, isFil);
                }
              },
              decoration: InputDecoration(
                labelText: _isRegisterMode
                    ? (isFil
                        ? 'Password (8+ karakter, letra at numero) *'
                        : 'Password (8+ chars, letter & number) *')
                    : (isFil ? 'Password *' : 'Password *'),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  tooltip: _obscurePassword
                      ? (isFil ? 'Ipakita ang password' : 'Show password')
                      : (isFil ? 'Itago ang password' : 'Hide password'),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
            if (_isRegisterMode)
              _buildPasswordStrengthMeter(
                _passwordCtrl.text,
                isFil,
                subtleText,
              ),
            if (!_isRegisterMode) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  icon: const Icon(Icons.lock_reset_rounded, size: 17),
                  label: Text(
                    isFil ? 'Nakalimutan ang Password?' : 'Forgot Password?',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () => _showForgotPasswordDialog(auth, isFil),
                ),
              ),
            ],
            if (_isRegisterMode) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _householdCtrl,
                decoration: InputDecoration(
                  labelText: isFil
                      ? 'Pangalan ng Pamilya (hal. Pamilya Dela Cruz)'
                      : 'Family Name (optional, e.g. Dela Cruz Family)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _inviteCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: isFil
                      ? 'Family Invite Code (opsyonal — kung sasali sa pamilya)'
                      : 'Family Invite Code (optional — to join an existing kit)',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Checkbox(
                    value: _acceptedPrivacy,
                    activeColor: AppTheme.primaryNavy,
                    onChanged: (v) =>
                        setState(() => _acceptedPrivacy = v ?? false),
                  ),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isFil
                              ? 'Sumasang-ayon ako sa RA 10173 Data Privacy Notice.'
                              : 'I agree to the RA 10173 Data Privacy Notice.',
                          style: TextStyle(fontSize: 13, color: subtleText),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () =>
                              PrivacyNoticeDialog.show(context, isFil: isFil),
                          child: Text(
                            isFil ? 'Basahin' : 'Read Notice',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed:
                    _isSubmitting ? null : () => _submitAuth(auth, isFil),
                child: Text(
                  _isSubmitting
                      ? (isFil ? 'Sandali lang...' : 'Please wait...')
                      : (_isRegisterMode
                          ? (isFil
                              ? 'Gumawa ng Account at I-sync'
                              : 'Create Account & Back Up')
                          : (isFil ? 'Mag-sign In' : 'Sign In')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccessibilityCard(
    SettingsProvider settings,
    bool isDark,
    bool isFil,
    Color headingColor,
    Color subtleText,
    Color accentNavy,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.accessibility_new_rounded, color: accentNavy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isFil
                        ? 'Accessibility at Display (Senior / PWD)'
                        : 'Accessibility & Display (Senior / PWD)',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                isFil ? 'Malaking Teksto (Large Text 1.18×)' : 'Large Text Mode (1.18×)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: headingColor,
                ),
              ),
              subtitle: Text(
                isFil
                    ? 'Mas malinaw basahin para sa senior citizens at tuwing blackout.'
                    : 'Increases text scale for seniors, low-vision users, and blackout reading.',
                style: TextStyle(fontSize: 12.5, color: subtleText),
              ),
              value: settings.isLargeText,
              onChanged: (_) => settings.toggleLargeText(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportMyDataJson(AuthProvider auth, bool isFil) async {
    String? jsonContent;
    if (auth.isAuthenticated && !auth.isAdmin) {
      final res = await auth.exportHouseholdDataJson();
      if (res.ok && res.jsonText != null && res.jsonText!.isNotEmpty) {
        jsonContent = res.jsonText;
      }
    }
    if (jsonContent == null) {
      if (!mounted) return;
      final kit = context.read<KitProvider>();
      final emergency = context.read<EmergencyProvider>();
      final monitoring = context.read<MonitoringProvider>();
      final kitPayload = kit.exportSyncPayload();
      final customShelters = emergency.allEvacuationCenters
          .where((c) => emergency.isCustomCenter(c.id))
          .map(
            (c) => {
              'id': c.id,
              'name': c.name,
              'address': c.address,
              'city': c.city,
              'latitude': c.latitude,
              'longitude': c.longitude,
              'contactPerson': c.contactPerson,
              'contactNumber': c.contactNumber,
              'capacityPeople': c.capacityPeople,
              'isOpen': c.isOpen,
              'facilities': c.facilities,
              'isOfficial': false,
            },
          )
          .toList();
      final localBundle = {
        'schemaVersion': 1,
        'application': 'LifeCheckpoint (City of Manila)',
        'complianceNotice':
            'Exported under Republic Act No. 10173 (Data Privacy Act of 2012, Section 18 — Right to Data Portability).',
        'exportedAt': DateTime.now().toIso8601String(),
        'household': {
          'name': auth.householdName ?? emergency.emergencyPlan.householdName,
          'profile': kitPayload['profile'],
          'expiryAlertDays': kitPayload['expiryAlertDays'],
        },
        'emergencyPlan': emergency.emergencyPlan.toMap(),
        'kitItems': kitPayload['items'],
        'safetyCheckins': monitoring.safetyLog,
        'customShelters': customShelters,
      };
      jsonContent = const JsonEncoder.withIndent('  ').convert(localBundle);
    }

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final downloaded = downloadTextFile(
      filename: 'lifecheckpoint_backup_$stamp.json',
      content: jsonContent,
      mimeType: 'application/json;charset=utf-8',
    );
    if (!downloaded) {
      await Clipboard.setData(ClipboardData(text: jsonContent));
    }
    if (!mounted) return;
    _showSnack(
      downloaded
          ? (isFil
              ? 'Na-download na ang iyong portable JSON backup (RA 10173)!'
              : 'Portable JSON data backup downloaded (RA 10173 Section 18)!')
          : (isFil
              ? 'Nakopya ang iyong JSON backup sa clipboard.'
              : 'JSON data backup copied to clipboard.'),
    );
  }

  Future<void> _restoreBackupJson(AuthProvider auth, bool isFil) async {
    String? raw = await pickTextFile(accept: '.json,application/json');
    if ((raw == null || raw.trim().isEmpty) && mounted) {
      final pasteCtrl = TextEditingController();
      raw = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            isFil ? 'I-restore ang JSON Backup' : 'Restore Household JSON Backup',
          ),
          content: SizedBox(
            width: 440,
            child: TextField(
              controller: pasteCtrl,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: isFil
                    ? 'I-paste dito ang laman ng lifecheckpoint_backup.json...'
                    : 'Paste contents of lifecheckpoint_backup.json here...',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isFil ? 'Kanselahin' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, pasteCtrl.text.trim()),
              child: Text(isFil ? 'I-restore' : 'Restore'),
            ),
          ],
        ),
      );
      pasteCtrl.dispose();
    }
    if (raw == null || raw.trim().isEmpty || !mounted) return;

    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) {
        throw const FormatException('Backup file must be a JSON object.');
      }
      final map = Map<String, dynamic>.from(decoded);
      final kit = context.read<KitProvider>();
      final emergency = context.read<EmergencyProvider>();
      final monitoring = context.read<MonitoringProvider>();

      final hhMap = map['household'] is Map
          ? Map<String, dynamic>.from(map['household'] as Map)
          : <String, dynamic>{};
      final rawItems = map['kitItems'] is List
          ? (map['kitItems'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      final profileMap = hhMap['profile'] is Map
          ? Map<String, dynamic>.from(hhMap['profile'] as Map)
          : null;
      final alertDays = hhMap['expiryAlertDays'] is num
          ? (hhMap['expiryAlertDays'] as num).round()
          : null;

      if (rawItems.isEmpty && map['emergencyPlan'] is! Map) {
        throw const FormatException('No Go-Bag or Family Plan data found.');
      }

      if (rawItems.isNotEmpty || profileMap != null || alertDays != null) {
        await kit.applyRemoteSync(
          rawItems,
          profileMap,
          alertDays,
          replaceLocal: rawItems.isNotEmpty,
        );
      }
      if (map['emergencyPlan'] is Map) {
        await emergency.applyRemotePlan(
          Map<String, dynamic>.from(map['emergencyPlan'] as Map),
          forceReplace: true,
        );
      }
      if (map['customShelters'] is List) {
        final shelters = (map['customShelters'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (shelters.isNotEmpty) {
          await emergency.applyRemoteShelters(shelters);
        }
      }
      if (map['safetyCheckins'] is List) {
        final checkins = (map['safetyCheckins'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (checkins.isNotEmpty) {
          await monitoring.applyRemoteCheckins(checkins);
        }
      }

      if (auth.isAuthenticated && !auth.isAdmin) {
        auth.enqueueMutation('upsert_kit', kit.exportSyncPayload());
        auth.enqueueMutation('save_plan', emergency.emergencyPlan.toMap());
      }

      if (!mounted) return;
      _showSnack(
        isFil
            ? 'Matagumpay na na-restore ang iyong Go-Bag at Family Plan backup!'
            : 'Household Go-Bag & Family Plan backup restored successfully!',
      );
    } catch (_) {
      if (!mounted) return;
      _showSnack(
        isFil
            ? 'Hindi wastong LifeCheckpoint JSON backup file.'
            : 'Invalid LifeCheckpoint JSON backup file.',
        isError: true,
      );
    }
  }

  Widget _buildPrivacyComplianceCard(
    AuthProvider auth,
    bool isFil,
    Color headingColor,
    Color subtleText,
    Color accentNavy,
  ) {
    final isLargeText = context.read<SettingsProvider>().isLargeText;
    final stackButtons =
        MediaQuery.sizeOf(context).width < 400 && isLargeText;

    final exportBtn = FilledButton.tonalIcon(
      icon: const Icon(Icons.download_rounded, size: 18),
      label: Text(
        isFil ? 'I-export JSON' : 'Export Data (JSON)',
      ),
      onPressed: () => _exportMyDataJson(auth, isFil),
    );
    final restoreBtn = OutlinedButton.icon(
      icon: const Icon(Icons.upload_file_rounded, size: 18),
      label: Text(
        isFil ? 'I-restore Backup' : 'Restore JSON',
      ),
      onPressed: () => _restoreBackupJson(auth, isFil),
    );
    final noticeBtn = OutlinedButton.icon(
      icon: const Icon(Icons.policy_outlined, size: 18),
      label: Text(isFil ? 'Privacy Notice' : 'Privacy Notice'),
      onPressed: () => PrivacyNoticeDialog.show(context, isFil: isFil),
    );
    final eraseBtn = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppTheme.dangerRed,
        side: BorderSide(
          color: AppTheme.dangerRed.withAlpha(150),
        ),
      ),
      icon: const Icon(Icons.delete_outline_rounded, size: 18),
      label: Text(
        isFil ? 'Burahin Lokal' : 'Erase Local Data',
      ),
      onPressed: () => _confirmEraseLocalData(auth, isFil),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.verified_user_outlined, color: accentNavy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isFil
                        ? 'Privacy at Seguridad ng Datos (RA 10173)'
                        : 'Privacy & Your Data Rights (RA 10173)',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isFil
                  ? 'Ligtas na naka-encrypt ang iyong impormasyon. Maaari kang mag-export/restore ng JSON backup (Section 18 — Data Portability) o burahin ang iyong datos anumang oras.'
                  : 'Your household details are encrypted and private. Export/restore a portable JSON backup (Section 18 — Data Portability) or erase your data anytime.',
              style: TextStyle(fontSize: 13.5, color: subtleText, height: 1.4),
            ),
            const SizedBox(height: 12),
            if (!auth.isAdmin) ...[
              if (stackButtons) ...[
                SizedBox(width: double.infinity, child: exportBtn),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: restoreBtn),
              ] else
                Row(
                  children: [
                    Expanded(child: exportBtn),
                    const SizedBox(width: 8),
                    Expanded(child: restoreBtn),
                  ],
                ),
              const SizedBox(height: 8),
            ],
            if (stackButtons) ...[
              SizedBox(width: double.infinity, child: noticeBtn),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: eraseBtn),
            ] else
              Row(
                children: [
                  Expanded(child: noticeBtn),
                  const SizedBox(width: 8),
                  Expanded(child: eraseBtn),
                ],
              ),
            if (auth.isAuthenticated && !auth.isAdmin) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.dangerRed,
                    side: BorderSide(
                      color: AppTheme.dangerRed.withAlpha(160),
                    ),
                  ),
                  icon: const Icon(Icons.person_remove_outlined, size: 18),
                  label: Text(
                    isFil
                        ? 'Burahin ang Cloud Account (RA 10173)'
                        : 'Delete Cloud Account & Data (RA 10173)',
                  ),
                  onPressed: () => _confirmDeleteCloudAccount(auth, isFil),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteCloudAccount(
    AuthProvider auth,
    bool isFil,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isFil
              ? 'Burahin ang Cloud Account?'
              : 'Delete Cloud Account Permanently?',
        ),
        content: Text(
          isFil
              ? 'Permanenteng buburahin ang iyong account sa cloud alinsunod sa RA 10173 (Right to Erasure). Kung ikaw lang ang miyembro ng sambahayan, mabubura rin ang naka-save na Go-Bag, plano, at check-ins sa cloud.'
              : 'This permanently deletes your account from Supabase under RA 10173 (Right to Erasure). If you are the only member of your household, all cloud Go-Bag items, plans, and check-ins will also be permanently erased.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isFil ? 'Kanselahin' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isFil ? 'Burahin Account' : 'Delete Permanently'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final res = await auth.deleteCloudAccount();
      if (!mounted) return;
      if (res.ok) {
        _showSnack(
          isFil
              ? 'Permanenteng nabura na ang iyong cloud account.'
              : 'Your cloud account has been permanently deleted.',
        );
      } else {
        _showSnack(
          res.error ?? 'Failed to delete cloud account.',
          isError: true,
        );
      }
    }
  }

  Future<void> _confirmEraseLocalData(AuthProvider auth, bool isFil) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isFil ? 'Burahin ang Lokal na Datos?' : 'Erase Local Device Data?',
        ),
        content: Text(
          isFil
              ? 'Aalisin nito ang iyong session at naka-save na plano sa device na ito alinsunod sa RA 10173.'
              : 'This signs you out and clears locally stored plans, contacts, and offline data from this device under RA 10173.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isFil ? 'Kanselahin' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isFil ? 'Burahin' : 'Erase Data'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final kit = context.read<KitProvider>();
      final emergency = context.read<EmergencyProvider>();
      final monitoring = context.read<MonitoringProvider>();
      await auth.logout();
      await emergency.resetLocalSession();
      await monitoring.clearLocalSafetyLog();
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      await kit.loadItems();
      _showSnack(
        isFil
            ? 'Nabura na ang lokal na datos.'
            : 'All local device data has been erased.',
      );
    }
  }

  Future<void> _showForgotPasswordDialog(AuthProvider auth, bool isFil) async {
    final emailCtrl = TextEditingController(text: _emailCtrl.text.trim());
    final codeCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final confirmPassCtrl = TextEditingController();
    bool obscureNew = true;
    bool isSendingCode = false;
    bool codeSent = false;
    bool isSubmitting = false;
    String? infoMsg;
    String? errorMsg;

    final didReset = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> sendCode() async {
            final email = emailCtrl.text.trim();
            if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
              setDialogState(
                () => errorMsg = isFil
                    ? 'Maglagay ng wastong email address.'
                    : 'Please enter a valid email address.',
              );
              return;
            }
            setDialogState(() {
              isSendingCode = true;
              errorMsg = null;
              infoMsg = null;
            });
            final res = await auth.requestPasswordResetCode(email: email);
            if (!ctx.mounted) return;
            setDialogState(() {
              isSendingCode = false;
              if (res.ok) {
                codeSent = true;
                infoMsg = isFil
                    ? 'Naipadala ang 6-digit code sa iyong email (tingnan din ang Spam). May bisa ito sa loob ng 15 minuto.'
                    : '6-digit reset code sent! Check your email inbox (and Spam folder). Valid for 15 minutes.';
              } else {
                errorMsg = res.error ?? 'Could not send reset email.';
              }
            });
          }

          return AlertDialog(
            title: Row(
              children: [
                const Icon(
                  Icons.mark_email_read_outlined,
                  color: AppTheme.primaryNavy,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isFil ? 'I-reset ang Password' : 'Reset Forgotten Password',
                    style: const TextStyle(fontSize: 18),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isFil
                          ? 'Ilagay ang iyong email address para makatanggap ng 6-digit na reset code sa iyong Gmail.'
                          : 'Enter your registered email address and we will send a 6-digit verification code to your inbox.',
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      enabled: !isSendingCode && !isSubmitting,
                      decoration: const InputDecoration(
                        labelText: 'Email Address *',
                        prefixIcon: Icon(Icons.email_outlined, size: 19),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        icon: isSendingCode
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 17),
                        label: Text(
                          isSendingCode
                              ? (isFil ? 'Ipinapadala...' : 'Sending Code...')
                              : (codeSent
                                  ? (isFil
                                      ? 'Ipadala Ulit ang 6-Digit Code'
                                      : 'Resend 6-Digit Code')
                                  : (isFil
                                      ? 'Ipadala ang 6-Digit Code sa Email'
                                      : 'Send 6-Digit Code to Email')),
                        ),
                        onPressed:
                            isSendingCode || isSubmitting ? null : sendCode,
                      ),
                    ),
                    if (infoMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.safeGreen.withAlpha(24),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.safeGreen.withAlpha(100),
                          ),
                        ),
                        child: Text(
                          infoMsg!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.safeGreen,
                          ),
                        ),
                      ),
                    ],
                    if (codeSent) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.text,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        onChanged: (_) {
                          if (errorMsg != null) {
                            setDialogState(() => errorMsg = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: isFil
                              ? '6-Digit Code mula sa Email *'
                              : '6-Digit Email Code *',
                          hintText: 'e.g. 482915',
                          prefixIcon: const Icon(Icons.pin_outlined, size: 19),
                          suffixIcon: IconButton(
                            icon: const Icon(
                              Icons.content_paste_rounded,
                              size: 19,
                            ),
                            tooltip:
                                isFil ? 'I-paste ang 6-Digit Code' : 'Paste Code',
                            onPressed: () async {
                              try {
                                final clip = await Clipboard.getData(
                                  Clipboard.kTextPlain,
                                );
                                final digits = (clip?.text ?? '')
                                    .replaceAll(RegExp(r'\D'), '');
                                if (digits.isNotEmpty) {
                                  final six = digits.length > 6
                                      ? digits.substring(0, 6)
                                      : digits;
                                  codeCtrl.value = TextEditingValue(
                                    text: six,
                                    selection: TextSelection.collapsed(
                                      offset: six.length,
                                    ),
                                  );
                                  if (ctx.mounted && errorMsg != null) {
                                    setDialogState(() => errorMsg = null);
                                  }
                                }
                              } catch (_) {}
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: newPassCtrl,
                        obscureText: obscureNew,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: InputDecoration(
                          labelText: isFil
                              ? 'Bagong Password (8+ chars, letra at numero) *'
                              : 'New Password (8+ chars, letter & number) *',
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureNew
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setDialogState(() => obscureNew = !obscureNew),
                          ),
                        ),
                      ),
                      _buildPasswordStrengthMeter(
                        newPassCtrl.text,
                        isFil,
                        AppTheme.mutedSlate,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: confirmPassCtrl,
                        obscureText: obscureNew,
                        decoration: InputDecoration(
                          labelText: isFil
                              ? 'Ulitin ang Bagong Password *'
                              : 'Confirm New Password *',
                        ),
                      ),
                    ],
                    if (errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorMsg!,
                        style: const TextStyle(
                          color: AppTheme.dangerRed,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                child: Text(isFil ? 'Kanselahin' : 'Cancel'),
              ),
              if (codeSent)
                FilledButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final email = emailCtrl.text.trim();
                          final code = codeCtrl.text.replaceAll(
                            RegExp(r'\D'),
                            '',
                          );
                          final np = newPassCtrl.text;
                          final cp = confirmPassCtrl.text;

                          if (code.length != 6) {
                            setDialogState(
                              () => errorMsg = isFil
                                  ? 'Ilagay ang 6-digit na code mula sa iyong email.'
                                  : 'Please enter the 6-digit code sent to your email.',
                            );
                            return;
                          }
                          if (!_isStrongPassword(np)) {
                            setDialogState(
                              () => errorMsg = isFil
                                  ? 'Dapat may 8+ karakter na may letra at numero ang bagong password.'
                                  : 'New password must be 8+ characters with a letter and a number.',
                            );
                            return;
                          }
                          if (np != cp) {
                            setDialogState(
                              () => errorMsg = isFil
                                  ? 'Hindi magkatugma ang bagong password.'
                                  : 'Passwords do not match.',
                            );
                            return;
                          }

                          setDialogState(() {
                            isSubmitting = true;
                            errorMsg = null;
                          });
                          final res = await auth.resetPassword(
                            email: email,
                            code: code,
                            newPassword: np,
                          );
                          if (!ctx.mounted) return;
                          if (res.ok) {
                            _emailCtrl.text = email;
                            _passwordCtrl.clear();
                            Navigator.pop(ctx, true);
                          } else {
                            setDialogState(() {
                              isSubmitting = false;
                              errorMsg = res.error ?? 'Reset failed.';
                            });
                          }
                        },
                  child: Text(
                    isSubmitting
                        ? (isFil ? 'Pinapalitan...' : 'Resetting...')
                        : (isFil ? 'I-reset ang Password' : 'Reset Password'),
                  ),
                ),
            ],
          );
        },
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), () {
      emailCtrl.dispose();
      codeCtrl.dispose();
      newPassCtrl.dispose();
      confirmPassCtrl.dispose();
    });

    if (didReset == true && mounted) {
      _showSnack(
        isFil
            ? 'Napalitan na ang iyong password! Maaari ka nang mag-sign in.'
            : 'Password updated! You can now sign in with your new password.',
      );
    }
  }

  Future<void> _showChangePasswordDialog(AuthProvider auth, bool isFil) async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscure = true;
    bool isSubmitting = false;
    String? errorMsg;

    final didChange = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.key_rounded, color: AppTheme.primaryNavy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isFil ? 'Palitan ang Password' : 'Change Password',
                    style: const TextStyle(fontSize: 18),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: currentCtrl,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: isFil
                            ? 'Kasalukuyang Password *'
                            : 'Current Password *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: newCtrl,
                      obscureText: obscure,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: isFil
                            ? 'Bagong Password (8+ chars, letra at numero) *'
                            : 'New Password (8+ chars, letter & number) *',
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () =>
                              setDialogState(() => obscure = !obscure),
                        ),
                      ),
                    ),
                    _buildPasswordStrengthMeter(
                      newCtrl.text,
                      isFil,
                      AppTheme.mutedSlate,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: confirmCtrl,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: isFil
                            ? 'Ulitin ang Bagong Password *'
                            : 'Confirm New Password *',
                      ),
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorMsg!,
                        style: const TextStyle(
                          color: AppTheme.dangerRed,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                child: Text(isFil ? 'Kanselahin' : 'Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final cur = currentCtrl.text;
                        final np = newCtrl.text;
                        final cp = confirmCtrl.text;
                        if (cur.isEmpty) {
                          setDialogState(
                            () => errorMsg = isFil
                                ? 'Ilagay ang kasalukuyang password.'
                                : 'Enter your current password.',
                          );
                          return;
                        }
                        if (!_isStrongPassword(np)) {
                          setDialogState(
                            () => errorMsg = isFil
                                ? 'Dapat may 8+ karakter na may letra at numero ang bagong password.'
                                : 'New password must be 8+ characters with a letter and a number.',
                          );
                          return;
                        }
                        if (np != cp) {
                          setDialogState(
                            () => errorMsg = isFil
                                ? 'Hindi magkatugma ang bagong password.'
                                : 'New passwords do not match.',
                          );
                          return;
                        }

                        setDialogState(() {
                          isSubmitting = true;
                          errorMsg = null;
                        });
                        final res = await auth.changePassword(
                          currentPassword: cur,
                          newPassword: np,
                        );
                        if (!ctx.mounted) return;
                        if (res.ok) {
                          Navigator.pop(ctx, true);
                        } else {
                          setDialogState(() {
                            isSubmitting = false;
                            errorMsg = res.error ?? 'Update failed.';
                          });
                        }
                      },
                child: Text(
                  isSubmitting
                      ? (isFil ? 'Sine-save...' : 'Saving...')
                      : (isFil ? 'I-save ang Password' : 'Update Password'),
                ),
              ),
            ],
          );
        },
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), () {
      currentCtrl.dispose();
      newCtrl.dispose();
      confirmCtrl.dispose();
    });

    if (didChange == true && mounted) {
      _showSnack(
        isFil
            ? 'Matagumpay na napalitan ang iyong password!'
            : 'Password updated successfully!',
      );
    }
  }
}
