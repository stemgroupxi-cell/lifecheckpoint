import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/evacuation_centers_data.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/monitoring_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/action_feedback.dart';
import '../utils/app_theme.dart';
import '../utils/csv_download.dart';
import '../utils/location_service.dart';
import '../utils/pwa_bridge.dart';
import '../widgets/manila_map_picker.dart';
import '../widgets/responsive_container.dart';
import '../widgets/voice_call_dialog.dart';

class _CityPreset {
  final String label;
  final String city;
  final LatLng coords;

  const _CityPreset(this.label, this.city, this.coords);
}

const List<_CityPreset> _manilaPresets = [
  _CityPreset('Ermita / Malate', 'Manila', LatLng(14.5735, 120.9875)),
  _CityPreset('Paco', 'Manila', LatLng(14.5810, 120.9943)),
  _CityPreset('San Andres', 'Manila', LatLng(14.5690, 120.9877)),
  _CityPreset('Tondo / San Nicolas', 'Manila', LatLng(14.6120, 120.9690)),
  _CityPreset('Port Area / Baseco', 'Manila', LatLng(14.5903, 120.9592)),
  _CityPreset('Sampaloc', 'Manila', LatLng(14.6179, 120.9960)),
  _CityPreset('Sta. Mesa / San Miguel', 'Manila', LatLng(14.6020, 121.0125)),
  _CityPreset('Sta. Ana / Pandacan', 'Manila', LatLng(14.5812, 121.0128)),
  _CityPreset('Quiapo / Sta. Cruz', 'Manila', LatLng(14.6010, 120.9830)),
  _CityPreset('Intramuros / Binondo', 'Manila', LatLng(14.5945, 120.9745)),
];

class AdminDashboardScreen extends StatefulWidget {
  final bool isRootShell;

  const AdminDashboardScreen({super.key, this.isRootShell = false});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  final _codeCtrl = TextEditingController();
  final _householdSearchCtrl = TextEditingController();
  final _shelterSearchCtrl = TextEditingController();
  final _checkinSearchCtrl = TextEditingController();
  final _auditSearchCtrl = TextEditingController();
  final _advisoryTitleCtrl = TextEditingController();
  final _advisoryMsgCtrl = TextEditingController();
  final _advisoryAreaCtrl = TextEditingController(text: 'City of Manila');
  final MapController _triageMapController = MapController();
  final ScrollController _checkinsScrollCtrl = ScrollController();

  String _activeAdminCode = '';
  bool _unlocked = false;
  bool _obscureAdminCode = true;
  bool _isLoading = false;
  bool _isOverviewInFlight = false;
  bool _isPostingAdvisory = false;
  bool _autoRefreshEnabled = true;
  bool _sosAlertSoundEnabled = true;
  bool _sirenRinging = false;
  String _sirenAlertSummary = '';
  Timer? _sirenUiAutoClearTimer;
  int? _lastSeenPendingSosCount;
  bool _showTriageMap = true;
  bool _isPanningTriageMap = false;
  String? _selectedTriageCheckinId;
  String? _selectedTriageShelterId;
  int _triageAlertCursor = 0;
  DateTime? _lastFetchedAt;
  Timer? _autoRefreshTimer;
  String? _error;

  // Filters & sorting
  String _householdQuery = '';
  String _householdSort = 'LOWEST_READY'; // LOWEST_READY, RECENT, VULNERABLE, LARGEST
  String _shelterQuery = '';
  String _shelterStatusFilter = 'ALL'; // ALL, OPEN, STANDBY
  String _shelterCityFilter = 'ALL';
  String _checkinQuery = '';
  String _checkinFilter = 'ALL'; // ALL, HELP, EVAC, SAFE, ASSISTED
  String _auditQuery = '';
  String _auditCategory = 'ALL'; // ALL, SHELTER, SOS, ADVISORY, FLOOD, SECURITY
  String _advisorySeverity = 'warning'; // info, warning, critical

  static const String _adminSnapshotKey = 'lifecheckpoint_admin_snapshot_v1';

  Map<String, dynamic>? _overview;
  bool _isOnline = true;
  bool _showingCachedSnapshot = false;
  void Function()? _disposeConnectivity;
  void Function()? _disposeVisibility;
  DateTime? _lastFocusRefreshAt;
  bool _showDiagnostics = false;
  bool _pwaCacheActive = false;
  String _pwaCacheVersion = '';
  int _pwaCachedAssets = 0;

  Future<void> _restoreCachedAdminSnapshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_adminSnapshotKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map) return;
      final overviewMap = decoded['overview'];
      if (overviewMap is! Map) return;
      final savedAt = DateTime.tryParse((decoded['savedAt'] ?? '').toString());
      if (!mounted || _overview != null) return;
      setState(() {
        _overview = Map<String, dynamic>.from(overviewMap);
        _lastFetchedAt = savedAt;
        _showingCachedSnapshot = true;
        _isLoading = false;
      });
    } catch (_) {}
  }

  Future<void> _saveCachedAdminSnapshot(
    Map<String, dynamic> overview,
    DateTime fetchedAt,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _adminSnapshotKey,
        json.encode({
          'savedAt': fetchedAt.toIso8601String(),
          'overview': overview,
        }),
      );
    } catch (_) {}
  }

  Future<void> _clearCachedAdminSnapshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_adminSnapshotKey);
    } catch (_) {}
  }

  Future<void> _refreshPwaCacheStatus() async {
    final status = await getLivePwaCacheStatus();
    if (!mounted) return;
    if (_pwaCacheActive != status.active ||
        _pwaCacheVersion != status.version ||
        _pwaCachedAssets != status.assetCount) {
      setState(() {
        _pwaCacheActive = status.active;
        _pwaCacheVersion = status.version;
        _pwaCachedAssets = status.assetCount;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _isOnline = isDeviceOnline();
    _disposeConnectivity = listenConnectivity((online) {
      if (!mounted) return;
      final wasOffline = !_isOnline;
      setState(() => _isOnline = online);
      if (online && wasOffline && _unlocked) {
        _loadOverview(silent: true);
        _showSnack('Back online — refreshing live DRRM portal data!');
      }
    });
    _disposeVisibility = listenVisibility((visible) {
      if (!mounted ||
          !visible ||
          !_unlocked ||
          !_autoRefreshEnabled ||
          _isLoading ||
          _isOverviewInFlight ||
          !isDeviceOnline()) {
        return;
      }
      final now = DateTime.now();
      if (_lastFocusRefreshAt != null &&
          now.difference(_lastFocusRefreshAt!).inSeconds < 2) {
        return;
      }
      _lastFocusRefreshAt = now;
      _loadOverview(silent: true);
    });
    _refreshPwaCacheStatus();
    final auth = context.read<AuthProvider>();
    if (auth.isAdmin) {
      _unlocked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _restoreCachedAdminSnapshot();
        if (!mounted) return;
        _loadOverview(silent: _overview != null);
        _startAutoRefresh();
      });
    }
  }

  @override
  void dispose() {
    _disposeConnectivity?.call();
    _disposeVisibility?.call();
    _autoRefreshTimer?.cancel();
    _sirenUiAutoClearTimer?.cancel();
    stopAdminSosSiren();
    _tabController.dispose();
    _codeCtrl.dispose();
    _householdSearchCtrl.dispose();
    _shelterSearchCtrl.dispose();
    _checkinSearchCtrl.dispose();
    _auditSearchCtrl.dispose();
    _advisoryTitleCtrl.dispose();
    _advisoryMsgCtrl.dispose();
    _advisoryAreaCtrl.dispose();
    _checkinsScrollCtrl.dispose();
    super.dispose();
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    if (!_autoRefreshEnabled || !_unlocked) return;
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted &&
          _unlocked &&
          !_isLoading &&
          !_isOverviewInFlight &&
          isDeviceOnline() &&
          isDocumentVisible()) {
        _loadOverview(silent: true);
      }
    });
  }

  void _toggleAutoRefresh() {
    setState(() {
      _autoRefreshEnabled = !_autoRefreshEnabled;
    });
    if (_autoRefreshEnabled) {
      _startAutoRefresh();
      _showSnack('Live auto-refresh enabled (every 5s).');
    } else {
      _autoRefreshTimer?.cancel();
      _showSnack('Auto-refresh paused.');
    }
  }

  void _triggerSosSiren(String summary, {int maxDurationMs = 45000}) {
    _sirenUiAutoClearTimer?.cancel();
    startAdminSosSiren(maxDurationMs: maxDurationMs);
    if (mounted) {
      setState(() {
        _sirenRinging = true;
        _sirenAlertSummary = summary;
      });
    }
    _sirenUiAutoClearTimer = Timer(
      Duration(milliseconds: maxDurationMs + 150),
      () {
        if (mounted && _sirenRinging) {
          setState(() => _sirenRinging = false);
        }
      },
    );
  }

  void _silenceSosSiren() {
    _sirenUiAutoClearTimer?.cancel();
    _sirenUiAutoClearTimer = null;
    stopAdminSosSiren();
    if (mounted && _sirenRinging) {
      setState(() => _sirenRinging = false);
    }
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

  Future<void> _unlockWithCode() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Please enter your Admin Code.');
      return;
    }
    _activeAdminCode = code;
    await _loadOverview(fromUnlock: true);
    if (_unlocked) _startAutoRefresh();
  }

  Future<void> _loadOverview({
    bool fromUnlock = false,
    bool silent = false,
  }) async {
    if (_isOverviewInFlight && silent) return;
    if (!isDeviceOnline()) {
      if (!silent && mounted) {
        const offlineMsg =
            'Device is offline — reconnect to load live DRRM portal data.';
        setState(() {
          _isLoading = false;
          _error = offlineMsg;
        });
        if (!fromUnlock && _overview != null) {
          _showSnack(offlineMsg, isError: true);
        }
      }
      return;
    }
    _isOverviewInFlight = true;
    final auth = context.read<AuthProvider>();
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      _refreshPwaCacheStatus();
      final res = await auth.fetchAdminOverview(
        adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
      );

      if (!mounted) return;
      final hadOverview = _overview != null;
      final errMsg = res.error ?? 'Invalid Admin Code or server unreachable.';
      setState(() {
        _isLoading = false;
        if (res.ok && res.data != null) {
          _overview = res.data;
          _unlocked = true;
          _lastFetchedAt = DateTime.now();
          _showingCachedSnapshot = false;
          _error = null;
        } else if (!silent) {
          if (fromUnlock) _unlocked = false;
          _error = errMsg;
        }
      });
      if (res.ok && res.data != null && auth.isAdmin) {
        _saveCachedAdminSnapshot(res.data!, _lastFetchedAt ?? DateTime.now());
      }
      if (!res.ok && !silent && !fromUnlock && hadOverview && mounted) {
        _showSnack(errMsg, isError: true);
      }

      // Detect newly arrived unacknowledged SOS check-ins during live refresh & alert dispatcher
      if (res.ok && res.data != null && mounted) {
        final nextCounts = res.data!['counts'];
        final nextNeedHelp = nextCounts is Map
            ? ((nextCounts['checkinsNeedingHelp'] ?? 0) as num).toInt()
            : 0;
        if (nextNeedHelp == 0 && _sirenRinging) {
          _silenceSosSiren();
        }
        if (_lastSeenPendingSosCount != null &&
            nextNeedHelp > _lastSeenPendingSosCount!) {
          final delta = nextNeedHelp - _lastSeenPendingSosCount!;
          String latestLabel = '';
          final rawCheckins = res.data!['recentCheckins'];
          if (rawCheckins is List) {
            for (final item in rawCheckins) {
              if (item is Map && item['acknowledgedAt'] == null) {
                final st = (item['status'] ?? '').toString().toUpperCase();
                if (st.contains('ASSIST') || st.contains('HELP')) {
                  latestLabel =
                      '${item['authorName'] ?? 'Resident'} (${item['householdName'] ?? 'Household'})';
                  break;
                }
              }
            }
          }
          final alertSummary = latestLabel.isNotEmpty
              ? '$latestLabel needs urgent assistance!'
              : '$delta new household SOS alert${delta == 1 ? '' : 's'} received!';
          if (_sosAlertSoundEnabled) {
            _triggerSosSiren(alertSummary);
          }
          showBrowserNotification(
            title: 'EMERGENCY SOS — LifeCheckpoint Admin',
            body: alertSummary,
            tag: 'lifecheckpoint-admin-sos',
          );
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppTheme.dangerRed,
              duration: const Duration(seconds: 7),
              content: Text('NEW SOS ALERT: $alertSummary'),
              action: SnackBarAction(
                label: 'View SOS',
                textColor: Colors.white,
                onPressed: () {
                  if (!mounted) return;
                  _silenceSosSiren();
                  setState(() => _checkinFilter = 'HELP');
                  _tabController.animateTo(2);
                },
              ),
            ),
          );
        }
        _lastSeenPendingSosCount = nextNeedHelp;

        // Keep local Nearby Map shelters immediately synced with Admin changes
        final rawShelters = res.data!['shelters'];
        if (rawShelters is List) {
          final mapped = rawShelters
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (mapped.isNotEmpty) {
            context.read<EmergencyProvider>().applyRemoteShelters(mapped);
          }
        }
      }
    } finally {
      _isOverviewInFlight = false;
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _toggleShelterOpen(
    Map<String, dynamic> shelter,
    bool nextOpen,
  ) async {
    final auth = context.read<AuthProvider>();
    final id = (shelter['id'] ?? '').toString();
    final previousOpen = shelter['isOpen'] == true;

    // Optimistic UI update for instant feedback
    setState(() {
      final list = _overview?['shelters'] as List<dynamic>?;
      if (list != null) {
        for (final item in list) {
          if (item is Map && (item['id'] ?? '').toString() == id) {
            item['isOpen'] = nextOpen;
          }
        }
      }
      final counts = _overview?['counts'];
      if (counts is Map && previousOpen != nextOpen) {
        final cur = (counts['openShelters'] ?? 0) as int;
        counts['openShelters'] = (cur + (nextOpen ? 1 : -1)).clamp(0, 9999);
      }
    });

    final res = await auth.updateOfficialShelter(
      id: id,
      isOpen: nextOpen,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _showSnack(
        '${shelter['name']} marked ${nextOpen ? 'OPEN' : 'STANDBY'}.',
      );
      _loadOverview(silent: true);
    } else {
      // Roll back optimistic state on error
      setState(() {
        final list = _overview?['shelters'] as List<dynamic>?;
        if (list != null) {
          for (final item in list) {
            if (item is Map && (item['id'] ?? '').toString() == id) {
              item['isOpen'] = previousOpen;
            }
          }
        }
        final counts = _overview?['counts'];
        if (counts is Map && previousOpen != nextOpen) {
          final cur = (counts['openShelters'] ?? 0) as int;
          counts['openShelters'] =
              (cur + (previousOpen ? 1 : -1)).clamp(0, 9999);
        }
      });
      _showSnack(res.error ?? 'Update failed.', isError: true);
    }
  }

  Future<void> _showShelterEditorDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(
      text: isEdit ? (existing['name'] ?? '').toString() : '',
    );
    final addressCtrl = TextEditingController(
      text: isEdit ? (existing['address'] ?? '').toString() : '',
    );
    final cityCtrl = TextEditingController(
      text: isEdit ? (existing['city'] ?? 'Manila').toString() : 'Manila',
    );
    final contactPersonCtrl = TextEditingController(
      text: isEdit
          ? (existing['contactPerson'] ?? 'Manila DRRMO').toString()
          : 'Manila DRRMO',
    );
    final phoneCtrl = TextEditingController(
      text: isEdit
          ? (existing['contactNumber'] ?? '(02) 8568-6909').toString()
          : '(02) 8568-6909',
    );
    final capCtrl = TextEditingController(
      text: isEdit
          ? (existing['capacityPeople'] ?? 500).toString()
          : '800',
    );
    final occCtrl = TextEditingController(
      text: isEdit
          ? (existing['currentOccupancy'] ?? 0).toString()
          : '0',
    );
    final facCtrl = TextEditingController(
      text: isEdit
          ? (existing['facilities'] ?? '').toString()
          : 'Covered Court, Relief Distribution, Medical Desk',
    );

    final initialLat = isEdit
        ? ((existing['latitude'] as num?)?.toDouble() ?? 14.5822)
        : 14.5822;
    final initialLng = isEdit
        ? ((existing['longitude'] as num?)?.toDouble() ?? 120.9882)
        : 120.9882;
    final latCtrl = TextEditingController(text: initialLat.toStringAsFixed(5));
    final lngCtrl = TextEditingController(text: initialLng.toStringAsFixed(5));
    final mapSearchCtrl = TextEditingController();
    final dialogScrollCtrl = ScrollController();
    final miniMapController = MapController();
    LatLng pickedPoint = LatLng(initialLat, initialLng);
    bool isPanningMap = false;
    bool isSearchingPlace = false;
    List<ManilaPlaceResult> placeResults = [];
    String? nameError;
    String? placeSearchHint;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void movePin(LatLng point, {double zoom = 14.5}) {
            setDialogState(() {
              pickedPoint = point;
              latCtrl.text = point.latitude.toStringAsFixed(5);
              lngCtrl.text = point.longitude.toStringAsFixed(5);
            });
            try {
              miniMapController.move(point, zoom.clamp(10.0, 18.5));
            } catch (_) {}
          }

          void zoomMiniMap(double delta) {
            try {
              final cam = miniMapController.camera;
              miniMapController.move(
                cam.center,
                (cam.zoom + delta).clamp(10.0, 18.5),
              );
            } catch (_) {}
          }

          Future<void> runPlaceSearch() async {
            final q = mapSearchCtrl.text.trim();
            if (q.isEmpty) {
              setDialogState(() {
                placeResults = [];
                placeSearchHint = null;
              });
              return;
            }
            setDialogState(() {
              isSearchingPlace = true;
              placeSearchHint = null;
            });
            final matches = await searchManilaPlaces(q);
            if (!ctx.mounted) return;
            setDialogState(() {
              isSearchingPlace = false;
              placeResults = matches;
              if (matches.isEmpty) {
                placeSearchHint =
                    'No match found in Manila. Try Full-Screen Map or tap a district.';
              }
            });
          }

          return AlertDialog(
            title: Text(
              isEdit
                  ? 'Edit Evacuation Center'
                  : 'Add Official Evacuation Center',
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                controller: dialogScrollCtrl,
                physics: isPanningMap
                    ? const NeverScrollableScrollPhysics()
                    : const ClampingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      onChanged: (_) {
                        if (nameError != null) {
                          setDialogState(() => nameError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Shelter / Facility Name *',
                        errorText: nameError,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Full Address *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: cityCtrl,
                            decoration: const InputDecoration(labelText: 'City'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: capCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Capacity (people)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: occCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Occupancy',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: contactPersonCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Officer / Office',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Hotline',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: facCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Facilities / Services',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Pin Location in City of Manila',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          icon: const Icon(Icons.open_in_full_rounded, size: 15),
                          label: const Text(
                            'Full-Screen Map',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: () async {
                            final picked = await ManilaFullScreenMapPicker.show(
                              ctx,
                              initialPoint: pickedPoint,
                            );
                            if (picked != null && ctx.mounted) {
                              if (picked.suggestedAddress != null &&
                                  addressCtrl.text.trim().isEmpty) {
                                addressCtrl.text = picked.suggestedAddress!;
                              }
                              movePin(picked.coords, zoom: 16.0);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: mapSearchCtrl,
                            textInputAction: TextInputAction.search,
                            onChanged: (_) => setDialogState(() {}),
                            onSubmitted: (_) => runPlaceSearch(),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 19,
                              ),
                              hintText:
                                  'Search street, school, or barangay in Manila...',
                              suffixIcon: mapSearchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 17,
                                      ),
                                      onPressed: () {
                                        mapSearchCtrl.clear();
                                        setDialogState(() {
                                          placeResults = [];
                                          placeSearchHint = null;
                                        });
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: isSearchingPlace ? null : runPlaceSearch,
                          child: isSearchingPlace
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Find'),
                        ),
                      ],
                    ),
                    if (placeSearchHint != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        placeSearchHint!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.mutedSlate,
                        ),
                      ),
                    ],
                    if (placeResults.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 160),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(ctx).dividerColor,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: placeResults.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final p = placeResults[idx];
                            return ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.place_rounded,
                                color: AppTheme.dangerRed,
                                size: 18,
                              ),
                              title: Text(
                                p.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                p.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onTap: () {
                                if (addressCtrl.text.trim().isEmpty) {
                                  addressCtrl.text =
                                      '${p.title}, ${p.subtitle}';
                                }
                                setDialogState(() => placeResults = []);
                                movePin(p.coords, zoom: 16.5);
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _manilaPresets.map((preset) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                preset.label,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () {
                                cityCtrl.text = preset.city;
                                movePin(preset.coords, zoom: 14.5);
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Listener(
                      onPointerDown: (_) =>
                          setDialogState(() => isPanningMap = true),
                      onPointerUp: (_) =>
                          setDialogState(() => isPanningMap = false),
                      onPointerCancel: (_) =>
                          setDialogState(() => isPanningMap = false),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          height: 235,
                          child: Stack(
                            children: [
                              FlutterMap(
                                mapController: miniMapController,
                                options: MapOptions(
                                  initialCenter: pickedPoint,
                                  initialZoom: 14.0,
                                  minZoom: 10.0,
                                  maxZoom: 18.5,
                                  interactionOptions: const InteractionOptions(
                                    flags: InteractiveFlag.all &
                                        ~InteractiveFlag.rotate,
                                  ),
                                  onTap: (_, latLng) => movePin(
                                    latLng,
                                    zoom: miniMapController.camera.zoom,
                                  ),
                                ),
                                children: [
                                  TileLayer(
                                    urlTemplate:
                                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                    userAgentPackageName:
                                        'com.lifecheckpoint.app',
                                  ),
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: pickedPoint,
                                        width: 40,
                                        height: 40,
                                        child: const Icon(
                                          Icons.location_pin,
                                          color: AppTheme.dangerRed,
                                          size: 38,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Positioned(
                                top: 8,
                                left: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withAlpha(165),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Drag freely or tap to move pin',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 8,
                                bottom: 8,
                                child: Column(
                                  children: [
                                    Material(
                                      color: Colors.white,
                                      elevation: 2,
                                      borderRadius: BorderRadius.circular(8),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => zoomMiniMap(1.0),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(
                                            Icons.add_rounded,
                                            size: 20,
                                            color: AppTheme.primaryNavy,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Material(
                                      color: Colors.white,
                                      elevation: 2,
                                      borderRadius: BorderRadius.circular(8),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => zoomMiniMap(-1.0),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(
                                            Icons.remove_rounded,
                                            size: 20,
                                            color: AppTheme.primaryNavy,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: latCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Latitude',
                            ),
                            onChanged: (v) {
                              final p = double.tryParse(v.trim());
                              if (p != null && p >= -90 && p <= 90) {
                                setDialogState(() {
                                  pickedPoint = LatLng(p, pickedPoint.longitude);
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: lngCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Longitude',
                            ),
                            onChanged: (v) {
                              final p = double.tryParse(v.trim());
                              if (p != null && p >= -180 && p <= 180) {
                                setDialogState(() {
                                  pickedPoint = LatLng(pickedPoint.latitude, p);
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (nameCtrl.text.trim().isEmpty) {
                    setDialogState(
                      () => nameError = 'Please enter a shelter name first.',
                    );
                    if (dialogScrollCtrl.hasClients) {
                      dialogScrollCtrl.animateTo(
                        0,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOut,
                      );
                    }
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: Text(isEdit ? 'Save Changes' : 'Publish Shelter'),
              ),
            ],
          );
        },
      ),
    );

    final name = nameCtrl.text.trim();
    final address = addressCtrl.text.trim();
    final city = cityCtrl.text.trim();
    final contactPerson = contactPersonCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    final cap = int.tryParse(capCtrl.text.trim()) ?? 500;
    final occ = (int.tryParse(occCtrl.text.trim()) ?? 0).clamp(0, 100000);
    final lat = double.tryParse(latCtrl.text.trim()) ?? pickedPoint.latitude;
    final lng = double.tryParse(lngCtrl.text.trim()) ?? pickedPoint.longitude;
    final facilities = facCtrl.text.trim();

    Future.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      addressCtrl.dispose();
      cityCtrl.dispose();
      contactPersonCtrl.dispose();
      phoneCtrl.dispose();
      capCtrl.dispose();
      occCtrl.dispose();
      facCtrl.dispose();
      latCtrl.dispose();
      lngCtrl.dispose();
      mapSearchCtrl.dispose();
      dialogScrollCtrl.dispose();
    });

    if (submitted != true || !mounted) return;
    final auth = context.read<AuthProvider>();

    if (isEdit) {
      final res = await auth.updateOfficialShelter(
        id: (existing['id'] ?? '').toString(),
        name: name,
        address: address.isEmpty ? 'City of Manila' : address,
        city: city.isEmpty ? 'Manila' : city,
        contactPerson: contactPerson,
        contactNumber: phone,
        capacityPeople: cap,
        currentOccupancy: occ,
        latitude: lat,
        longitude: lng,
        facilities: facilities,
        adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
      );
      if (!mounted) return;
      if (res.ok) {
        _showSnack('Updated "$name" successfully.');
        await _loadOverview();
      } else {
        _showSnack(res.error ?? 'Could not update shelter.', isError: true);
      }
    } else {
      final res = await auth.createOfficialShelter(
        adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
        shelter: {
          'name': name,
          'address': address.isEmpty ? 'City of Manila' : address,
          'city': city.isEmpty ? 'Manila' : city,
          'contactPerson': contactPerson,
          'contactNumber': phone,
          'capacityPeople': cap,
          'currentOccupancy': occ,
          'latitude': lat,
          'longitude': lng,
          'facilities': facilities,
          'isOpen': true,
        },
      );
      if (!mounted) return;
      if (res.ok) {
        _showSnack('Official shelter published to Supabase!');
        await _loadOverview();
      } else {
        _showSnack(res.error ?? 'Could not add shelter.', isError: true);
      }
    }
  }

  Future<void> _confirmDeleteShelter(Map<String, dynamic> shelter) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Shelter?'),
        content: Text(
          'Remove "${shelter['name']}" from the cloud shelter directory?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.dangerRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final auth = context.read<AuthProvider>();
    final res = await auth.deleteOfficialShelter(
      id: (shelter['id'] ?? '').toString(),
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _showSnack('Shelter removed.');
      await _loadOverview();
    } else {
      _showSnack(res.error ?? 'Could not remove shelter.', isError: true);
    }
  }

  Future<void> _toggleCheckinAcknowledged(
    Map<String, dynamic> checkin,
    bool nextAck,
  ) async {
    final auth = context.read<AuthProvider>();
    final id = (checkin['id'] ?? '').toString();
    final res = await auth.acknowledgeCheckin(
      id: id,
      acknowledged: nextAck,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      final pushNote = nextAck && res.pushSent > 0
          ? ' (Web Push sent to ${res.pushSent} device${res.pushSent == 1 ? '' : 's'})'
          : '';
      _showSnack(
        nextAck
            ? 'Marked check-in as assisted$pushNote.'
            : 'Reopened check-in for follow-up.',
      );
      await _loadOverview(silent: true);
    } else {
      _showSnack(res.error ?? 'Could not update check-in.', isError: true);
    }
  }

  Future<void> _publishAdvisory() async {
    final title = _advisoryTitleCtrl.text.trim();
    final message = _advisoryMsgCtrl.text.trim();
    final area = _advisoryAreaCtrl.text.trim();
    final safeArea = area.isEmpty ? 'City of Manila' : area;
    if (title.isEmpty || message.isEmpty) {
      _showSnack('Please enter both an advisory title and message.',
          isError: true);
      return;
    }

    // Require explicit confirmation before sending WARNING or CRITICAL push alerts city-wide
    if (_advisorySeverity == 'critical' || _advisorySeverity == 'warning') {
      final health = _overview?['systemHealth'];
      final pushSubs = health is Map
          ? ((health['pushSubscribersCount'] ?? 0) as num).toInt()
          : 0;
      final isCrit = _advisorySeverity == 'critical';
      final accent = isCrit ? AppTheme.dangerRed : AppTheme.warningAmber;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                isCrit
                    ? Icons.report_problem_rounded
                    : Icons.warning_amber_rounded,
                color: accent,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isCrit
                      ? 'Confirm CRITICAL Broadcast?'
                      : 'Confirm DRRM Warning Broadcast?',
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This alert will immediately appear on every City of Manila household dashboard and send Web Push notifications to $pushSubs subscribed device${pushSubs == 1 ? '' : 's'}.',
                  style: const TextStyle(fontSize: 13.5),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: accent.withAlpha(22),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: accent.withAlpha(110)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_advisorySeverity.toUpperCase()} • $safeArea',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        message,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.send_rounded, size: 16),
              label: const Text('Confirm & Broadcast'),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _isPostingAdvisory = true);
    final auth = context.read<AuthProvider>();
    final monitoring = context.read<MonitoringProvider>();
    try {
      final res = await auth.createAdvisory(
        title: title,
        message: message,
        severity: _advisorySeverity,
        area: safeArea,
        adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
      );
      if (!mounted) return;

      if (res.ok) {
        _advisoryTitleCtrl.clear();
        _advisoryMsgCtrl.clear();
        final pushMsg = res.pushSent > 0
            ? 'Official advisory published! Web Push sent to ${res.pushSent} device${res.pushSent == 1 ? '' : 's'}.'
            : 'Official advisory published to all households! (0 background push devices subscribed)';
        _showSnack(pushMsg);
        await _loadOverview(silent: true);
        monitoring.refreshAdvisoriesOnly();
      } else {
        _showSnack(res.error ?? 'Could not publish advisory.', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isPostingAdvisory = false);
      }
    }
  }

  Future<void> _showEditAdvisoryDialog(Map<String, dynamic> advisory) async {
    final titleCtrl = TextEditingController(
      text: (advisory['title'] ?? '').toString(),
    );
    final areaCtrl = TextEditingController(
      text: (advisory['area'] ?? 'City of Manila').toString(),
    );
    final msgCtrl = TextEditingController(
      text: (advisory['message'] ?? '').toString(),
    );
    String severity = (advisory['severity'] ?? 'warning').toString().toLowerCase();
    if (severity != 'info' && severity != 'warning' && severity != 'critical') {
      severity = 'warning';
    }
    String? titleError;
    String? msgError;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Edit Published Advisory'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Updates the live advisory text cleanly without sending duplicate push notifications.',
                    style: TextStyle(fontSize: 12.5, color: AppTheme.mutedSlate),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ('info', 'Info', AppTheme.primaryAccent),
                      ('warning', 'Warning', AppTheme.warningAmber),
                      ('critical', 'Critical', AppTheme.dangerRed),
                    ].map((opt) {
                      final isSel = severity == opt.$1;
                      return ChoiceChip(
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        label: Text(opt.$2),
                        selected: isSel,
                        selectedColor: opt.$3,
                        labelStyle: TextStyle(
                          color: isSel ? Colors.white : null,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        ),
                        onSelected: (_) =>
                            setDialogState(() => severity = opt.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    onChanged: (_) {
                      if (titleError != null) {
                        setDialogState(() => titleError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Advisory Title *',
                      errorText: titleError,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: areaCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Affected Area (City of Manila)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: msgCtrl,
                    maxLines: 3,
                    onChanged: (_) {
                      if (msgError != null) {
                        setDialogState(() => msgError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Official Message *',
                      errorText: msgError,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final tEmpty = titleCtrl.text.trim().isEmpty;
                final mEmpty = msgCtrl.text.trim().isEmpty;
                if (tEmpty || mEmpty) {
                  setDialogState(() {
                    titleError = tEmpty ? 'Please enter an advisory title.' : null;
                    msgError = mEmpty ? 'Please enter the official message.' : null;
                  });
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );

    final nextTitle = titleCtrl.text.trim();
    final nextArea = areaCtrl.text.trim().isEmpty
        ? 'City of Manila'
        : areaCtrl.text.trim();
    final nextMsg = msgCtrl.text.trim();
    Future.delayed(const Duration(milliseconds: 400), () {
      titleCtrl.dispose();
      areaCtrl.dispose();
      msgCtrl.dispose();
    });

    if (saved != true || !mounted) return;
    final auth = context.read<AuthProvider>();
    final monitoring = context.read<MonitoringProvider>();
    final res = await auth.updateAdvisory(
      id: (advisory['id'] ?? '').toString(),
      title: nextTitle,
      area: nextArea,
      message: nextMsg,
      severity: severity,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _showSnack('Advisory updated cleanly.');
      await _loadOverview(silent: true);
      monitoring.refreshAdvisoriesOnly();
    } else {
      _showSnack(res.error ?? 'Could not update advisory.', isError: true);
    }
  }

  Future<void> _toggleAdvisoryActive(
    Map<String, dynamic> advisory,
    bool nextActive,
  ) async {
    final auth = context.read<AuthProvider>();
    final monitoring = context.read<MonitoringProvider>();
    final id = (advisory['id'] ?? '').toString();

    setState(() {
      final list = _overview?['advisories'] as List<dynamic>?;
      if (list != null) {
        for (final item in list) {
          if (item is Map && (item['id'] ?? '').toString() == id) {
            item['isActive'] = nextActive;
          }
        }
      }
    });

    final res = await auth.updateAdvisory(
      id: id,
      isActive: nextActive,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _showSnack(
        nextActive ? 'Advisory reactivated.' : 'Advisory marked resolved.',
      );
      _loadOverview(silent: true);
      monitoring.refreshAdvisoriesOnly();
    } else {
      _showSnack(res.error ?? 'Update failed.', isError: true);
      _loadOverview(silent: true);
    }
  }

  Future<void> _deleteAdvisory(Map<String, dynamic> advisory) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Advisory?'),
        content: Text('Delete "${advisory['title']}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.dangerRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final auth = context.read<AuthProvider>();
    final monitoring = context.read<MonitoringProvider>();
    final res = await auth.deleteAdvisory(
      id: (advisory['id'] ?? '').toString(),
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _showSnack('Advisory deleted.');
      await _loadOverview(silent: true);
      monitoring.refreshAdvisoriesOnly();
    } else {
      _showSnack(res.error ?? 'Could not delete advisory.', isError: true);
    }
  }

  Future<void> _updateShelterOccupancy(
    Map<String, dynamic> shelter,
    int nextOccupancy,
  ) async {
    final auth = context.read<AuthProvider>();
    final id = (shelter['id'] ?? '').toString();
    final safeOcc = nextOccupancy.clamp(0, 100000);
    final prevOcc = ((shelter['currentOccupancy'] ?? 0) as num).toInt();
    final cap = ((shelter['capacityPeople'] ?? 0) as num).toInt();
    final wasOpen = shelter['isOpen'] == true;

    setState(() {
      final list = _overview?['shelters'] as List<dynamic>?;
      if (list != null) {
        for (final item in list) {
          if (item is Map && (item['id'] ?? '').toString() == id) {
            item['currentOccupancy'] = safeOcc;
          }
        }
      }
    });

    final res = await auth.updateOfficialShelter(
      id: id,
      currentOccupancy: safeOcc,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _loadOverview(silent: true);
      if (wasOpen && cap > 0 && safeOcc >= cap && prevOcc < cap) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.warningAmber,
            duration: const Duration(seconds: 7),
            content: Text(
              '${shelter['name']} reached 100% capacity ($safeOcc/$cap). Switch to STANDBY so residents route elsewhere?',
            ),
            action: SnackBarAction(
              label: 'Mark Standby',
              textColor: Colors.white,
              onPressed: () {
                if (!mounted) return;
                _toggleShelterOpen(shelter, false);
              },
            ),
          ),
        );
      }
    } else {
      setState(() {
        final list = _overview?['shelters'] as List<dynamic>?;
        if (list != null) {
          for (final item in list) {
            if (item is Map && (item['id'] ?? '').toString() == id) {
              item['currentOccupancy'] = prevOcc;
            }
          }
        }
      });
      _showSnack(res.error ?? 'Could not update occupancy.', isError: true);
    }
  }

  Future<void> _showExactOccupancyDialog(Map<String, dynamic> shelter) async {
    final cap = ((shelter['capacityPeople'] ?? 0) as num).toInt();
    final curOcc = ((shelter['currentOccupancy'] ?? 0) as num).toInt();
    final occCtrl = TextEditingController(text: '$curOcc');
    String? occError;

    final nextVal = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Set Exact Shelter Occupancy'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${shelter['name']} (Capacity: $cap people)',
                style:
                    const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: occCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  if (occError != null) {
                    setDialogState(() => occError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Current Evacuees Count',
                  hintText: 'e.g., 145',
                  errorText: occError,
                ),
                onSubmitted: (_) {
                  final parsed = int.tryParse(occCtrl.text.trim());
                  if (parsed == null || parsed < 0) {
                    setDialogState(
                      () => occError = 'Enter a valid whole number (0 or more).',
                    );
                    return;
                  }
                  Navigator.pop(ctx, parsed.clamp(0, 100000));
                },
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('Empty (0)'),
                    onPressed: () {
                      occCtrl.text = '0';
                      if (occError != null) setDialogState(() => occError = null);
                    },
                  ),
                  if (cap > 0)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('50% (${(cap * 0.5).round()})'),
                      onPressed: () {
                        occCtrl.text = '${(cap * 0.5).round()}';
                        if (occError != null) {
                          setDialogState(() => occError = null);
                        }
                      },
                    ),
                  if (cap > 0)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Full ($cap)'),
                      onPressed: () {
                        occCtrl.text = '$cap';
                        if (occError != null) {
                          setDialogState(() => occError = null);
                        }
                      },
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final parsed = int.tryParse(occCtrl.text.trim());
                if (parsed == null || parsed < 0) {
                  setDialogState(
                    () => occError = 'Enter a valid whole number (0 or more).',
                  );
                  return;
                }
                Navigator.pop(ctx, parsed.clamp(0, 100000));
              },
              child: const Text('Update Count'),
            ),
          ],
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 350), occCtrl.dispose);
    if (nextVal != null && mounted) {
      await _updateShelterOccupancy(shelter, nextVal);
    }
  }

  Future<void> _showEditFloodNoteDialog(Map<String, dynamic> corridor) async {
    String selectedStatus =
        (corridor['status'] ?? 'passable').toString().toLowerCase();
    final noteCtrl = TextEditingController(
      text: (corridor['notes'] ?? '').toString(),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Update Manila Flood Corridor'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${corridor['corridor']} (${corridor['district']})',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ('passable', 'Passable', AppTheme.safeGreen),
                      ('gutter_deep', 'Gutter-Deep', AppTheme.warningAmber),
                      ('knee_deep', 'Knee-Deep', Colors.deepOrange),
                      ('impassable', 'Not Passable', AppTheme.dangerRed),
                    ].map((opt) {
                      final isSel = selectedStatus == opt.$1;
                      return ChoiceChip(
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          opt.$2,
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: isSel,
                        selectedColor: opt.$3,
                        labelStyle: TextStyle(
                          color: isSel ? Colors.white : null,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        ),
                        onSelected: (_) =>
                            setDialogState(() => selectedStatus = opt.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    maxLength: 280,
                    decoration: const InputDecoration(
                      labelText: 'DRRMO Field Note (shown on Alerts & Map)',
                      hintText:
                          'e.g., Waist-deep near España–Blumentritt; passable only to rescue trucks.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Update'),
            ),
          ],
        ),
      ),
    );

    final customNote = noteCtrl.text.trim();
    Future.delayed(const Duration(milliseconds: 350), noteCtrl.dispose);
    if (saved == true && mounted) {
      await _updateFloodCorridor(
        corridor,
        selectedStatus,
        notes: customNote.isNotEmpty ? customNote : null,
      );
    }
  }

  Future<void> _updateFloodCorridor(
    Map<String, dynamic> corridor,
    String nextStatus, {
    String? notes,
  }) async {
    final auth = context.read<AuthProvider>();
    final monitoring = context.read<MonitoringProvider>();
    final id = (corridor['id'] ?? '').toString();
    final defaultNote = notes ??
        switch (nextStatus) {
          'gutter_deep' => 'Gutter-deep water — passable to all vehicles with caution.',
          'knee_deep' => 'Knee-deep flood — NOT passable to light vehicles.',
          'impassable' => 'Severe flooding — IMPASSABLE to all vehicles. Evacuate if needed.',
          _ => 'All lanes clear and passable to all types of vehicles.',
        };

    setState(() {
      final list = _overview?['floodCorridors'] as List<dynamic>?;
      if (list != null) {
        for (final item in list) {
          if (item is Map && (item['id'] ?? '').toString() == id) {
            item['status'] = nextStatus;
            item['notes'] = defaultNote;
          }
        }
      }
    });

    final res = await auth.updateFloodCorridor(
      id: id,
      status: nextStatus,
      notes: defaultNote,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      _showSnack('Updated ${corridor['corridor']} to ${nextStatus.replaceAll('_', ' ').toUpperCase()}.');
      _loadOverview(silent: true);
      monitoring.refreshFloodCorridors();
    } else {
      _showSnack(res.error ?? 'Could not update flood status.', isError: true);
      _loadOverview(silent: true);
    }
  }

  Future<void> _copyCsv() async {
    final auth = context.read<AuthProvider>();
    final res = await auth.exportEvaluationsCsv(
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok && res.csv != null) {
      await Clipboard.setData(ClipboardData(text: res.csv!));
      _showSnack('ISO/IEC 25010 CSV dataset copied to clipboard!');
    } else {
      _showSnack(res.error ?? 'Unable to export CSV.', isError: true);
    }
  }

  Future<void> _downloadCsvFile() async {
    final auth = context.read<AuthProvider>();
    final res = await auth.exportEvaluationsCsv(
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok && res.csv != null) {
      final downloaded = downloadTextFile(
        filename: 'lifecheckpoint_iso25010_evaluations.csv',
        content: res.csv!,
      );
      if (downloaded) {
        _showSnack('Downloaded lifecheckpoint_iso25010_evaluations.csv!');
      } else {
        await Clipboard.setData(ClipboardData(text: res.csv!));
        _showSnack('CSV copied to clipboard (file download is web-only).');
      }
    } else {
      _showSnack(res.error ?? 'Unable to export CSV.', isError: true);
    }
  }

  Future<void> _exportHouseholdsCsv() async {
    final auth = context.read<AuthProvider>();
    final res = await auth.exportAdminHouseholdsCsv(
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok && res.csv != null) {
      final downloaded = downloadTextFile(
        filename: 'lifecheckpoint_households_sitrep.csv',
        content: res.csv!,
      );
      if (downloaded) {
        _showSnack('Downloaded lifecheckpoint_households_sitrep.csv!');
      } else {
        await Clipboard.setData(ClipboardData(text: res.csv!));
        _showSnack('Households SitRep CSV copied to clipboard.');
      }
      _loadOverview(silent: true);
    } else {
      _showSnack(res.error ?? 'Unable to export Households CSV.', isError: true);
    }
  }

  Future<void> _exportCheckinsCsv() async {
    final auth = context.read<AuthProvider>();
    final res = await auth.exportAdminCheckinsCsv(
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok && res.csv != null) {
      final downloaded = downloadTextFile(
        filename: 'lifecheckpoint_sos_checkins_sitrep.csv',
        content: res.csv!,
      );
      if (downloaded) {
        _showSnack('Downloaded lifecheckpoint_sos_checkins_sitrep.csv!');
      } else {
        await Clipboard.setData(ClipboardData(text: res.csv!));
        _showSnack('SOS Check-Ins SitRep CSV copied to clipboard.');
      }
      _loadOverview(silent: true);
    } else {
      _showSnack(res.error ?? 'Unable to export Check-Ins CSV.', isError: true);
    }
  }

  ({String label, Color color}) _likertInterpretation(double score) {
    if (score <= 0) {
      return (label: 'No Responses', color: AppTheme.mutedSlate);
    }
    if (score >= 4.5) {
      return (label: 'Highly Acceptable', color: AppTheme.safeGreen);
    }
    if (score >= 3.5) {
      return (label: 'Acceptable', color: Colors.teal.shade700);
    }
    if (score >= 2.5) {
      return (label: 'Moderately Acceptable', color: AppTheme.warningAmber);
    }
    if (score >= 1.5) {
      return (label: 'Fairly Acceptable', color: Colors.deepOrange);
    }
    return (label: 'Needs Improvement', color: AppTheme.dangerRed);
  }

  int _vulnerabilityScore(Map<String, dynamic> h) {
    final p = Map<String, dynamic>.from(h['profile'] as Map? ?? {});
    int score = 0;
    if (((p['seniors'] ?? 0) as num) > 0) score += 3;
    if (((p['infants'] ?? 0) as num) > 0) score += 3;
    if (p['hasChronicMedicalNeeds'] == true) score += 4;
    if (p['isFloodProne'] == true) score += 1;
    if (p['isEarthquakeZone'] == true) score += 1;
    return score;
  }

  void _showHouseholdDetailSheet(
    Map<String, dynamic> h,
    bool isDark,
    Color headingColor,
    Color subtleText,
  ) {
    final profile = Map<String, dynamic>.from(h['profile'] as Map? ?? {});
    final adults = (profile['adults'] ?? 2) as num;
    final children = (profile['children'] ?? 0) as num;
    final infants = (profile['infants'] ?? 0) as num;
    final seniors = (profile['seniors'] ?? 0) as num;
    final pets = (profile['pets'] ?? 0) as num;
    final isFlood = profile['isFloodProne'] == true;
    final isQuake = profile['isEarthquakeZone'] == true;
    final hasMed = profile['hasChronicMedicalNeeds'] == true;

    final readiness = ((h['readinessPct'] ?? 0) as num).toDouble();
    final barColor = readiness >= 80
        ? AppTheme.safeGreen
        : (readiness >= 50 ? AppTheme.warningAmber : AppTheme.dangerRed);
    final updatedAt = DateTime.tryParse((h['updatedAt'] ?? '').toString());
    final homeAddress = (h['homeAddress'] ?? '').toString().trim();
    final primaryMeet = (h['primaryMeetingPoint'] ?? '').toString().trim();
    final secondaryMeet = (h['secondaryMeetingPoint'] ?? '').toString().trim();
    final code = (h['inviteCode'] ?? '-').toString();
    final accounts = (h['accounts'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final fallbackEmails = (h['memberEmails'] as List<dynamic>? ?? [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final familyMembers = (h['familyMembers'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final emergencyContacts = (h['emergencyContacts'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    String? copiedEmail;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (h['name'] ?? 'Household').toString(),
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: headingColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Invite Code: $code • ${h['accountCount'] ?? 1} ${(h['accountCount'] ?? 1) == 1 ? 'account' : 'accounts'} linked',
                              style: TextStyle(fontSize: 13, color: subtleText),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: barColor.withAlpha(isDark ? 45 : 22),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${readiness.toStringAsFixed(0)}% Ready',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: barColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: (readiness / 100).clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor:
                          isDark ? AppTheme.darkElevated : AppTheme.lightBorder,
                      color: barColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${h['packedCount'] ?? 0} of ${h['itemCount'] ?? 0} Go-Bag items packed${updatedAt != null ? ' • Last synced ${DateFormat('MMM d, h:mm a').format(updatedAt.toLocal())}' : ''}',
                    style: TextStyle(fontSize: 12.5, color: subtleText),
                  ),
                  if ((h['id'] ?? '').toString().trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.teal.shade700,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 42),
                        ),
                        icon: const Icon(
                          Icons.wifi_calling_3_rounded,
                          size: 18,
                        ),
                        label: const Text(
                          'In-App Voice Call (Free • Laptop / Mobile)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () {
                          final hhId = (h['id'] ?? '').toString().trim();
                          final hhName =
                              (h['name'] ?? 'Household').toString();
                          String? fallbackPhone;
                          for (final acc in accounts) {
                            final p =
                                (acc['phoneNumber'] ?? '').toString().trim();
                            if (p.isNotEmpty) {
                              fallbackPhone = p;
                              break;
                            }
                          }
                          if (fallbackPhone == null) {
                            for (final ct in emergencyContacts) {
                              final p =
                                  (ct['phoneNumber'] ?? '').toString().trim();
                              if (p.isNotEmpty) {
                                fallbackPhone = p;
                                break;
                              }
                            }
                          }
                          VoiceCallDialog.startAdminCall(
                            ctx,
                            householdId: hhId,
                            householdName: hhName,
                            contactPhone: fallbackPhone,
                            adminCode: _activeAdminCode.isNotEmpty
                                ? _activeAdminCode
                                : null,
                          );
                        },
                      ),
                    ),
                  ],
                  const Divider(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Registered Account Holders',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: headingColor,
                          ),
                        ),
                      ),
                      Text(
                        'RA 10173 • DRRM Triage',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: subtleText,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (accounts.isNotEmpty)
                    ...accounts.map((acc) {
                      final accName =
                          (acc['fullName'] ?? 'Resident').toString().trim();
                      final accEmail =
                          (acc['email'] ?? '').toString().trim();
                      final accPhone =
                          (acc['phoneNumber'] ?? '').toString().trim();
                      final joined = DateTime.tryParse(
                        (acc['createdAt'] ?? '').toString(),
                      )?.toLocal();
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppTheme.darkElevated
                              : AppTheme.surfaceBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.darkBorder
                                : AppTheme.lightBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: AppTheme.primaryAccent
                                  .withAlpha(isDark ? 50 : 22),
                              child: Icon(
                                Icons.person_outline_rounded,
                                size: 17,
                                color: isDark
                                    ? Colors.lightBlue.shade200
                                    : AppTheme.primaryAccent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    accName,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: headingColor,
                                    ),
                                  ),
                                  if (accPhone.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 1),
                                      child: Text(
                                        accPhone,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? Colors.tealAccent
                                              : Colors.teal.shade800,
                                        ),
                                      ),
                                    ),
                                  if (accEmail.isNotEmpty)
                                    Text(
                                      '$accEmail${joined != null ? ' • Joined ${DateFormat('MMM d, y').format(joined)}' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtleText,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (accPhone.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 32),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                    ),
                                  ),
                                  icon: const Icon(Icons.call_rounded, size: 14),
                                  label: const Text(
                                    'Call',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                  onPressed: () {
                                    final emergency =
                                        context.read<EmergencyProvider>();
                                    ActionFeedback.callWithFeedback(
                                      context,
                                      emergency,
                                      accPhone,
                                      accName,
                                    );
                                  },
                                ),
                              ),
                            if (accEmail.isNotEmpty)
                              copiedEmail == accEmail
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.safeGreen
                                            .withAlpha(isDark ? 45 : 22),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.check_rounded,
                                            size: 14,
                                            color: AppTheme.safeGreen,
                                          ),
                                          SizedBox(width: 3),
                                          Text(
                                            'Copied',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.safeGreen,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Copy email',
                                      icon: Icon(
                                        Icons.copy_rounded,
                                        size: 16,
                                        color: subtleText,
                                      ),
                                      onPressed: () {
                                        Clipboard.setData(
                                          ClipboardData(text: accEmail),
                                        );
                                        setSheetState(
                                          () => copiedEmail = accEmail,
                                        );
                                        Future.delayed(
                                          const Duration(seconds: 2),
                                          () {
                                            if (ctx.mounted &&
                                                copiedEmail == accEmail) {
                                              setSheetState(
                                                () => copiedEmail = null,
                                              );
                                            }
                                          },
                                        );
                                      },
                                    ),
                          ],
                        ),
                      );
                    })
                  else if (fallbackEmails.isNotEmpty)
                    ...fallbackEmails.map(
                      (email) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• $email',
                          style: TextStyle(fontSize: 13, color: headingColor),
                        ),
                      ),
                    )
                  else
                    Text(
                      'No linked resident email available.',
                      style: TextStyle(fontSize: 13, color: subtleText),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'Home Address / Barangay',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 17,
                        color: homeAddress.isNotEmpty
                            ? AppTheme.primaryAccent
                            : subtleText,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          homeAddress.isEmpty
                              ? 'Not provided in Family Plan yet'
                              : homeAddress,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: homeAddress.isNotEmpty
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: homeAddress.isNotEmpty
                                ? headingColor
                                : subtleText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (emergencyContacts.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Family Emergency Contacts (${emergencyContacts.length})',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: headingColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...emergencyContacts.map((ct) {
                      final ctName = (ct['name'] ?? 'Contact').toString();
                      final rel = (ct['relationship'] ?? '').toString().trim();
                      final phone = (ct['phoneNumber'] ?? '').toString().trim();
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppTheme.darkElevated
                              : AppTheme.surfaceBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.darkBorder
                                : AppTheme.lightBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    rel.isNotEmpty ? '$ctName ($rel)' : ctName,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: headingColor,
                                    ),
                                  ),
                                  Text(
                                    phone,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: subtleText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.call_rounded, size: 15),
                              label: const Text(
                                'Call',
                                style: TextStyle(fontSize: 12),
                              ),
                              onPressed: () {
                                final emergency =
                                    context.read<EmergencyProvider>();
                                ActionFeedback.callWithFeedback(
                                  context,
                                  emergency,
                                  phone,
                                  ctName,
                                );
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                  if (familyMembers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Family Medical & Blood Profiles (ICE)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: headingColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...familyMembers.map((m) {
                      final mName = (m['name'] ?? '').toString();
                      final role = (m['roleOrAge'] ?? '').toString().trim();
                      final blood = (m['bloodType'] ?? 'Unknown').toString();
                      final med = (m['medicalConditions'] ?? 'None').toString();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Tooltip(
                              message: 'Blood Type: $blood',
                              child: Container(
                                width: 44,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppTheme.dangerRed
                                      .withAlpha(isDark ? 45 : 22),
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: AppTheme.dangerRed.withAlpha(110),
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    blood.trim().toLowerCase() == 'unknown'
                                        ? 'N/A'
                                        : blood,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.dangerRed,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    role.isNotEmpty ? '$mName ($role)' : mName,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: headingColor,
                                    ),
                                  ),
                                  Text(
                                    'Medical / Allergies: $med',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: subtleText,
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
                  const Divider(height: 24),
                  Text(
                    'Household Size & Composition',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _infoPill('Adults: $adults', AppTheme.primaryAccent, isDark),
                      _infoPill('Children: $children', Colors.indigo, isDark),
                      _infoPill(
                        'Infants: $infants',
                        infants > 0 ? AppTheme.dangerRed : subtleText,
                        isDark,
                      ),
                      _infoPill(
                        'Seniors: $seniors',
                        seniors > 0 ? AppTheme.warningAmber : subtleText,
                        isDark,
                      ),
                      _infoPill('Pets: $pets', Colors.teal, isDark),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'DRRM Vulnerability & Hazard Flags',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (hasMed)
                        _infoPill(
                          'Chronic Medical Needs',
                          AppTheme.dangerRed,
                          isDark,
                          icon: Icons.medical_services_outlined,
                        ),
                      if (seniors > 0)
                        _infoPill(
                          'Senior Citizens Present',
                          AppTheme.warningAmber,
                          isDark,
                          icon: Icons.elderly_rounded,
                        ),
                      if (infants > 0)
                        _infoPill(
                          'Infants Present',
                          AppTheme.dangerRed,
                          isDark,
                          icon: Icons.child_friendly_rounded,
                        ),
                      if (isFlood)
                        _infoPill(
                          'Flood-Prone Zone',
                          Colors.blue.shade700,
                          isDark,
                          icon: Icons.water_rounded,
                        ),
                      if (isQuake)
                        _infoPill(
                          'Earthquake Zone',
                          Colors.deepOrange,
                          isDark,
                          icon: Icons.sensors_rounded,
                        ),
                      if (!hasMed &&
                          seniors == 0 &&
                          infants == 0 &&
                          !isFlood &&
                          !isQuake)
                        _infoPill(
                          'No special vulnerability flags',
                          AppTheme.safeGreen,
                          isDark,
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Saved Family Meeting Points',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Primary: ${primaryMeet.isEmpty ? 'Not configured yet' : primaryMeet}',
                    style: TextStyle(fontSize: 13.5, color: headingColor),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Secondary: ${secondaryMeet.isEmpty ? 'Not configured yet' : secondaryMeet}',
                    style: TextStyle(fontSize: 13.5, color: subtleText),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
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

  Widget _infoPill(String text, Color color, bool isDark, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(isDark ? 45 : 20),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final auth = context.watch<AuthProvider>();
    final isDark = settings.isDarkMode;
    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final activeTabColor =
        isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;

    if (!_unlocked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin & DRRM Portal')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  AppTheme.primaryNavy,
                                  AppTheme.primaryAccent,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.admin_panel_settings_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Admin Portal Login',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: headingColor,
                                  ),
                                ),
                                Text(
                                  'Authorized DRRM Staff & System Administrators',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: subtleText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Enter your authorized Admin Code to manage City of Manila evacuation centers, broadcast advisories, monitor emergency check-ins, and export ISO/IEC 25010 research surveys.',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: subtleText,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _codeCtrl,
                        obscureText: _obscureAdminCode,
                        onSubmitted: (_) => _unlockWithCode(),
                        decoration: InputDecoration(
                          labelText: 'Admin Access Code',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureAdminCode
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            tooltip: _obscureAdminCode
                                ? 'Show admin code'
                                : 'Hide admin code',
                            onPressed: () => setState(
                              () => _obscureAdminCode = !_obscureAdminCode,
                            ),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          style: const TextStyle(
                            color: AppTheme.dangerRed,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: _isLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.lock_open_rounded, size: 18),
                          label: Text(
                            _isLoading ? 'Verifying...' : 'Unlock Admin Portal',
                          ),
                          onPressed: _isLoading ? null : _unlockWithCode,
                        ),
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

    final counts =
        Map<String, dynamic>.from(_overview?['counts'] as Map? ?? {});
    final needHelp = (counts['checkinsNeedingHelp'] ?? 0) as int;
    final activeAdvisories = (counts['activeAdvisories'] ?? 0) as int;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isRootShell,
        title: Row(
          children: [
            if (widget.isRootShell) ...[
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
                  Icons.admin_panel_settings_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isRootShell
                        ? 'LifeCheckpoint Admin Portal'
                        : 'Admin & DRRM Portal',
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (_lastFetchedAt != null)
                    Text(
                      '${auth.isAdmin && (auth.fullName ?? '').isNotEmpty ? '${auth.fullName} • ' : ''}Updated ${DateFormat('h:mm:ss a').format(_lastFetchedAt!)} • ${_autoRefreshEnabled ? 'Live 5s' : 'Manual'}',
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
          if (_sirenRinging)
            IconButton(
              icon: const Icon(
                Icons.volume_off_rounded,
                color: AppTheme.dangerRed,
              ),
              tooltip: 'Silence Active SOS Siren',
              onPressed: _silenceSosSiren,
            )
          else
            PopupMenuButton<String>(
              tooltip: _sosAlertSoundEnabled
                  ? 'SOS Siren ON (Tap to Test or Mute)'
                  : 'SOS Siren Muted (Tap to Enable)',
              icon: Icon(
                _sosAlertSoundEnabled
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
                color:
                    _sosAlertSoundEnabled ? AppTheme.primaryAccent : subtleText,
              ),
              onSelected: (choice) {
                if (choice == 'toggle') {
                  setState(
                    () => _sosAlertSoundEnabled = !_sosAlertSoundEnabled,
                  );
                  if (!_sosAlertSoundEnabled) {
                    _silenceSosSiren();
                  }
                  _showSnack(
                    _sosAlertSoundEnabled
                        ? 'Emergency SOS dispatch siren enabled.'
                        : 'Emergency SOS dispatch siren muted.',
                  );
                } else if (choice == 'test') {
                  _triggerSosSiren(
                    'Siren speaker check (auto-stops in 2.5s)',
                    maxDurationMs: 2500,
                  );
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem<String>(
                  value: 'toggle',
                  child: Row(
                    children: [
                      Icon(
                        _sosAlertSoundEnabled
                            ? Icons.notifications_off_outlined
                            : Icons.notifications_active_outlined,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _sosAlertSoundEnabled
                            ? 'Mute Auto SOS Siren'
                            : 'Enable Auto SOS Siren',
                      ),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'test',
                  child: Row(
                    children: [
                      Icon(
                        Icons.campaign_rounded,
                        size: 18,
                        color: AppTheme.dangerRed,
                      ),
                      SizedBox(width: 8),
                      Text('Test Emergency Siren (2.5s)'),
                    ],
                  ),
                ),
              ],
            ),
          IconButton(
            icon: Icon(
              _autoRefreshEnabled
                  ? Icons.sync_rounded
                  : Icons.sync_disabled_rounded,
              color: _autoRefreshEnabled ? AppTheme.safeGreen : subtleText,
            ),
            tooltip: _autoRefreshEnabled
                ? 'Live Auto-Refresh ON (5s) — Tap to Pause'
                : 'Auto-Refresh OFF — Tap to Enable',
            onPressed: _toggleAutoRefresh,
          ),
          IconButton(
            icon: _isLoading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: activeTabColor,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Live Data',
            onPressed: _isLoading ? null : () => _loadOverview(),
          ),
          IconButton(
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
            onPressed: () => settings.toggleDarkMode(),
          ),
          if (auth.isAdmin)
            MediaQuery.of(context).size.width >= 600
                ? Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.dangerRed,
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text(
                        'Sign Out',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      onPressed: () async {
                        _autoRefreshTimer?.cancel();
                        _silenceSosSiren();
                        await _clearCachedAdminSnapshot();
                        await auth.logout();
                        if (!context.mounted) return;
                        if (!widget.isRootShell && Navigator.canPop(context)) {
                          Navigator.pop(context);
                        }
                      },
                    ),
                  )
                : IconButton(
                    icon: const Icon(
                      Icons.logout_rounded,
                      color: AppTheme.dangerRed,
                    ),
                    tooltip: 'Sign Out of Admin Account',
                    onPressed: () async {
                      _autoRefreshTimer?.cancel();
                      _silenceSosSiren();
                      await _clearCachedAdminSnapshot();
                      await auth.logout();
                      if (!context.mounted) return;
                      if (!widget.isRootShell && Navigator.canPop(context)) {
                        Navigator.pop(context);
                      }
                    },
                  )
          else
            IconButton(
              icon: const Icon(Icons.lock_outline_rounded),
              tooltip: 'Lock Admin Portal',
              onPressed: () {
                _autoRefreshTimer?.cancel();
                _silenceSosSiren();
                _clearCachedAdminSnapshot();
                setState(() {
                  _unlocked = false;
                  _activeAdminCode = '';
                  _codeCtrl.clear();
                  _overview = null;
                  _showingCachedSnapshot = false;
                  _lastSeenPendingSosCount = null;
                });
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.center,
          indicatorColor: activeTabColor,
          indicatorWeight: 3,
          labelColor: activeTabColor,
          unselectedLabelColor: subtleText,
          dividerColor: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          labelStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
          tabs: [
            const Tab(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.dashboard_outlined, size: 18),
                  SizedBox(width: 6),
                  Text('Overview'),
                ],
              ),
            ),
            const Tab(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.roofing_rounded, size: 18),
                  SizedBox(width: 6),
                  Text('Shelters'),
                ],
              ),
            ),
            Tab(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.health_and_safety_outlined, size: 18),
                  const SizedBox(width: 6),
                  const Text('Check-Ins'),
                  if (needHelp > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.dangerRed,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '$needHelp',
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
            Tab(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.campaign_outlined, size: 18),
                  const SizedBox(width: 6),
                  const Text('Advisories'),
                  if (activeAdvisories > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.warningAmber,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '$activeAdvisories',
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
            const Tab(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.analytics_outlined, size: 18),
                  SizedBox(width: 6),
                  Text('Survey'),
                ],
              ),
            ),
            const Tab(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history_edu_outlined, size: 18),
                  SizedBox(width: 6),
                  Text('Audit'),
                ],
              ),
            ),
          ],
        ),
      ),
      body: _isLoading && _overview == null
          ? const Center(child: CircularProgressIndicator())
          : _overview == null && _error != null
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                size: 42,
                                color: AppTheme.warningAmber,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Unable to Load Live DRRM Data',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: headingColor,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: subtleText,
                                ),
                              ),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('Retry Connection'),
                                onPressed: () => _loadOverview(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (_sirenRinging)
                      Container(
                        width: double.infinity,
                        color: AppTheme.dangerRed,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.crisis_alert_rounded,
                                  size: 19,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'EMERGENCY SOS SIREN — $_sirenAlertSummary',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(
                                      color: Colors.white70,
                                    ),
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  onPressed: () {
                                    _silenceSosSiren();
                                    setState(() => _checkinFilter = 'HELP');
                                    _tabController.animateTo(2);
                                  },
                                  child: const Text(
                                    'View SOS',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: AppTheme.dangerRed,
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.volume_off_rounded,
                                    size: 15,
                                  ),
                                  label: const Text(
                                    'Silence',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  onPressed: _silenceSosSiren,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    if (!_isOnline || _showingCachedSnapshot)
                      Container(
                        width: double.infinity,
                        color: const Color(0xFF92400E),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.cloud_off_rounded,
                              size: 16,
                              color: Colors.amberAccent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                !_isOnline
                                    ? 'Offline Snapshot (Read-Only)${_lastFetchedAt != null ? ' • Saved ${DateFormat('MMM d, h:mm a').format(_lastFetchedAt!)}' : ''} — Household contacts & shelters remain viewable; reconnect to broadcast or edit.'
                                    : 'Showing cached DRRM snapshot while syncing live updates...',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildOverviewTab(isDark, headingColor, subtleText),
                          _buildSheltersTab(isDark, headingColor, subtleText),
                          _buildCheckinsTab(isDark, headingColor, subtleText),
                          _buildAdvisoriesTab(isDark, headingColor, subtleText),
                          _buildSurveyTab(isDark, headingColor, subtleText),
                          _buildAuditLogTab(isDark, headingColor, subtleText),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Color _kitReqStatusColor(String status, bool isDark) {
    switch (status) {
      case 'ready_for_pickup':
        return isDark ? Colors.tealAccent : Colors.teal.shade700;
      case 'approved':
        return isDark ? Colors.lightBlue.shade200 : AppTheme.primaryAccent;
      case 'fulfilled':
        return AppTheme.safeGreen;
      case 'declined':
        return AppTheme.dangerRed;
      default:
        return AppTheme.warningAmber;
    }
  }

  String _kitReqStatusLabel(String status) {
    switch (status) {
      case 'ready_for_pickup':
        return 'Ready for Pickup';
      case 'approved':
        return 'Approved';
      case 'fulfilled':
        return 'Fulfilled';
      case 'declined':
        return 'Declined';
      default:
        return 'Pending';
    }
  }

  Future<void> _showKitAssistanceRespondDialog(
    Map<String, dynamic> req,
  ) async {
    final id = (req['id'] ?? '').toString();
    if (id.isEmpty) return;
    final currentStatus = (req['status'] ?? 'pending').toString();
    String selectedStatus =
        currentStatus == 'pending' ? 'ready_for_pickup' : currentStatus;
    final replyCtrl = TextEditingController(
      text: (req['lguReply'] ?? '').toString(),
    );
    bool saving = false;

    const presets = [
      (
        label: 'Ready at Barangay Hall',
        status: 'ready_for_pickup',
        text:
            'Approved! Claim your Go-Bag replenishment pack at your Barangay Hall (Mon–Fri, 9AM–4PM) with a valid Manila ID.',
      ),
      (
        label: 'Manila DRRMO Pickup',
        status: 'ready_for_pickup',
        text:
            'Ready for pickup at Manila DRRMO Operations Desk. Present your LifeCheckpoint Household Name & ID.',
      ),
      (
        label: 'Fulfilled / Delivered',
        status: 'fulfilled',
        text:
            'Replenishment kit delivered & verified by Barangay DRRM Committee (BDRRMC). Stay safe!',
      ),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Respond to Barangay Kit Request'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${req['householdName'] ?? 'Household'} • ${req['barangay'] ?? ''} (${req['district'] ?? 'Manila'})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey(selectedStatus),
                    initialValue: selectedStatus,
                    decoration: const InputDecoration(
                      labelText: 'Request Status',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'pending', child: Text('Pending')),
                      DropdownMenuItem(value: 'approved', child: Text('Approved')),
                      DropdownMenuItem(
                        value: 'ready_for_pickup',
                        child: Text('Ready for Pickup'),
                      ),
                      DropdownMenuItem(
                        value: 'fulfilled',
                        child: Text('Fulfilled / Delivered'),
                      ),
                      DropdownMenuItem(value: 'declined', child: Text('Declined')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedStatus = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '1-Tap LGU Response Presets:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets
                        .map(
                          (p) => ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              p.label,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onPressed: () {
                              setDialogState(() {
                                selectedStatus = p.status;
                                replyCtrl.text = p.text;
                              });
                            },
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: replyCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Pickup / Coordination Message to Resident',
                      hintText:
                          'Enter pickup schedule, Barangay Hall desk, or guidance...',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              icon: saving
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 17),
              label: const Text('Save & Notify'),
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      final auth = context.read<AuthProvider>();
                      final res = await auth.updateAdminKitAssistance(
                        id: id,
                        status: selectedStatus,
                        lguReply: replyCtrl.text.trim(),
                        adminCode: _activeAdminCode.isNotEmpty
                            ? _activeAdminCode
                            : null,
                      );
                      if (!ctx.mounted) return;
                      if (!res.ok) {
                        setDialogState(() => saving = false);
                        _showSnack(
                          res.error ?? 'Could not update request.',
                          isError: true,
                        );
                        return;
                      }
                      Navigator.pop(ctx);
                      _showSnack(
                        'Kit request updated (${_kitReqStatusLabel(selectedStatus)})${res.pushSent > 0 ? ' • Push sent!' : '.'}',
                      );
                      _loadOverview(silent: true);
                    },
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 350), replyCtrl.dispose);
  }

  Widget _buildKitAssistanceSection(
    bool isDark,
    Color headingColor,
    Color subtleText,
  ) {
    final counts =
        Map<String, dynamic>.from(_overview?['counts'] as Map? ?? {});
    final pendingCount = ((counts['pendingKitAssistance'] ?? 0) as num).toInt();
    final requests = (_overview?['kitAssistanceRequests'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: pendingCount > 0
              ? Colors.teal.shade600.withAlpha(150)
              : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.teal.withAlpha(isDark ? 45 : 20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.inventory_rounded,
                    size: 20,
                    color: isDark ? Colors.tealAccent : Colors.teal.shade700,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Manila LGU / Barangay Go-Bag Kit Requests (${requests.length})',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: headingColor,
                        ),
                      ),
                      Text(
                        'RA 10121 Sec. 21 (5% LDRRMF) replenishment & Vital Care Kit coordination',
                        style: TextStyle(fontSize: 12, color: subtleText),
                      ),
                    ],
                  ),
                ),
                if (pendingCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade700,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '$pendingCount active',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            if (requests.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'No resident kit replenishment requests yet. Requests submitted from a resident\'s "What\'s Next?" Action Hub appear here in real time.',
                style: TextStyle(fontSize: 12.5, color: subtleText),
              ),
            ] else ...[
              const SizedBox(height: 10),
              ...requests.take(8).map((req) {
                final status = (req['status'] ?? 'pending').toString();
                final sCol = _kitReqStatusColor(status, isDark);
                final items = (req['requestedItems'] as List<dynamic>? ?? [])
                    .map((e) => e.toString())
                    .toList();
                final phone = (req['contactPhone'] ?? '').toString().trim();
                final tier = (req['budgetTier'] ?? 'budget').toString();
                final notes = (req['notes'] ?? '').toString().trim();
                final reply = (req['lguReply'] ?? '').toString().trim();
                final createdAt =
                    DateTime.tryParse((req['createdAt'] ?? '').toString());
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: sCol.withAlpha(110)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${req['householdName'] ?? 'Household'} (${req['requesterName'] ?? 'Resident'})',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: headingColor,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: sCol.withAlpha(isDark ? 45 : 22),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              _kitReqStatusLabel(status),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: sCol,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryAccent
                                  .withAlpha(isDark ? 40 : 18),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              tier == 'budget'
                                  ? 'Budget-Saver'
                                  : (tier == 'comprehensive'
                                      ? 'Comprehensive'
                                      : 'Standard'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.lightBlue.shade200
                                    : AppTheme.primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${req['barangay'] ?? ''} • ${req['district'] ?? 'City of Manila'}${phone.isNotEmpty ? ' • $phone' : ''}${createdAt != null ? ' • ${DateFormat('MMM d, h:mm a').format(createdAt.toLocal())}' : ''}',
                        style: TextStyle(fontSize: 12, color: subtleText),
                      ),
                      if (items.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Requested: ${items.join(', ')}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: headingColor,
                          ),
                        ),
                      ],
                      if (notes.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Note: $notes',
                          style: TextStyle(fontSize: 12, color: subtleText),
                        ),
                      ],
                      if (reply.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'LGU Reply: $reply',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: sCol,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.reply_rounded, size: 16),
                          label: Text(
                            status == 'pending'
                                ? 'Approve / Respond'
                                : 'Update Status',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: () => _showKitAssistanceRespondDialog(req),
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
    );
  }

  Widget _buildOverviewTab(bool isDark, Color headingColor, Color subtleText) {
    final counts =
        Map<String, dynamic>.from(_overview?['counts'] as Map? ?? {});
    final rawHouseholds = (_overview?['households'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final evalSummary =
        Map<String, dynamic>.from(_overview?['evaluationSummary'] as Map? ?? {});
    final means = Map<String, dynamic>.from(evalSummary['means'] as Map? ?? {});
    final needHelp = (counts['checkinsNeedingHelp'] ?? 0) as int;
    final activeAdvisories = (counts['activeAdvisories'] ?? 0) as int;

    // Filter + sort households (by household name, resident name, email, address, or invite code)
    final q = _householdQuery.trim().toLowerCase();
    final households = rawHouseholds.where((h) {
      if (q.isEmpty) return true;
      final name = (h['name'] ?? '').toString().toLowerCase();
      final code = (h['inviteCode'] ?? '').toString().toLowerCase();
      final address = (h['homeAddress'] ?? '').toString().toLowerCase();
      if (name.contains(q) || code.contains(q) || address.contains(q)) {
        return true;
      }
      final emails = (h['memberEmails'] as List<dynamic>? ?? [])
          .map((e) => e.toString().toLowerCase());
      if (emails.any((e) => e.contains(q))) return true;
      final accounts = (h['accounts'] as List<dynamic>? ?? []).whereType<Map>();
      if (accounts.any(
        (a) =>
            (a['fullName'] ?? '').toString().toLowerCase().contains(q) ||
            (a['email'] ?? '').toString().toLowerCase().contains(q) ||
            (a['phoneNumber'] ?? '').toString().toLowerCase().contains(q),
      )) {
        return true;
      }
      final contacts =
          (h['emergencyContacts'] as List<dynamic>? ?? []).whereType<Map>();
      if (contacts.any(
        (ct) => (ct['phoneNumber'] ?? '').toString().toLowerCase().contains(q),
      )) {
        return true;
      }
      final fam = (h['familyMembers'] as List<dynamic>? ?? []).whereType<Map>();
      return fam.any(
        (m) => (m['name'] ?? '').toString().toLowerCase().contains(q),
      );
    }).toList();

    households.sort((a, b) {
      if (_householdSort == 'LOWEST_READY') {
        final ra = ((a['readinessPct'] ?? 0) as num).toDouble();
        final rb = ((b['readinessPct'] ?? 0) as num).toDouble();
        return ra.compareTo(rb);
      }
      if (_householdSort == 'VULNERABLE') {
        return _vulnerabilityScore(b).compareTo(_vulnerabilityScore(a));
      }
      if (_householdSort == 'LARGEST') {
        final ma = ((a['memberCount'] ?? 1) as num).toInt();
        final mb = ((b['memberCount'] ?? 1) as num).toInt();
        return mb.compareTo(ma);
      }
      return (b['updatedAt'] ?? '')
          .toString()
          .compareTo((a['updatedAt'] ?? '').toString());
    });

    final avgReadinessPct = rawHouseholds.isEmpty
        ? 0.0
        : rawHouseholds
                .map((h) => ((h['readinessPct'] ?? 0) as num).toDouble())
                .reduce((a, b) => a + b) /
            rawHouseholds.length;

    final kpiCards = [
      _kpiCard(
        isDark: isDark,
        icon: Icons.groups_rounded,
        color: AppTheme.primaryAccent,
        label: 'Households',
        value: '${counts['households'] ?? 0}',
        sub: rawHouseholds.isNotEmpty
            ? 'Avg ${avgReadinessPct.toStringAsFixed(0)}% ready • ${counts['users'] ?? 0} user(s)'
            : '${counts['users'] ?? 0} registered user(s)',
        headingColor: headingColor,
        subtleText: subtleText,
        onTap: () {
          setState(() {
            _householdQuery = '';
            _householdSearchCtrl.clear();
          });
        },
      ),
      _kpiCard(
        isDark: isDark,
        icon: Icons.roofing_rounded,
        color: Colors.teal.shade700,
        label: 'Open Shelters',
        value: '${counts['openShelters'] ?? 0}/${counts['totalShelters'] ?? 0}',
        sub: 'Tap to manage centers',
        headingColor: headingColor,
        subtleText: subtleText,
        onTap: () => _tabController.animateTo(1),
      ),
      _kpiCard(
        isDark: isDark,
        icon: Icons.sos_rounded,
        color: needHelp > 0 ? AppTheme.dangerRed : AppTheme.safeGreen,
        label: 'Active SOS',
        value: '$needHelp',
        sub: '${counts['checkinsTotal'] ?? 0} total check-ins',
        headingColor: headingColor,
        subtleText: subtleText,
        onTap: () {
          setState(() => _checkinFilter = needHelp > 0 ? 'HELP' : 'ALL');
          _tabController.animateTo(2);
        },
      ),
      _kpiCard(
        isDark: isDark,
        icon: Icons.star_rate_rounded,
        color: AppTheme.warningAmber,
        label: 'Survey Rating',
        value: '${means['overallMean'] ?? 0} / 5',
        sub: '${counts['evaluationsTotal'] ?? 0} respondent(s)',
        headingColor: headingColor,
        subtleText: subtleText,
        onTap: () => _tabController.animateTo(4),
      ),
    ];

    final health = Map<String, dynamic>.from(
      _overview?['systemHealth'] as Map? ?? {},
    );
    final deviceOnline = isDeviceOnline();
    final dbOk =
        deviceOnline && _overview != null && health['databaseConnected'] == true;
    final dbMs = ((health['dbLatencyMs'] ?? 0) as num).round();
    final pgVer = (health['pgVersion'] ?? '').toString().trim();
    final rlsEnabled = ((health['rlsEnabledTables'] ?? 0) as num).round();
    final totalTables = ((health['totalTables'] ?? 0) as num).round();
    final rateLimitOk = health['rateLimitActive'] == true;
    final allRlsOk = totalTables > 0 && rlsEnabled >= totalTables;
    final pushSubs = ((health['pushSubscribersCount'] ?? 0) as num).round();
    final auditCount = ((health['auditLogCount'] ?? 0) as num).round();

    final dbLabel = !deviceOnline
        ? 'Offline Mode'
        : (dbOk
            ? 'PostgreSQL${pgVer.isNotEmpty ? ' $pgVer' : ''} OK${dbMs > 0 ? ' (${dbMs}ms)' : ''}'
            : 'DB Reconnecting');
    final rlsLabel = totalTables > 0
        ? 'RLS: $rlsEnabled/$totalTables tables${rateLimitOk ? ' • Rate Limit' : ''}'
        : (rateLimitOk ? 'Rate Limit Active' : 'Checking Security...');
    final pwaLabel = _pwaCacheActive
        ? 'PWA Offline${_pwaCacheVersion.isNotEmpty ? ' ($_pwaCacheVersion • $_pwaCachedAssets files)' : ' ($_pwaCachedAssets files)'}'
        : (_pwaCacheVersion.isNotEmpty
            ? 'SW Cached ($_pwaCacheVersion)'
            : 'SW Standby');

    final overallHealthy =
        dbOk && (totalTables == 0 || (allRlsOk && rateLimitOk));
    final statusDotColor = !deviceOnline
        ? AppTheme.warningAmber
        : (!dbOk
            ? AppTheme.dangerRed
            : (overallHealthy ? AppTheme.safeGreen : AppTheme.warningAmber));

    return RefreshIndicator(
      onRefresh: () => _loadOverview(),
      child: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            // Sleek 1-line System Status Bar with expandable Live Technical Diagnostics
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkCard : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () =>
                        setState(() => _showDiagnostics = !_showDiagnostics),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: statusDotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              '${!deviceOnline ? 'Offline (Cached)' : (dbOk ? 'System Online' : 'Reconnecting...')}'
                              '${deviceOnline && dbMs > 0 ? ' (${dbMs}ms)' : ''}'
                              ' • Push: $pushSubs'
                              ' • Audit: $auditCount',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: headingColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _showDiagnostics ? 'Hide' : 'Diagnostics',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.lightBlue.shade200
                                  : AppTheme.primaryNavy,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            _showDiagnostics
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: isDark
                                ? Colors.lightBlue.shade200
                                : AppTheme.primaryNavy,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showDiagnostics) ...[
                    Divider(
                      height: 1,
                      color:
                          isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _infoPill(
                            dbLabel,
                            dbOk ? AppTheme.safeGreen : AppTheme.dangerRed,
                            isDark,
                            icon: Icons.storage_rounded,
                          ),
                          _infoPill(
                            'Web Push: $pushSubs device(s)',
                            AppTheme.primaryAccent,
                            isDark,
                            icon: Icons.notifications_active_outlined,
                          ),
                          _infoPill(
                            rlsLabel,
                            (allRlsOk && rateLimitOk)
                                ? Colors.teal.shade700
                                : AppTheme.warningAmber,
                            isDark,
                            icon: Icons.verified_user_outlined,
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () => _tabController.animateTo(5),
                            child: _infoPill(
                              'Audit Log: $auditCount event(s)',
                              Colors.indigo.shade600,
                              isDark,
                              icon: Icons.history_edu_outlined,
                            ),
                          ),
                          _infoPill(
                            pwaLabel,
                            _pwaCacheActive
                                ? (isDark
                                    ? Colors.lightBlue.shade200
                                    : AppTheme.primaryNavy)
                                : AppTheme.mutedSlate,
                            isDark,
                            icon: _pwaCacheActive
                                ? Icons.offline_pin_outlined
                                : Icons.cloud_queue_rounded,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (needHelp > 0) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppTheme.dangerRed.withAlpha(42)
                      : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.dangerRed.withAlpha(170),
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.sos_rounded,
                      color: AppTheme.dangerRed,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$needHelp Household${needHelp == 1 ? '' : 's'} Requesting Assistance',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.dangerRed,
                            ),
                          ),
                          Text(
                            'Unacknowledged emergency check-ins need DRRM review.',
                            style: TextStyle(fontSize: 12.5, color: subtleText),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.dangerRed,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        setState(() => _checkinFilter = 'HELP');
                        _tabController.animateTo(2);
                      },
                      child: const Text('Respond'),
                    ),
                  ],
                ),
              ),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 760) {
                  return Row(
                    children: [
                      Expanded(child: kpiCards[0]),
                      const SizedBox(width: 12),
                      Expanded(child: kpiCards[1]),
                      const SizedBox(width: 12),
                      Expanded(child: kpiCards[2]),
                      const SizedBox(width: 12),
                      Expanded(child: kpiCards[3]),
                    ],
                  );
                }
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: kpiCards[0]),
                        const SizedBox(width: 10),
                        Expanded(child: kpiCards[1]),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: kpiCards[2]),
                        const SizedBox(width: 10),
                        Expanded(child: kpiCards[3]),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            // Quick DRRM Advisory Broadcast Shortcut Strip
            Card(
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: (activeAdvisories > 0
                            ? AppTheme.warningAmber
                            : AppTheme.primaryAccent)
                        .withAlpha(isDark ? 45 : 20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.campaign_rounded,
                    color: activeAdvisories > 0
                        ? AppTheme.warningAmber
                        : AppTheme.primaryAccent,
                  ),
                ),
                title: Text(
                  activeAdvisories > 0
                      ? '$activeAdvisories Active Official Advisory Broadcast${activeAdvisories == 1 ? '' : 's'}'
                      : 'Official DRRM Advisories',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: headingColor,
                  ),
                ),
                subtitle: Text(
                  activeAdvisories > 0
                      ? 'Visible right now on every City of Manila household dashboard.'
                      : 'Broadcast flood, typhoon, or shelter announcements to all families.',
                  style: TextStyle(fontSize: 12.5, color: subtleText),
                ),
                trailing: FilledButton.tonal(
                  onPressed: () => _tabController.animateTo(3),
                  child: Text(activeAdvisories > 0 ? 'Manage' : 'Post Alert'),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Manila LGU / Barangay Go-Bag Kit Assistance Requests (RA 10121 Sec. 21)
            _buildKitAssistanceSection(isDark, headingColor, subtleText),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Synced Households (${households.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: headingColor,
                      ),
                    ),
                    Text(
                      'Tap a card for triage details',
                      style: TextStyle(fontSize: 12, color: subtleText),
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text(
                    'Export SitRep .csv',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  onPressed: _exportHouseholdsCsv,
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _householdSearchCtrl,
              decoration: InputDecoration(
                hintText:
                    'Search household, resident, phone, email, address, or code...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _householdQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _householdSearchCtrl.clear();
                          setState(() => _householdQuery = '');
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) => setState(() => _householdQuery = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _sortChip('Lowest Ready', 'LOWEST_READY', headingColor),
                _sortChip('Vulnerable First', 'VULNERABLE', headingColor),
                _sortChip('Most Recent', 'RECENT', headingColor),
                _sortChip('Largest Family', 'LARGEST', headingColor),
              ],
            ),
            const SizedBox(height: 12),
            if (households.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    rawHouseholds.isEmpty
                        ? 'No households have signed in for cloud sync yet. As City of Manila families create accounts and sync their Go-Bag, their readiness progress will appear here.'
                        : 'No households match "$_householdQuery".',
                    style: TextStyle(fontSize: 13.5, color: subtleText),
                  ),
                ),
              )
            else
              ...households.map((h) {
                final readiness = ((h['readinessPct'] ?? 0) as num).toDouble();
                final barColor = readiness >= 80
                    ? AppTheme.safeGreen
                    : (readiness >= 50
                        ? AppTheme.warningAmber
                        : AppTheme.dangerRed);
                final profile =
                    Map<String, dynamic>.from(h['profile'] as Map? ?? {});
                final hasSeniors = ((profile['seniors'] ?? 0) as num) > 0;
                final hasInfants = ((profile['infants'] ?? 0) as num) > 0;
                final hasMed = profile['hasChronicMedicalNeeds'] == true;
                final accounts = (h['accounts'] as List<dynamic>? ?? [])
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList();
                final fallbackEmails = (h['memberEmails'] as List<dynamic>? ?? [])
                    .map((e) => e.toString().trim())
                    .where((e) => e.isNotEmpty)
                    .toList();
                final homeAddress = (h['homeAddress'] ?? '').toString().trim();
                final emergencyContacts =
                    (h['emergencyContacts'] as List<dynamic>? ?? [])
                        .whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList();
                String primaryPhone = '';
                for (final a in accounts) {
                  final p = (a['phoneNumber'] ?? '').toString().trim();
                  if (p.isNotEmpty) {
                    primaryPhone = p;
                    break;
                  }
                }
                if (primaryPhone.isEmpty && emergencyContacts.isNotEmpty) {
                  primaryPhone =
                      (emergencyContacts.first['phoneNumber'] ?? '')
                          .toString()
                          .trim();
                }
                final String userSummary;
                if (accounts.isNotEmpty) {
                  final first = accounts.first;
                  final firstName = (first['fullName'] ?? '').toString().trim();
                  final firstEmail = (first['email'] ?? '').toString().trim();
                  final primary = firstName.isNotEmpty && firstEmail.isNotEmpty
                      ? '$firstName ($firstEmail)'
                      : (firstName.isNotEmpty ? firstName : firstEmail);
                  userSummary = accounts.length > 1
                      ? '$primary +${accounts.length - 1} more'
                      : primary;
                } else if (fallbackEmails.isNotEmpty) {
                  userSummary = fallbackEmails.length > 1
                      ? '${fallbackEmails.first} +${fallbackEmails.length - 1} more'
                      : fallbackEmails.first;
                } else {
                  userSummary = '';
                }

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _showHouseholdDetailSheet(
                      h,
                      isDark,
                      headingColor,
                      subtleText,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  (h['name'] ?? 'Household').toString(),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: headingColor,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: barColor.withAlpha(isDark ? 45 : 22),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${readiness.toStringAsFixed(0)}% Ready',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: barColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 19,
                                color: subtleText,
                              ),
                            ],
                          ),
                          if (userSummary.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Icon(
                                  Icons.person_outline_rounded,
                                  size: 15,
                                  color: subtleText,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    userSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: headingColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (primaryPhone.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  Icons.phone_outlined,
                                  size: 15,
                                  color: isDark
                                      ? Colors.tealAccent
                                      : Colors.teal.shade700,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    primaryPhone,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.tealAccent
                                          : Colors.teal.shade800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (homeAddress.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  Icons.location_on_outlined,
                                  size: 15,
                                  color: subtleText,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    homeAddress,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: subtleText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            'Code: ${h['inviteCode'] ?? '-'} • Household size: ${h['memberCount'] ?? 2} • ${h['accountCount'] ?? 1} ${(h['accountCount'] ?? 1) == 1 ? 'account' : 'accounts'} • ${h['packedCount'] ?? 0}/${h['itemCount'] ?? 0} packed',
                            style: TextStyle(fontSize: 12.5, color: subtleText),
                          ),
                          if (hasMed || hasSeniors || hasInfants) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (hasMed)
                                  _infoPill(
                                    'Medical Needs',
                                    AppTheme.dangerRed,
                                    isDark,
                                  ),
                                if (hasSeniors)
                                  _infoPill(
                                    'Seniors (${profile['seniors']})',
                                    AppTheme.warningAmber,
                                    isDark,
                                  ),
                                if (hasInfants)
                                  _infoPill(
                                    'Infants (${profile['infants']})',
                                    AppTheme.dangerRed,
                                    isDark,
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: (readiness / 100).clamp(0.0, 1.0),
                              minHeight: 6,
                              backgroundColor: isDark
                                  ? AppTheme.darkElevated
                                  : AppTheme.lightBorder,
                              color: barColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _sortChip(String label, String key, Color headingColor) {
    final selected = _householdSort == key;
    return ChoiceChip(
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      selected: selected,
      selectedColor: AppTheme.primaryNavy,
      labelStyle: TextStyle(color: selected ? Colors.white : headingColor),
      onSelected: (_) => setState(() => _householdSort = key),
    );
  }

  Widget _buildSheltersTab(bool isDark, Color headingColor, Color subtleText) {
    final allShelters = (_overview?['shelters'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final districts = <String>['ALL', ...manilaDistrictFilters.keys];

    final q = _shelterQuery.trim().toLowerCase();
    final shelters = allShelters.where((s) {
      final isOpen = s['isOpen'] == true;
      if (_shelterStatusFilter == 'OPEN' && !isOpen) return false;
      if (_shelterStatusFilter == 'STANDBY' && isOpen) return false;
      final hay =
          '${s['name']} ${s['address']} ${s['city']} ${s['facilities']}'
              .toLowerCase();
      if (_shelterCityFilter != 'ALL') {
        final d = manilaDistrictFilters[_shelterCityFilter];
        if (d != null) {
          if (!d.keywords.any((kw) => hay.contains(kw))) return false;
        } else if ((s['city'] ?? '').toString().trim() != _shelterCityFilter) {
          return false;
        }
      }
      if (q.isEmpty) return true;
      return hay.contains(q);
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _loadOverview(),
      child: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'City of Manila Shelters (${shelters.length}/${allShelters.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: headingColor,
                      ),
                    ),
                    Text(
                      'Instant Open / Standby switches, full editing, and map pin placement.',
                      style: TextStyle(fontSize: 13, color: subtleText),
                    ),
                  ],
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                  label: const Text('Add Shelter'),
                  onPressed: () => _showShelterEditorDialog(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _shelterSearchCtrl,
              decoration: InputDecoration(
                hintText: 'Search shelter name, address, or facilities...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _shelterQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _shelterSearchCtrl.clear();
                          setState(() => _shelterQuery = '');
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) => setState(() => _shelterQuery = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  label: const Text('All Status'),
                  selected: _shelterStatusFilter == 'ALL',
                  selectedColor: AppTheme.primaryNavy,
                  labelStyle: TextStyle(
                    color: _shelterStatusFilter == 'ALL'
                        ? Colors.white
                        : headingColor,
                  ),
                  onSelected: (_) =>
                      setState(() => _shelterStatusFilter = 'ALL'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  label: const Text('Open'),
                  selected: _shelterStatusFilter == 'OPEN',
                  selectedColor: AppTheme.safeGreen,
                  labelStyle: TextStyle(
                    color: _shelterStatusFilter == 'OPEN'
                        ? Colors.white
                        : headingColor,
                  ),
                  onSelected: (_) =>
                      setState(() => _shelterStatusFilter = 'OPEN'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  label: const Text('Standby'),
                  selected: _shelterStatusFilter == 'STANDBY',
                  selectedColor: AppTheme.dangerRed,
                  labelStyle: TextStyle(
                    color: _shelterStatusFilter == 'STANDBY'
                        ? Colors.white
                        : headingColor,
                  ),
                  onSelected: (_) =>
                      setState(() => _shelterStatusFilter = 'STANDBY'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Builder(
              builder: (ctx) {
                final isWide = MediaQuery.sizeOf(ctx).width >= 900;
                final chipList = districts.map((district) {
                  final sel = _shelterCityFilter == district;
                  return ChoiceChip(
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    label: Text(district == 'ALL' ? 'All Manila' : district),
                    selected: sel,
                    selectedColor: Colors.teal.shade700,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      color: sel ? Colors.white : headingColor,
                      fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                    ),
                    onSelected: (_) =>
                        setState(() => _shelterCityFilter = district),
                  );
                }).toList();
                if (isWide) {
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: chipList,
                  );
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: chipList
                        .map(
                          (chip) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: chip,
                          ),
                        )
                        .toList(),
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            if (shelters.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No shelters match your filter.',
                    style: TextStyle(fontSize: 14, color: subtleText),
                  ),
                ),
              )
            else
              ...shelters.map((s) {
                final isOpen = s['isOpen'] == true;
                final isOfficial = s['isOfficial'] == true;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (isOfficial
                                                  ? AppTheme.primaryAccent
                                                  : AppTheme.warningAmber)
                                              .withAlpha(isDark ? 45 : 22),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isOfficial ? 'Official' : 'Community',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: isOfficial
                                                ? (isDark
                                                    ? Colors.lightBlue.shade200
                                                    : AppTheme.primaryAccent)
                                                : AppTheme.warningAmber,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        (s['city'] ?? '').toString(),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: subtleText,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    (s['name'] ?? '').toString(),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: headingColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (s['address'] ?? '').toString(),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: subtleText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Switch(
                                  value: isOpen,
                                  activeTrackColor: AppTheme.safeGreen,
                                  onChanged: (v) => _toggleShelterOpen(s, v),
                                ),
                                Text(
                                  isOpen ? 'OPEN' : 'STANDBY',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: isOpen
                                        ? AppTheme.safeGreen
                                        : AppTheme.dangerRed,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 18),
                        Builder(
                          builder: (_) {
                            final cap = ((s['capacityPeople'] ?? 0) as num).toInt();
                            final occ = ((s['currentOccupancy'] ?? 0) as num).toInt();
                            final ratio = cap > 0 ? (occ / cap).clamp(0.0, 1.0) : 0.0;
                            final pct = (ratio * 100).round();
                            final occColor = !isOpen
                                ? Colors.blueGrey.shade500
                                : (cap > 0 && occ >= cap
                                    ? AppTheme.dangerRed
                                    : (ratio >= 0.8
                                        ? Colors.deepOrange
                                        : (ratio >= 0.5
                                            ? AppTheme.warningAmber
                                            : AppTheme.safeGreen)));
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Occupancy: $occ / $cap ($pct%) • Hotline: ${s['contactNumber'] ?? '-'}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: subtleText,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: ratio,
                                    minHeight: 6,
                                    backgroundColor: isDark
                                        ? AppTheme.darkElevated
                                        : AppTheme.lightBorder,
                                    color: occColor,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: const Text(
                                        '-50',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      onPressed: occ <= 0
                                          ? null
                                          : () => _updateShelterOccupancy(
                                                s,
                                                (occ - 50).clamp(0, 100000),
                                              ),
                                    ),
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: const Text(
                                        '-10',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      onPressed: occ <= 0
                                          ? null
                                          : () => _updateShelterOccupancy(
                                                s,
                                                (occ - 10).clamp(0, 100000),
                                              ),
                                    ),
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      avatar: const Icon(
                                        Icons.edit_outlined,
                                        size: 14,
                                      ),
                                      label: Text(
                                        'Set ($occ)',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _showExactOccupancyDialog(s),
                                    ),
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: const Text(
                                        '+10',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      onPressed: () => _updateShelterOccupancy(
                                        s,
                                        occ + 10,
                                      ),
                                    ),
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: const Text(
                                        '+50',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      onPressed: () => _updateShelterOccupancy(
                                        s,
                                        occ + 50,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                              ],
                            );
                          },
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 36),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text(
                                'Edit Shelter',
                                style: TextStyle(fontSize: 12.5),
                              ),
                              onPressed: () =>
                                  _showShelterEditorDialog(existing: s),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 36),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                foregroundColor: AppTheme.dangerRed,
                                side: BorderSide(
                                  color: AppTheme.dangerRed.withAlpha(130),
                                ),
                              ),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                              ),
                              label: const Text(
                                'Remove',
                                style: TextStyle(fontSize: 12.5),
                              ),
                              onPressed: () => _confirmDeleteShelter(s),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  ({String name, double distKm, int occupancy, int capacity})?
      _findNearestOpenShelterForCoords(double lat, double lng) {
    final shelters = (_overview?['shelters'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .where((s) =>
            s['isOpen'] == true &&
            s['latitude'] != null &&
            s['longitude'] != null);
    Map? best;
    double bestDist = double.infinity;
    for (final s in shelters) {
      final d = LocationService.distanceInKm(
        lat,
        lng,
        (s['latitude'] as num).toDouble(),
        (s['longitude'] as num).toDouble(),
      );
      if (d < bestDist) {
        bestDist = d;
        best = s;
      }
    }
    if (best == null) return null;
    return (
      name: (best['name'] ?? 'Official Manila Shelter').toString(),
      distKm: bestDist,
      occupancy: ((best['currentOccupancy'] ?? 0) as num).toInt(),
      capacity: ((best['capacityPeople'] ?? 0) as num).toInt(),
    );
  }

  Map<String, dynamic>? _findHouseholdForCheckin(Map<String, dynamic> c) {
    final households = (_overview?['households'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final hid = (c['householdId'] ?? '').toString().trim();
    if (hid.isNotEmpty) {
      for (final h in households) {
        if ((h['id'] ?? '').toString().trim() == hid) return h;
      }
    }
    final email = (c['authorEmail'] ?? '').toString().trim().toLowerCase();
    if (email.isNotEmpty) {
      for (final h in households) {
        final emails = (h['memberEmails'] as List<dynamic>? ?? [])
            .map((e) => e.toString().trim().toLowerCase());
        if (emails.contains(email)) return h;
      }
    }
    final hName = (c['householdName'] ?? '').toString().trim().toLowerCase();
    if (hName.isNotEmpty) {
      for (final h in households) {
        if ((h['name'] ?? '').toString().trim().toLowerCase() == hName) {
          return h;
        }
      }
    }
    return null;
  }

  ({String label, bool isOverdue}) _formatCheckinElapsed(
    DateTime? ts, {
    required bool isUrgentPending,
  }) {
    if (ts == null) return (label: '', isOverdue: false);
    final diff = DateTime.now().difference(ts.toLocal());
    if (diff.isNegative || diff.inMinutes < 1) {
      return (label: 'Just now', isOverdue: false);
    }
    if (diff.inMinutes < 60) {
      final mins = diff.inMinutes;
      return (
        label: isUrgentPending && mins >= 15
            ? 'Waiting ${mins}m'
            : '${mins}m ago',
        isOverdue: isUrgentPending && mins >= 15,
      );
    }
    if (diff.inHours < 24) {
      final hrs = diff.inHours;
      return (
        label: isUrgentPending ? 'Waiting ${hrs}h' : '${hrs}h ago',
        isOverdue: isUrgentPending,
      );
    }
    final days = diff.inDays;
    return (
      label: isUrgentPending ? 'Waiting ${days}d' : '${days}d ago',
      isOverdue: isUrgentPending,
    );
  }

  String _buildDispatchSmsMessage(Map<String, dynamic> c) {
    final name = (c['authorName'] ?? 'Resident').toString().trim();
    final hasGps = c['latitude'] != null && c['longitude'] != null;
    final nearest = hasGps
        ? _findNearestOpenShelterForCoords(
            (c['latitude'] as num).toDouble(),
            (c['longitude'] as num).toDouble(),
          )
        : null;
    final shelterHint = nearest != null && nearest.distKm <= 30.0
        ? ' Nearest open Manila shelter: ${nearest.name} (${nearest.distKm.toStringAsFixed(1)} km).'
        : '';
    return 'MANILA DRRMO / LifeCheckpoint: Hi $name, we received your safety check-in. Rescue/assistance coordination is active.$shelterHint Please stay in a safe elevated area and keep your phone reachable. Hotline: (02) 8568-6909.';
  }

  Future<void> _showRescueUpdateDialog(Map<String, dynamic> c) async {
    final id = (c['id'] ?? '').toString();
    if (id.isEmpty) return;
    final authorName = (c['authorName'] ?? 'Resident').toString().trim();
    final hhName = (c['householdName'] ?? 'Household').toString().trim();
    final isAlreadyAck = c['acknowledgedAt'] != null;
    final hasGps = c['latitude'] != null && c['longitude'] != null;
    final nearest = hasGps
        ? _findNearestOpenShelterForCoords(
            (c['latitude'] as num).toDouble(),
            (c['longitude'] as num).toDouble(),
          )
        : null;
    final shelterText = (nearest != null && nearest.distKm <= 30.0)
        ? 'Please proceed safely to ${nearest.name} (${nearest.distKm.toStringAsFixed(1)} km away, currently OPEN). Manila DRRMO personnel are on site.'
        : 'Please proceed safely to the nearest open City of Manila evacuation shelter when safe to move.';

    final presets = <({String label, String text})>[
      (
        label: 'Rescue Team En Route',
        text:
            'Manila DRRMO rescue team is en route to your GPS location. Stay on an elevated floor and keep your phone reachable.',
      ),
      (
        label: 'Proceed to Nearest Shelter',
        text: shelterText,
      ),
      (
        label: 'Boat / Medical Dispatched',
        text:
            'Rescue boat / medical response unit has been dispatched to your area. Wave a flashlight or bright cloth when responders arrive.',
      ),
      (
        label: 'Calling Your Mobile Now',
        text:
            'Manila DRRMO dispatch is calling your mobile number now — please answer or reply via SMS. Hotline: (02) 8568-6909.',
      ),
      (
        label: 'Relief / Supplies Logged',
        text:
            'Your request for water, food, or medicine has been logged by Manila DRRMO for Barangay relief coordination.',
      ),
    ];

    final existingReply = (c['dispatchReply'] ?? '').toString().trim();
    final msgCtrl = TextEditingController(
      text: existingReply.isNotEmpty ? existingReply : presets.first.text,
    );
    int? selectedPreset = existingReply.isNotEmpty ? null : 0;
    bool alsoMarkAssisted = false;
    String? msgError;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(
                Icons.send_to_mobile_rounded,
                color: Colors.teal.shade700,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Send Live Rescue Update'),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'To: $authorName • $hhName',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Delivers a high-priority Web Push alert directly to this household\'s phones and displays a live Manila DRRMO banner inside their app.',
                    style: TextStyle(fontSize: 12, color: AppTheme.mutedSlate),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '1-Tap Dispatch Presets:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.teal.shade700,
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
                        selectedColor: Colors.teal.shade700,
                        label: Text(
                          presets[i].label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                isSel ? FontWeight.w700 : FontWeight.w500,
                            color: isSel ? Colors.white : null,
                          ),
                        ),
                        onSelected: (_) {
                          setDialogState(() {
                            selectedPreset = i;
                            msgCtrl.text = presets[i].text;
                            msgError = null;
                          });
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: msgCtrl,
                    maxLines: 3,
                    maxLength: 380,
                    onChanged: (_) {
                      if (selectedPreset != null || msgError != null) {
                        setDialogState(() {
                          selectedPreset = null;
                          msgError = null;
                        });
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Direct Rescue Message *',
                      hintText:
                          'Enter clear evacuation or rescue instructions...',
                      errorText: msgError,
                    ),
                  ),
                  if (!isAlreadyAck) ...[
                    const SizedBox(height: 4),
                    CheckboxListTile(
                      value: alsoMarkAssisted,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Also mark as Assisted (clears active SOS siren)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => alsoMarkAssisted = v ?? false),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.teal.shade700,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.send_rounded, size: 16),
              label: const Text('Send Update Now'),
              onPressed: () {
                if (msgCtrl.text.trim().isEmpty) {
                  setDialogState(
                    () => msgError = 'Please enter a rescue update message.',
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
            ),
          ],
        ),
      ),
    );

    final replyText = msgCtrl.text.trim();
    Future.delayed(const Duration(milliseconds: 350), msgCtrl.dispose);
    if (confirmed != true || replyText.isEmpty || !mounted) return;

    final auth = context.read<AuthProvider>();
    final res = await auth.acknowledgeCheckin(
      id: id,
      acknowledged: (!isAlreadyAck && alsoMarkAssisted) ? true : null,
      dispatchReply: replyText,
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok) {
      if (alsoMarkAssisted) {
        setState(() => _selectedTriageCheckinId = null);
      }
      final pushInfo = res.pushSent > 0
          ? 'Web Push delivered to ${res.pushSent} household device${res.pushSent == 1 ? '' : 's'}!'
          : 'Live in-app banner updated (0 background push devices subscribed).';
      _showSnack('Rescue update sent to $authorName — $pushInfo');
      await _loadOverview(silent: true);
    } else {
      _showSnack(res.error ?? 'Could not send rescue update.', isError: true);
    }
  }

  void _focusCheckinOnTriageMap(Map<String, dynamic> c) {
    if (c['latitude'] == null || c['longitude'] == null) return;
    final lat = (c['latitude'] as num).toDouble();
    final lng = (c['longitude'] as num).toDouble();
    final cid = (c['id'] ?? '').toString();
    final wasHidden = !_showTriageMap;
    setState(() {
      _showTriageMap = true;
      _selectedTriageShelterId = null;
      _selectedTriageCheckinId = cid;
    });
    if (_checkinsScrollCtrl.hasClients) {
      _checkinsScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
    void moveNow() {
      try {
        _triageMapController.move(LatLng(lat, lng), 14.8);
      } catch (_) {}
    }
    if (wasHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) => moveNow());
    } else {
      moveNow();
    }
  }

  Widget _buildCheckinsTab(bool isDark, Color headingColor, Color subtleText) {
    final allCheckins = (_overview?['recentCheckins'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final q = _checkinQuery.trim().toLowerCase();
    final filtered = allCheckins.where((c) {
      final st = (c['status'] ?? '').toString().toUpperCase();
      final isAck = c['acknowledgedAt'] != null;
      if (_checkinFilter == 'HELP') {
        if (!((st.contains('ASSIST') || st.contains('HELP')) && !isAck)) {
          return false;
        }
      } else if (_checkinFilter == 'EVAC') {
        if (!st.contains('EVAC')) return false;
      } else if (_checkinFilter == 'SAFE') {
        if (st != 'SAFE') return false;
      } else if (_checkinFilter == 'ASSISTED') {
        if (!isAck) return false;
      }
      if (q.isEmpty) return true;
      final hay =
          '${c['authorName']} ${c['authorEmail']} ${c['contactPhone']} ${c['householdName']} ${c['homeAddress']} ${c['note']}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();

    // Priority sort: unassisted Need Help pinned first, then Evacuating, Safe, Assisted
    int triagePriority(Map<String, dynamic> c) {
      final isAck = c['acknowledgedAt'] != null;
      if (isAck) return 3;
      final st = (c['status'] ?? '').toString().toUpperCase();
      if (st.contains('ASSIST') || st.contains('HELP')) return 0;
      if (st.contains('EVAC')) return 1;
      return 2;
    }

    filtered.sort((a, b) {
      final pa = triagePriority(a);
      final pb = triagePriority(b);
      if (pa != pb) return pa.compareTo(pb);
      return (b['timestamp'] ?? '')
          .toString()
          .compareTo((a['timestamp'] ?? '').toString());
    });

    final pendingHelpCount = allCheckins.where((c) {
      final st = (c['status'] ?? '').toString().toUpperCase();
      return c['acknowledgedAt'] == null &&
          (st.contains('ASSIST') || st.contains('HELP'));
    }).length;
    final assistedCount =
        allCheckins.where((c) => c['acknowledgedAt'] != null).length;

    return RefreshIndicator(
      onRefresh: () => _loadOverview(),
      child: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          controller: _checkinsScrollCtrl,
          physics: _isPanningTriageMap
              ? const NeverScrollableScrollPhysics()
              : const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Household SOS & Safety Check-Ins (${allCheckins.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: headingColor,
                      ),
                    ),
                    Text(
                      pendingHelpCount > 0
                          ? '$pendingHelpCount pending SOS alert${pendingHelpCount == 1 ? '' : 's'} needing DRRM dispatch'
                          : 'All incoming check-ins reviewed • ${_autoRefreshEnabled ? 'Live 5s sync' : 'Manual refresh'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: pendingHelpCount > 0
                            ? AppTheme.dangerRed
                            : subtleText,
                        fontWeight: pendingHelpCount > 0
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text(
                    'Export SOS .csv',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  onPressed: _exportCheckinsCsv,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildSosTriageMapCard(
              allCheckins,
              isDark,
              headingColor,
              subtleText,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _checkinSearchCtrl,
              decoration: InputDecoration(
                hintText: 'Search by family, resident name, email, address, or note...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _checkinQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _checkinSearchCtrl.clear();
                          setState(() => _checkinQuery = '');
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) => setState(() => _checkinQuery = v),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  showCheckmark: false,
                  label: Text('All (${allCheckins.length})'),
                  selected: _checkinFilter == 'ALL',
                  selectedColor: AppTheme.primaryNavy,
                  labelStyle: TextStyle(
                    color:
                        _checkinFilter == 'ALL' ? Colors.white : headingColor,
                  ),
                  onSelected: (_) => setState(() => _checkinFilter = 'ALL'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  label: Text('Need Help ($pendingHelpCount)'),
                  selected: _checkinFilter == 'HELP',
                  selectedColor: AppTheme.dangerRed,
                  labelStyle: TextStyle(
                    color:
                        _checkinFilter == 'HELP' ? Colors.white : headingColor,
                  ),
                  onSelected: (_) => setState(() => _checkinFilter = 'HELP'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  label: const Text('Evacuating'),
                  selected: _checkinFilter == 'EVAC',
                  selectedColor: AppTheme.warningAmber,
                  labelStyle: TextStyle(
                    color:
                        _checkinFilter == 'EVAC' ? Colors.white : headingColor,
                  ),
                  onSelected: (_) => setState(() => _checkinFilter = 'EVAC'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  label: const Text('Safe'),
                  selected: _checkinFilter == 'SAFE',
                  selectedColor: AppTheme.safeGreen,
                  labelStyle: TextStyle(
                    color:
                        _checkinFilter == 'SAFE' ? Colors.white : headingColor,
                  ),
                  onSelected: (_) => setState(() => _checkinFilter = 'SAFE'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  label: Text('Assisted ($assistedCount)'),
                  selected: _checkinFilter == 'ASSISTED',
                  selectedColor: Colors.teal.shade700,
                  labelStyle: TextStyle(
                    color: _checkinFilter == 'ASSISTED'
                        ? Colors.white
                        : headingColor,
                  ),
                  onSelected: (_) =>
                      setState(() => _checkinFilter = 'ASSISTED'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (filtered.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No household check-ins in this category yet.',
                    style: TextStyle(fontSize: 14, color: subtleText),
                  ),
                ),
              )
            else
              ...filtered.map((c) {
                final st = (c['status'] ?? 'SAFE').toString().toUpperCase();
                final isSafe = st == 'SAFE';
                final isHelp = st.contains('ASSIST') || st.contains('HELP');
                final isAck = c['acknowledgedAt'] != null;
                final ackBy = (c['acknowledgedBy'] ?? 'DRRM Admin').toString();
                final ackAt =
                    DateTime.tryParse((c['acknowledgedAt'] ?? '').toString());

                final badgeColor = isAck
                    ? Colors.teal.shade700
                    : (isSafe
                        ? AppTheme.safeGreen
                        : (isHelp ? AppTheme.dangerRed : AppTheme.warningAmber));
                final ts = DateTime.tryParse((c['timestamp'] ?? '').toString());
                final hasGps = c['latitude'] != null && c['longitude'] != null;
                final authorEmail = (c['authorEmail'] ?? '').toString().trim();
                final homeAddress = (c['homeAddress'] ?? '').toString().trim();
                final contactPhone =
                    (c['contactPhone'] ?? '').toString().trim();
                final dispatchReply =
                    (c['dispatchReply'] ?? '').toString().trim();
                final dispatchRepliedBy =
                    (c['dispatchRepliedBy'] ?? 'Manila DRRMO').toString().trim();
                final dispatchRepliedAt = DateTime.tryParse(
                  (c['dispatchRepliedAt'] ?? '').toString(),
                );
                final isUrgentPending = (isHelp || st.contains('EVAC')) && !isAck;
                final elapsed = _formatCheckinElapsed(
                  ts,
                  isUrgentPending: isHelp && !isAck,
                );
                final nearestShelter = (hasGps && !isSafe)
                    ? _findNearestOpenShelterForCoords(
                        (c['latitude'] as num).toDouble(),
                        (c['longitude'] as num).toDouble(),
                      )
                    : null;
                final householdRecord = _findHouseholdForCheckin(c);

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: (isHelp && !isAck)
                          ? AppTheme.dangerRed.withAlpha(170)
                          : (isDark
                              ? AppTheme.darkBorder
                              : AppTheme.lightBorder),
                      width: (isHelp && !isAck) ? 1.5 : 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: badgeColor.withAlpha(isDark ? 45 : 22),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                isAck
                                    ? Icons.verified_rounded
                                    : (isSafe
                                        ? Icons.check_circle_rounded
                                        : (isHelp
                                            ? Icons.sos_rounded
                                            : Icons.directions_run_rounded)),
                                color: badgeColor,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${c['authorName'] ?? 'Member'} • ${c['householdName'] ?? 'Household'}',
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: headingColor,
                                          ),
                                        ),
                                      ),
                                      if (elapsed.label.isNotEmpty) ...[
                                        Container(
                                          margin:
                                              const EdgeInsets.only(right: 6),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: (elapsed.isOverdue
                                                    ? AppTheme.dangerRed
                                                    : subtleText)
                                                .withAlpha(
                                              elapsed.isOverdue ? 28 : 18,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(7),
                                          ),
                                          child: Text(
                                            elapsed.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: elapsed.isOverdue
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              color: elapsed.isOverdue
                                                  ? AppTheme.dangerRed
                                                  : subtleText,
                                            ),
                                          ),
                                        ),
                                      ],
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: badgeColor
                                              .withAlpha(isDark ? 45 : 22),
                                          borderRadius:
                                              BorderRadius.circular(7),
                                        ),
                                        child: Text(
                                          isAck ? 'ASSISTED ✓' : st,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: badgeColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (authorEmail.isNotEmpty ||
                                      homeAddress.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (authorEmail.isNotEmpty) authorEmail,
                                        if (homeAddress.isNotEmpty) homeAddress,
                                      ].join(' • '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: subtleText,
                                      ),
                                    ),
                                  ],
                                  if ((c['note'] ?? '')
                                      .toString()
                                      .isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      (c['note'] ?? '').toString(),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: headingColor,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Text(
                                    '${ts != null ? DateFormat('MMM d, yyyy • h:mm a').format(ts.toLocal()) : ''}${hasGps ? ' • GPS: ${(c['latitude'] as num).toStringAsFixed(4)}, ${(c['longitude'] as num).toStringAsFixed(4)}' : ''}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: subtleText,
                                    ),
                                  ),
                                  if (nearestShelter != null) ...[
                                    const SizedBox(height: 5),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.roofing_rounded,
                                          size: 14,
                                          color: isDark
                                              ? Colors.tealAccent
                                              : Colors.teal.shade700,
                                        ),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            'Nearest Open Shelter: ${nearestShelter.name} (${nearestShelter.distKm.toStringAsFixed(1)} km${nearestShelter.capacity > 0 ? ' • ${nearestShelter.occupancy}/${nearestShelter.capacity}' : ''})',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: isDark
                                                  ? Colors.tealAccent
                                                  : Colors.teal.shade700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  if (dispatchReply.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.teal
                                            .withAlpha(isDark ? 42 : 16),
                                        borderRadius: BorderRadius.circular(9),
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
                                            'Latest Rescue Update • $dispatchRepliedBy${dispatchRepliedAt != null ? ' (${DateFormat('h:mm a').format(dispatchRepliedAt.toLocal())})' : ''}',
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
                                            dispatchReply,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: headingColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (isAck) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Acknowledged by $ackBy${ackAt != null ? ' at ${DateFormat('MMM d, h:mm a').format(ackAt.toLocal())}' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.teal.shade700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if ((c['householdId'] ?? '')
                                .toString()
                                .trim()
                                .isNotEmpty)
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.teal.shade700,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.wifi_calling_3_rounded,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Voice Call',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onPressed: () {
                                  VoiceCallDialog.startAdminCall(
                                    context,
                                    householdId: (c['householdId'] ?? '')
                                        .toString()
                                        .trim(),
                                    householdName:
                                        (c['householdName'] ?? 'Household')
                                            .toString(),
                                    contactPhone: contactPhone.isNotEmpty
                                        ? contactPhone
                                        : null,
                                    adminCode: _activeAdminCode.isNotEmpty
                                        ? _activeAdminCode
                                        : null,
                                  );
                                },
                              ),
                            if (contactPhone.isNotEmpty) ...[
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.call_rounded, size: 16),
                                label: Text(
                                  'Call ($contactPhone)',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () {
                                  final emergency =
                                      context.read<EmergencyProvider>();
                                  ActionFeedback.callWithFeedback(
                                    context,
                                    emergency,
                                    contactPhone,
                                    (c['householdName'] ?? 'Household')
                                        .toString(),
                                  );
                                },
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.sms_outlined, size: 16),
                                label: const Text(
                                  'SMS',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () {
                                  final emergency =
                                      context.read<EmergencyProvider>();
                                  ActionFeedback.smsWithFeedback(
                                    context,
                                    emergency,
                                    contactPhone,
                                    _buildDispatchSmsMessage(c),
                                  );
                                },
                              ),
                            ],
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.teal
                                    .withAlpha(isDark ? 55 : 24),
                                foregroundColor: isDark
                                    ? Colors.tealAccent
                                    : Colors.teal.shade800,
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.send_to_mobile_rounded,
                                size: 16,
                              ),
                              label: Text(
                                dispatchReply.isNotEmpty
                                    ? 'Update Reply'
                                    : 'Rescue Update',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _showRescueUpdateDialog(c),
                            ),
                            if (householdRecord != null)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.medical_information_outlined,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Family ICE',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () => _showHouseholdDetailSheet(
                                  householdRecord,
                                  isDark,
                                  headingColor,
                                  subtleText,
                                ),
                              ),
                            if (hasGps && isUrgentPending)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.my_location_rounded,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Focus Pin',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () => _focusCheckinOnTriageMap(c),
                              ),
                            if (hasGps)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.map_outlined, size: 16),
                                label: const Text(
                                  'Open Maps',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () {
                                  final emergency =
                                      context.read<EmergencyProvider>();
                                  ActionFeedback.openMapWithFeedback(
                                    context,
                                    emergency,
                                    (c['latitude'] as num).toDouble(),
                                    (c['longitude'] as num).toDouble(),
                                    '${c['householdName'] ?? 'Household'} (${c['authorName'] ?? 'Member'})',
                                  );
                                },
                              ),
                            if (!isAck)
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: isHelp
                                      ? AppTheme.safeGreen
                                      : AppTheme.primaryNavy,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.task_alt_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  isHelp ? 'Mark Assisted' : 'Acknowledge',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () =>
                                    _toggleCheckinAcknowledged(c, true),
                              )
                            else
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.undo_rounded, size: 16),
                                label: const Text(
                                  'Reopen',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                onPressed: () =>
                                    _toggleCheckinAcknowledged(c, false),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildSosTriageMapCard(
    List<Map<String, dynamic>> allCheckins,
    bool isDark,
    Color headingColor,
    Color subtleText,
  ) {
    final shelters = (_overview?['shelters'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((s) => s['latitude'] != null && s['longitude'] != null)
        .toList();

    final sosPins = allCheckins.where((c) {
      if (c['acknowledgedAt'] != null) return false;
      if (c['latitude'] == null || c['longitude'] == null) return false;
      final st = (c['status'] ?? '').toString().toUpperCase();
      return st.contains('ASSIST') || st.contains('HELP');
    }).toList();

    final evacPins = allCheckins.where((c) {
      if (c['acknowledgedAt'] != null) return false;
      if (c['latitude'] == null || c['longitude'] == null) return false;
      final st = (c['status'] ?? '').toString().toUpperCase();
      return st.contains('EVAC');
    }).toList();

    final openShelterCount =
        shelters.where((s) => s['isOpen'] == true).length;

    Map<String, dynamic>? selectedCheckin;
    if (_selectedTriageCheckinId != null) {
      for (final c in [...sosPins, ...evacPins]) {
        if ((c['id'] ?? '').toString() == _selectedTriageCheckinId) {
          selectedCheckin = c;
          break;
        }
      }
    }
    Map<String, dynamic>? selectedShelter;
    if (selectedCheckin == null && _selectedTriageShelterId != null) {
      for (final s in shelters) {
        if ((s['id'] ?? '').toString() == _selectedTriageShelterId) {
          selectedShelter = s;
          break;
        }
      }
    }

    const manilaCenter = LatLng(14.5900, 120.9820);
    final activeAlertPins = [...sosPins, ...evacPins];
    bool isWithinMetroManila(double lat, double lng) =>
        lat >= 14.35 && lat <= 14.85 && lng >= 120.80 && lng <= 121.20;
    LatLng initialFocus = manilaCenter;
    int offManilaAlertCount = 0;
    for (final c in activeAlertPins) {
      final lat = (c['latitude'] as num).toDouble();
      final lng = (c['longitude'] as num).toDouble();
      if (isWithinMetroManila(lat, lng)) {
        if (initialFocus == manilaCenter) {
          initialFocus = LatLng(lat, lng);
        }
      } else {
        offManilaAlertCount++;
      }
    }

    void zoomTriageMap(double delta) {
      try {
        final cam = _triageMapController.camera;
        _triageMapController.move(
          cam.center,
          (cam.zoom + delta).clamp(5.5, 18.0),
        );
      } catch (_) {}
    }

    void jumpToNextActivePin() {
      if (activeAlertPins.isEmpty) return;
      final idx = _triageAlertCursor % activeAlertPins.length;
      final target = activeAlertPins[idx];
      final lat = (target['latitude'] as num).toDouble();
      final lng = (target['longitude'] as num).toDouble();
      final cid = (target['id'] ?? '').toString();
      setState(() {
        _triageAlertCursor = (idx + 1) % activeAlertPins.length;
        _selectedTriageShelterId = null;
        _selectedTriageCheckinId = cid;
      });
      try {
        _triageMapController.move(LatLng(lat, lng), 14.5);
      } catch (_) {}
    }

    final markers = <Marker>[
      // Shelters underneath active SOS pins
      ...shelters.map((s) {
        final sid = (s['id'] ?? '').toString();
        final isOpen = s['isOpen'] == true;
        final isSel = sid == _selectedTriageShelterId && selectedCheckin == null;
        final pinColor =
            isOpen ? Colors.teal.shade700 : Colors.blueGrey.shade500;
        return Marker(
          point: LatLng(
            (s['latitude'] as num).toDouble(),
            (s['longitude'] as num).toDouble(),
          ),
          width: isSel ? 34 : 26,
          height: isSel ? 34 : 26,
          child: GestureDetector(
            onTap: () => setState(() {
              _selectedTriageCheckinId = null;
              _selectedTriageShelterId = sid;
            }),
            child: Container(
              decoration: BoxDecoration(
                color: pinColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white,
                  width: isSel ? 2.5 : 1.6,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(65),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Icon(
                Icons.roofing_rounded,
                size: isSel ? 17 : 13,
                color: Colors.white,
              ),
            ),
          ),
        );
      }),
      // Evacuating pins
      ...evacPins.map((c) {
        final cid = (c['id'] ?? '').toString();
        final isSel = cid == _selectedTriageCheckinId;
        return Marker(
          point: LatLng(
            (c['latitude'] as num).toDouble(),
            (c['longitude'] as num).toDouble(),
          ),
          width: isSel ? 40 : 32,
          height: isSel ? 40 : 32,
          child: GestureDetector(
            onTap: () => setState(() {
              _selectedTriageShelterId = null;
              _selectedTriageCheckinId = cid;
            }),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.warningAmber,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white,
                  width: isSel ? 3 : 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.warningAmber.withAlpha(110),
                    blurRadius: isSel ? 9 : 5,
                  ),
                ],
              ),
              child: Icon(
                Icons.directions_run_rounded,
                size: isSel ? 20 : 16,
                color: Colors.white,
              ),
            ),
          ),
        );
      }),
      // Top layer: Active SOS pins
      ...sosPins.map((c) {
        final cid = (c['id'] ?? '').toString();
        final isSel = cid == _selectedTriageCheckinId;
        return Marker(
          point: LatLng(
            (c['latitude'] as num).toDouble(),
            (c['longitude'] as num).toDouble(),
          ),
          width: isSel ? 44 : 36,
          height: isSel ? 44 : 36,
          child: GestureDetector(
            onTap: () => setState(() {
              _selectedTriageShelterId = null;
              _selectedTriageCheckinId = cid;
            }),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.dangerRed,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white,
                  width: isSel ? 3 : 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.dangerRed.withAlpha(140),
                    blurRadius: isSel ? 12 : 7,
                    spreadRadius: isSel ? 2 : 1,
                  ),
                ],
              ),
              child: Icon(
                Icons.sos_rounded,
                size: isSel ? 22 : 18,
                color: Colors.white,
              ),
            ),
          ),
        );
      }),
    ];

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _showTriageMap = !_showTriageMap),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: (sosPins.isNotEmpty
                              ? AppTheme.dangerRed
                              : Colors.teal.shade700)
                          .withAlpha(isDark ? 45 : 20),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.map_rounded,
                      size: 18,
                      color: sosPins.isNotEmpty
                          ? AppTheme.dangerRed
                          : (isDark
                              ? Colors.tealAccent
                              : Colors.teal.shade700),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Live Manila SOS & Shelter Triage Map',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: headingColor,
                          ),
                        ),
                        Text(
                          '${sosPins.length} SOS • ${evacPins.length} Evacuating • $openShelterCount Open Shelters (tap any pin)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: subtleText),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _showTriageMap ? 'Hide' : 'Show',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? Colors.lightBlue.shade200
                          : AppTheme.primaryNavy,
                    ),
                  ),
                  Icon(
                    _showTriageMap
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 19,
                    color: isDark
                        ? Colors.lightBlue.shade200
                        : AppTheme.primaryNavy,
                  ),
                ],
              ),
            ),
          ),
          if (_showTriageMap) ...[
            Divider(
              height: 1,
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            ),
            Listener(
              onPointerDown: (_) {
                if (!_isPanningTriageMap) {
                  setState(() => _isPanningTriageMap = true);
                }
              },
              onPointerUp: (_) {
                if (_isPanningTriageMap) {
                  setState(() => _isPanningTriageMap = false);
                }
              },
              onPointerCancel: (_) {
                if (_isPanningTriageMap) {
                  setState(() => _isPanningTriageMap = false);
                }
              },
              child: SizedBox(
                height: 250,
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _triageMapController,
                      options: MapOptions(
                        initialCenter: initialFocus,
                        initialZoom: 12.7,
                        minZoom: 5.5,
                        maxZoom: 18.0,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onTap: (_, __) {
                          if (_selectedTriageCheckinId != null ||
                              _selectedTriageShelterId != null) {
                            setState(() {
                              _selectedTriageCheckinId = null;
                              _selectedTriageShelterId = null;
                            });
                          }
                        },
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.lifecheckpoint.app',
                          tileBuilder: (context, tileWidget, tile) =>
                              ColorFiltered(
                            colorFilter: isDark
                                ? _adminDarkMapFilter
                                : _adminLightMapFilter,
                            child: tileWidget,
                          ),
                        ),
                        MarkerLayer(markers: markers),
                      ],
                    ),
                    // Top-left compact legend
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: (isDark ? AppTheme.darkCard : Colors.white)
                              .withAlpha(240),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.darkBorder
                                : AppTheme.lightBorder,
                          ),
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            _triageLegendItem(
                              AppTheme.dangerRed,
                              'SOS (${sosPins.length})',
                              headingColor,
                            ),
                            _triageLegendItem(
                              AppTheme.warningAmber,
                              'Evac (${evacPins.length})',
                              headingColor,
                            ),
                            _triageLegendItem(
                              Colors.teal.shade700,
                              'Open Shelter',
                              headingColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Bottom-left prompt if an active SOS/Evac pin is outside Metro Manila
                    if (offManilaAlertCount > 0)
                      Positioned(
                        bottom: 8,
                        left: 8,
                        child: Material(
                          color: (sosPins.isNotEmpty
                                  ? AppTheme.dangerRed
                                  : AppTheme.warningAmber)
                              .withAlpha(242),
                          elevation: 3,
                          borderRadius: BorderRadius.circular(99),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: jumpToNextActivePin,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.my_location_rounded,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '$offManilaAlertCount active ${sosPins.isNotEmpty ? 'SOS' : 'pin'}${offManilaAlertCount == 1 ? '' : 's'} outside Manila • Jump',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Top-right map zoom + recenter controls
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Column(
                        children: [
                          _triageMapBtn(
                            icon: Icons.add_rounded,
                            tooltip: 'Zoom in',
                            isDark: isDark,
                            onTap: () => zoomTriageMap(1.0),
                          ),
                          const SizedBox(height: 5),
                          _triageMapBtn(
                            icon: Icons.remove_rounded,
                            tooltip: 'Zoom out',
                            isDark: isDark,
                            onTap: () => zoomTriageMap(-1.0),
                          ),
                          const SizedBox(height: 5),
                          _triageMapBtn(
                            icon: Icons.location_city_rounded,
                            tooltip: 'Center City of Manila Shelters',
                            isDark: isDark,
                            onTap: () {
                              try {
                                _triageMapController.move(manilaCenter, 12.7);
                              } catch (_) {}
                            },
                          ),
                          if (activeAlertPins.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            _triageMapBtn(
                              icon: sosPins.isNotEmpty
                                  ? Icons.sos_rounded
                                  : Icons.my_location_rounded,
                              tooltip: activeAlertPins.length > 1
                                  ? 'Jump to Next Active SOS / Evac Pin (${activeAlertPins.length})'
                                  : 'Jump to Active SOS / Evac Pin',
                              isDark: isDark,
                              iconColor: sosPins.isNotEmpty
                                  ? AppTheme.dangerRed
                                  : AppTheme.warningAmber,
                              onTap: jumpToNextActivePin,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (selectedCheckin != null) ...[
              Divider(
                height: 1,
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
              Builder(
                builder: (_) {
                  final sc = selectedCheckin!;
                  final st = (sc['status'] ?? '').toString().toUpperCase();
                  final isHelp = st.contains('ASSIST') || st.contains('HELP');
                  final phone = (sc['contactPhone'] ?? '').toString().trim();
                  final scReply =
                      (sc['dispatchReply'] ?? '').toString().trim();
                  final addr = (sc['homeAddress'] ?? '').toString().trim();
                  final scHousehold = _findHouseholdForCheckin(sc);
                  final scNearest =
                      (sc['latitude'] != null && sc['longitude'] != null)
                          ? _findNearestOpenShelterForCoords(
                              (sc['latitude'] as num).toDouble(),
                              (sc['longitude'] as num).toDouble(),
                            )
                          : null;
                  return Container(
                    width: double.infinity,
                    color: (isHelp ? AppTheme.dangerRed : AppTheme.warningAmber)
                        .withAlpha(isDark ? 36 : 16),
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${sc['authorName'] ?? 'Resident'} • ${sc['householdName'] ?? 'Household'}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: headingColor,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close_rounded, size: 17),
                              onPressed: () => setState(
                                () => _selectedTriageCheckinId = null,
                              ),
                            ),
                          ],
                        ),
                        if (addr.isNotEmpty)
                          Text(
                            addr,
                            style: TextStyle(fontSize: 12, color: subtleText),
                          ),
                        if ((sc['note'] ?? '').toString().trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              (sc['note'] ?? '').toString(),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: headingColor,
                              ),
                            ),
                          ),
                        if (scNearest != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Nearest Open Shelter: ${scNearest.name} (${scNearest.distKm.toStringAsFixed(1)} km)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.tealAccent
                                    : Colors.teal.shade700,
                              ),
                            ),
                          ),
                        if (scReply.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Last Rescue Update: $scReply',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.tealAccent
                                    : Colors.teal.shade800,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if ((sc['householdId'] ?? '')
                                .toString()
                                .trim()
                                .isNotEmpty)
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.teal.shade700,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(0, 34),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.wifi_calling_3_rounded,
                                  size: 15,
                                ),
                                label: const Text(
                                  'Voice Call',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onPressed: () {
                                  VoiceCallDialog.startAdminCall(
                                    context,
                                    householdId: (sc['householdId'] ?? '')
                                        .toString()
                                        .trim(),
                                    householdName:
                                        (sc['householdName'] ?? 'Household')
                                            .toString(),
                                    contactPhone:
                                        phone.isNotEmpty ? phone : null,
                                    adminCode: _activeAdminCode.isNotEmpty
                                        ? _activeAdminCode
                                        : null,
                                  );
                                },
                              ),
                            if (phone.isNotEmpty) ...[
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 34),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.call_rounded, size: 15),
                                label: Text(
                                  'Call ($phone)',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onPressed: () => ActionFeedback.callWithFeedback(
                                  context,
                                  context.read<EmergencyProvider>(),
                                  phone,
                                  (sc['householdName'] ?? 'Household')
                                      .toString(),
                                ),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 34),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.sms_outlined, size: 15),
                                label: const Text(
                                  'SMS',
                                  style: TextStyle(fontSize: 12),
                                ),
                                onPressed: () => ActionFeedback.smsWithFeedback(
                                  context,
                                  context.read<EmergencyProvider>(),
                                  phone,
                                  _buildDispatchSmsMessage(sc),
                                ),
                              ),
                            ],
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.teal
                                    .withAlpha(isDark ? 55 : 24),
                                foregroundColor: isDark
                                    ? Colors.tealAccent
                                    : Colors.teal.shade800,
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.send_to_mobile_rounded,
                                size: 15,
                              ),
                              label: const Text(
                                'Rescue Update',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _showRescueUpdateDialog(sc),
                            ),
                            if (scHousehold != null)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 34),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.medical_information_outlined,
                                  size: 15,
                                ),
                                label: const Text(
                                  'Family ICE',
                                  style: TextStyle(fontSize: 12),
                                ),
                                onPressed: () => _showHouseholdDetailSheet(
                                  scHousehold,
                                  isDark,
                                  headingColor,
                                  subtleText,
                                ),
                              ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              icon: const Icon(Icons.map_outlined, size: 15),
                              label: const Text(
                                'Directions',
                                style: TextStyle(fontSize: 12),
                              ),
                              onPressed: () =>
                                  ActionFeedback.openMapWithFeedback(
                                context,
                                context.read<EmergencyProvider>(),
                                (sc['latitude'] as num).toDouble(),
                                (sc['longitude'] as num).toDouble(),
                                '${sc['householdName'] ?? 'Household'} (${sc['authorName'] ?? 'Resident'})',
                              ),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppTheme.safeGreen,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.task_alt_rounded,
                                size: 15,
                              ),
                              label: Text(
                                isHelp ? 'Mark Assisted' : 'Acknowledge',
                                style: const TextStyle(fontSize: 12),
                              ),
                              onPressed: () {
                                setState(() => _selectedTriageCheckinId = null);
                                _toggleCheckinAcknowledged(sc, true);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ] else if (selectedShelter != null) ...[
              Divider(
                height: 1,
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
              Builder(
                builder: (_) {
                  final sh = selectedShelter!;
                  final isOpen = sh['isOpen'] == true;
                  final occ = ((sh['currentOccupancy'] ?? 0) as num).toInt();
                  final cap = ((sh['capacityPeople'] ?? 0) as num).toInt();
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.roofing_rounded,
                          size: 18,
                          color: isOpen
                              ? Colors.teal.shade700
                              : Colors.blueGrey.shade500,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${sh['name']} (${isOpen ? 'OPEN' : 'STANDBY'})',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: headingColor,
                                ),
                              ),
                              Text(
                                'Occupancy: $occ / $cap • ${sh['address'] ?? 'City of Manila'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: subtleText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded, size: 17),
                          onPressed: () =>
                              setState(() => _selectedTriageShelterId = null),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ],
      ),
    );
  }

  static const ColorFilter _adminLightMapFilter = ColorFilter.matrix(<double>[
    0.6693, 0.3004, 0.0303, 0, 12,
    0.0893, 0.8804, 0.0303, 0, 12,
    0.0893, 0.3004, 0.6103, 0, 14,
    0,      0,      0,      1,  0,
  ]);

  static const ColorFilter _adminDarkMapFilter = ColorFilter.matrix(<double>[
    -0.381, -0.363, -0.036, 0, 225,
    -0.108, -0.636, -0.036, 0, 234,
    -0.108, -0.363, -0.310, 0, 249,
     0,      0,      0,     1,   0,
  ]);

  Widget _triageLegendItem(Color color, String label, Color textColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
      ],
    );
  }

  Widget _triageMapBtn({
    required IconData icon,
    required String tooltip,
    required bool isDark,
    required VoidCallback onTap,
    Color? iconColor,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: (isDark ? AppTheme.darkCard : Colors.white).withAlpha(242),
        elevation: 2,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              icon,
              size: 18,
              color: iconColor ?? (isDark ? Colors.white : AppTheme.primaryNavy),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdvisoriesTab(bool isDark, Color headingColor, Color subtleText) {
    final advisories = (_overview?['advisories'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final floodCorridors = (_overview?['floodCorridors'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return RefreshIndicator(
      onRefresh: () => _loadOverview(),
      child: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            Card(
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
                            color: AppTheme.primaryAccent
                                .withAlpha(isDark ? 45 : 20),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.campaign_rounded,
                            color: AppTheme.primaryAccent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Broadcast Official DRRM Advisory',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: headingColor,
                                ),
                              ),
                              Text(
                                'Active advisories appear immediately on every household Home & Alerts screen.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: subtleText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Quick Manila DRRMO Templates:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: subtleText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(
                            Icons.water_drop_outlined,
                            size: 15,
                            color: AppTheme.warningAmber,
                          ),
                          label: const Text(
                            'Flood Watch',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            setState(() {
                              _advisorySeverity = 'warning';
                              _advisoryTitleCtrl.text =
                                  'City of Manila Flood Watch — España, Taft & Paco';
                              _advisoryMsgCtrl.text =
                                  'Heavy rainfall detected over Manila. Monitor low-lying streets, prepare Go-Bags, and move to designated City of Manila evacuation centers if water rises. Manila DRRMO: (02) 8568-6909.';
                              _advisoryAreaCtrl.text = 'City of Manila';
                            });
                          },
                        ),
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(
                            Icons.thermostat_rounded,
                            size: 15,
                            color: AppTheme.dangerRed,
                          ),
                          label: const Text(
                            'Heat Index Danger',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            setState(() {
                              _advisorySeverity = 'warning';
                              _advisoryTitleCtrl.text =
                                  'PAGASA Danger Heat Index Advisory (42°C+)';
                              _advisoryMsgCtrl.text =
                                  'Dangerous heat index recorded in the City of Manila. Limit outdoor activity between 10 AM and 4 PM, hydrate frequently, and check on seniors and infants.';
                              _advisoryAreaCtrl.text = 'City of Manila';
                            });
                          },
                        ),
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            Icons.roofing_rounded,
                            size: 15,
                            color: Colors.teal.shade700,
                          ),
                          label: const Text(
                            'Shelters Open',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            setState(() {
                              _advisorySeverity = 'critical';
                              _advisoryTitleCtrl.text =
                                  'Manila Evacuation Shelters OPEN — Pre-Emptive Evacuation';
                              _advisoryMsgCtrl.text =
                                  'Official City of Manila evacuation centers (Rizal Memorial, Paco Arena, San Andres, Delpan, Baseco, Dapitan, Patricia) are OPEN. Proceed safely with your Go-Bag. Emergency: (02) 8568-6909 / 911.';
                              _advisoryAreaCtrl.text = 'City of Manila';
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          showCheckmark: false,
                          label: const Text('Info'),
                          selected: _advisorySeverity == 'info',
                          selectedColor: AppTheme.primaryAccent,
                          labelStyle: TextStyle(
                            color: _advisorySeverity == 'info'
                                ? Colors.white
                                : headingColor,
                          ),
                          onSelected: (_) =>
                              setState(() => _advisorySeverity = 'info'),
                        ),
                        ChoiceChip(
                          showCheckmark: false,
                          label: const Text('Warning'),
                          selected: _advisorySeverity == 'warning',
                          selectedColor: AppTheme.warningAmber,
                          labelStyle: TextStyle(
                            color: _advisorySeverity == 'warning'
                                ? Colors.white
                                : headingColor,
                          ),
                          onSelected: (_) =>
                              setState(() => _advisorySeverity = 'warning'),
                        ),
                        ChoiceChip(
                          showCheckmark: false,
                          label: const Text('Critical Alert'),
                          selected: _advisorySeverity == 'critical',
                          selectedColor: AppTheme.dangerRed,
                          labelStyle: TextStyle(
                            color: _advisorySeverity == 'critical'
                                ? Colors.white
                                : headingColor,
                          ),
                          onSelected: (_) =>
                              setState(() => _advisorySeverity = 'critical'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _advisoryTitleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Headline / Title *',
                        hintText:
                            'e.g. City of Manila Flood Watch — Evacuation Shelters OPEN',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _advisoryMsgCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Advisory Details & Instructions *',
                        hintText:
                            'Tell households what is happening and what action to take.',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _advisoryAreaCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Affected Area (City of Manila)',
                        hintText: 'City of Manila, Ermita / Malate, Paco, Tondo, Sampaloc',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        'City of Manila',
                        'Ermita & Malate',
                        'Paco & San Andres',
                        'Tondo & San Nicolas',
                        'Port Area / Baseco',
                        'Sampaloc',
                        'Sta. Ana & Pandacan',
                        'Quiapo / Sta. Cruz',
                        'Intramuros / Binondo',
                      ].map((preset) {
                        return ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            preset,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () =>
                              setState(() => _advisoryAreaCtrl.text = preset),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _advisorySeverity == 'critical'
                              ? AppTheme.dangerRed
                              : (_advisorySeverity == 'warning'
                                  ? AppTheme.warningAmber
                                  : AppTheme.primaryNavy),
                          foregroundColor: Colors.white,
                        ),
                        icon: _isPostingAdvisory
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 18),
                        label: Text(
                          _isPostingAdvisory
                              ? 'Publishing...'
                              : 'Publish Official Advisory',
                        ),
                        onPressed:
                            _isPostingAdvisory ? null : _publishAdvisory,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            // Live Manila Flood-Watch Corridors Manager
            if (floodCorridors.isNotEmpty) ...[
              Card(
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
                              color: Colors.teal.withAlpha(isDark ? 45 : 20),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.water_rounded,
                              color: isDark
                                  ? Colors.tealAccent
                                  : Colors.teal.shade700,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Manila Flood-Watch Corridors (Live Status)',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: headingColor,
                                  ),
                                ),
                                Text(
                                  'Tap a road passability level to update residents\' Weather & Alerts tab immediately.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: subtleText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      ...floodCorridors.map((fc) {
                        final curStatus =
                            (fc['status'] ?? 'passable').toString().toLowerCase();
                        final curNotes = (fc['notes'] ?? '').toString().trim();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${fc['corridor']} (${fc['district']})',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: headingColor,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.edit_note_rounded,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'Edit Note',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    onPressed: () =>
                                        _showEditFloodNoteDialog(fc),
                                  ),
                                ],
                              ),
                              if (curNotes.isNotEmpty) ...[
                                Text(
                                  curNotes,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontStyle: FontStyle.italic,
                                    color: subtleText,
                                  ),
                                ),
                                const SizedBox(height: 5),
                              ],
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  ('passable', 'Passable', AppTheme.safeGreen),
                                  ('gutter_deep', 'Gutter-Deep', AppTheme.warningAmber),
                                  ('knee_deep', 'Knee-Deep', Colors.deepOrange),
                                  ('impassable', 'Not Passable', AppTheme.dangerRed),
                                ].map((opt) {
                                  final selected = curStatus == opt.$1;
                                  return ChoiceChip(
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      opt.$2,
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    selected: selected,
                                    selectedColor: opt.$3,
                                    labelStyle: TextStyle(
                                      color:
                                          selected ? Colors.white : headingColor,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                    onSelected: selected
                                        ? null
                                        : (_) =>
                                            _updateFloodCorridor(fc, opt.$1),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
            ],
            Text(
              'Published Advisories (${advisories.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: headingColor,
              ),
            ),
            const SizedBox(height: 10),
            if (advisories.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No advisories published yet. Use the form above to broadcast official City of Manila DRRM updates to households.',
                    style: TextStyle(fontSize: 13.5, color: subtleText),
                  ),
                ),
              )
            else
              ...advisories.map((a) {
                final isActive = a['isActive'] == true;
                final sev = (a['severity'] ?? 'warning').toString();
                final sevColor = sev == 'critical'
                    ? AppTheme.dangerRed
                    : (sev == 'info'
                        ? AppTheme.primaryAccent
                        : AppTheme.warningAmber);
                final created =
                    DateTime.tryParse((a['createdAt'] ?? '').toString());

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: sevColor
                                              .withAlpha(isDark ? 45 : 22),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          sev.toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: sevColor,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${a['area'] ?? 'City of Manila'}${created != null ? ' • ${DateFormat('MMM d, h:mm a').format(created.toLocal())}' : ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: subtleText,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    (a['title'] ?? '').toString(),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: headingColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (a['message'] ?? '').toString(),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: subtleText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Switch(
                                  value: isActive,
                                  activeTrackColor: AppTheme.safeGreen,
                                  onChanged: (v) =>
                                      _toggleAdvisoryActive(a, v),
                                ),
                                Text(
                                  isActive ? 'LIVE' : 'RESOLVED',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: isActive
                                        ? AppTheme.safeGreen
                                        : subtleText,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Posted by ${a['authorName'] ?? 'DRRM Admin'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: subtleText),
                              ),
                            ),
                            const SizedBox(width: 4),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 16,
                              ),
                              label: const Text('Edit'),
                              onPressed: () => _showEditAdvisoryDialog(a),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: AppTheme.dangerRed,
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 17,
                              ),
                              label: const Text('Delete'),
                              onPressed: () => _deleteAdvisory(a),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Future<void> _copyAuditCsv() async {
    final auth = context.read<AuthProvider>();
    final res = await auth.exportAdminAuditLogsCsv(
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok && res.csv != null) {
      await Clipboard.setData(ClipboardData(text: res.csv!));
      _showSnack('Audit Trail CSV copied to clipboard!');
    } else {
      _showSnack(res.error ?? 'Could not export Audit CSV.', isError: true);
    }
  }

  Future<void> _downloadAuditCsv() async {
    final auth = context.read<AuthProvider>();
    final res = await auth.exportAdminAuditLogsCsv(
      adminCode: _activeAdminCode.isNotEmpty ? _activeAdminCode : null,
    );
    if (!mounted) return;
    if (res.ok && res.csv != null) {
      final ok = downloadTextFile(
        filename: 'lifecheckpoint_admin_audit_logs.csv',
        content: res.csv!,
      );
      if (ok) {
        _showSnack('Audit Trail CSV downloaded!');
      } else {
        await Clipboard.setData(ClipboardData(text: res.csv!));
        _showSnack('Audit Trail CSV copied to clipboard.');
      }
    } else {
      _showSnack(res.error ?? 'Could not export Audit CSV.', isError: true);
    }
  }

  String _roleDisplayLabel(String raw) {
    switch (raw.toLowerCase()) {
      case 'drrm':
        return 'DRRM / Responder';
      case 'it_expert':
        return 'IT / Expert Panel';
      case 'other':
        return 'Other';
      default:
        return 'Manila Resident';
    }
  }

  Color _auditActionColor(String action, {bool isDark = false}) {
    final up = action.toUpperCase();
    if (up.contains('DELETE') || up.contains('FAILED')) {
      return isDark ? Colors.red.shade300 : AppTheme.dangerRed;
    }
    if (up.contains('PUBLISH') || up.contains('CREATE')) {
      return isDark ? const Color(0xFF34D399) : AppTheme.safeGreen;
    }
    if (up.contains('FLOOD') || up.contains('REOPEN')) {
      return isDark ? Colors.amber.shade300 : AppTheme.warningAmber;
    }
    if (up.contains('EXPORT')) {
      return isDark ? Colors.tealAccent.shade200 : Colors.teal.shade700;
    }
    return isDark ? Colors.lightBlue.shade300 : AppTheme.primaryAccent;
  }

  Widget _buildAuditLogTab(bool isDark, Color headingColor, Color subtleText) {
    final allLogs = (_overview?['auditLogs'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final q = _auditQuery.trim().toLowerCase();
    final logs = allLogs.where((entry) {
      final tType = (entry['targetType'] ?? '').toString().toLowerCase();
      final action = (entry['action'] ?? '').toString().toLowerCase();
      if (_auditCategory == 'SHELTER' && tType != 'shelter') return false;
      if (_auditCategory == 'SOS' && tType != 'checkin') return false;
      if (_auditCategory == 'ADVISORY' && tType != 'advisory') return false;
      if (_auditCategory == 'FLOOD' && tType != 'flood_corridor') return false;
      if (_auditCategory == 'SECURITY' &&
          tType != 'security' &&
          !action.contains('failed')) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay =
          '${entry['actorName']} ${entry['actorEmail']} ${entry['action']} ${entry['targetType']} ${entry['summary']}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _loadOverview(),
      child: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Immutable DRRM Admin Audit Trail',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: headingColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tracks shelters, flood corridors, advisories, SOS actions, CSV exports, and security events (${logs.length}/${allLogs.length} shown).',
                          style: TextStyle(fontSize: 12.5, color: subtleText),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          label: const Text('Copy CSV'),
                          onPressed: _copyAuditCsv,
                        ),
                        FilledButton.icon(
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Export Audit .csv'),
                          onPressed: _downloadAuditCsv,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _auditSearchCtrl,
              decoration: InputDecoration(
                hintText: 'Search by admin name, email, action, or summary...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _auditQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _auditSearchCtrl.clear();
                          setState(() => _auditQuery = '');
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) => setState(() => _auditQuery = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ('ALL', 'All', AppTheme.primaryNavy),
                ('SHELTER', 'Shelters', Colors.teal.shade700),
                ('SOS', 'SOS', AppTheme.dangerRed),
                ('ADVISORY', 'Advisories', AppTheme.primaryAccent),
                ('FLOOD', 'Flood', AppTheme.warningAmber),
                ('SECURITY', 'Security', Colors.deepOrange),
              ].map((opt) {
                final isSel = _auditCategory == opt.$1;
                return ChoiceChip(
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                  selected: isSel,
                  selectedColor: opt.$3,
                  labelStyle: TextStyle(
                    color: isSel ? Colors.white : headingColor,
                    fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => setState(() => _auditCategory = opt.$1),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            if (logs.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    allLogs.isEmpty
                        ? 'No admin actions recorded yet. Shelter status, occupancy, flood corridor, advisory, and SOS check-in changes will appear here automatically.'
                        : 'No audit log entries match your current filter.',
                    style: TextStyle(fontSize: 14, color: subtleText),
                  ),
                ),
              )
            else
              ...logs.map((entry) {
                final action = (entry['action'] ?? 'ACTION').toString();
                final color = _auditActionColor(action, isDark: isDark);
                final actor = (entry['actorName'] ?? 'DRRM Admin').toString();
                final email = (entry['actorEmail'] ?? '').toString();
                final summary = (entry['summary'] ?? '').toString();
                final ts = DateTime.tryParse(
                  (entry['createdAt'] ?? '').toString(),
                )?.toLocal();
                final tsText = ts != null
                    ? DateFormat('MMM d, y • h:mm:ss a').format(ts)
                    : '';
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withAlpha(isDark ? 45 : 20),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  action.replaceAll('_', ' '),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: color,
                                  ),
                                ),
                              ),
                              Text(
                                tsText,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: subtleText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          summary,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: headingColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          email.isNotEmpty ? 'By $actor ($email)' : 'By $actor',
                          style: TextStyle(fontSize: 12, color: subtleText),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildSurveyTab(bool isDark, Color headingColor, Color subtleText) {
    final evalSummary =
        Map<String, dynamic>.from(_overview?['evaluationSummary'] as Map? ?? {});
    final means = Map<String, dynamic>.from(evalSummary['means'] as Map? ?? {});
    final sds = Map<String, dynamic>.from(
      evalSummary['standardDeviations'] as Map? ?? {},
    );
    final dists = Map<String, dynamic>.from(
      evalSummary['scoreDistributions'] as Map? ?? {},
    );
    final byRole = Map<String, dynamic>.from(
      evalSummary['byRole'] as Map? ?? {},
    );
    final recent = (evalSummary['recent'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final overallVal = ((means['overallMean'] ?? 0) as num).toDouble();
    final overallSd = ((sds['overall'] ?? 0) as num).toDouble();
    final overallInterp = _likertInterpretation(overallVal);

    return RefreshIndicator(
      onRefresh: () => _loadOverview(),
      child: ResponsiveContainer(
        maxWidth: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ISO/IEC 25010 Evaluation Results',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: headingColor,
                              ),
                            ),
                            Text(
                              'Total Respondents (n=${evalSummary['totalRespondents'] ?? 0}) • Avg Kit Readiness: ${means['averageReadinessPct'] ?? 0}%',
                              style: TextStyle(fontSize: 13, color: subtleText),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.copy_rounded, size: 17),
                              label: const Text('Copy CSV'),
                              onPressed: _copyCsv,
                            ),
                            FilledButton.icon(
                              icon:
                                  const Icon(Icons.download_rounded, size: 18),
                              label: const Text('Download .csv'),
                              onPressed: _downloadCsvFile,
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (byRole.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: byRole.entries
                            .map(
                              (e) => _infoPill(
                                '${_roleDisplayLabel(e.key)}: ${e.value}',
                                AppTheme.primaryAccent,
                                isDark,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const Divider(height: 22),
                    _scoreBar(
                      '1. Functionality',
                      means['functionality'],
                      isDark,
                      headingColor,
                      sd: sds['functionality'],
                      distribution: dists['functionality'],
                      subtleText: subtleText,
                    ),
                    _scoreBar(
                      '2. Usability',
                      means['usability'],
                      isDark,
                      headingColor,
                      sd: sds['usability'],
                      distribution: dists['usability'],
                      subtleText: subtleText,
                    ),
                    _scoreBar(
                      '3. Offline Reliability',
                      means['offlineReliability'],
                      isDark,
                      headingColor,
                      sd: sds['offlineReliability'],
                      distribution: dists['offlineReliability'],
                      subtleText: subtleText,
                    ),
                    _scoreBar(
                      '4. Preparedness Effectiveness',
                      means['effectiveness'],
                      isDark,
                      headingColor,
                      sd: sds['effectiveness'],
                      distribution: dists['effectiveness'],
                      subtleText: subtleText,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryNavy.withAlpha(isDark ? 70 : 14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Overall Weighted Mean ± SD',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: headingColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Verbal Interpretation: ${overallInterp.label}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: overallInterp.color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${overallVal.toStringAsFixed(2)} / 5.00',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? Colors.lightBlue.shade200
                                      : AppTheme.primaryNavy,
                                ),
                              ),
                              Text(
                                'SD = ${overallSd.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: subtleText,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '5-Point Likert Scale: 4.50–5.00 Highly Acceptable • 3.50–4.49 Acceptable • 2.50–3.49 Moderately Acceptable • 1.50–2.49 Fairly Acceptable • 1.00–1.49 Needs Improvement',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: subtleText,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Respondent Submissions (${recent.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: headingColor,
              ),
            ),
            const SizedBox(height: 10),
            if (recent.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No survey responses submitted yet.',
                    style: TextStyle(fontSize: 14, color: subtleText),
                  ),
                ),
              )
            else
              ...recent.map((r) {
                final mean = ((((r['functionalityScore'] ?? 0) as num) +
                            ((r['usabilityScore'] ?? 0) as num) +
                            ((r['reliabilityScore'] ?? 0) as num) +
                            ((r['effectivenessScore'] ?? 0) as num)) /
                        4.0)
                    .toStringAsFixed(2);
                final roleLabel = _roleDisplayLabel(
                  (r['respondentRole'] ?? 'resident').toString(),
                );
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${r['respondentLabel'] ?? 'Anonymous'} • $roleLabel (${r['platform'] ?? 'web'})',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: headingColor,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'F:${r['functionalityScore']} • U:${r['usabilityScore']} • R:${r['reliabilityScore']} • E:${r['effectivenessScore']} • Kit: ${r['readinessPercentage']}%',
                          style: TextStyle(fontSize: 12.5, color: subtleText),
                        ),
                        if ((r['comments'] ?? '').toString().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '"${r['comments']}"',
                              style: TextStyle(
                                fontSize: 13,
                                fontStyle: FontStyle.italic,
                                color: headingColor,
                              ),
                            ),
                          ),
                      ],
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.safeGreen.withAlpha(isDark ? 45 : 20),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$mean/5',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppTheme.safeGreen,
                        ),
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _scoreBar(
    String label,
    dynamic val,
    bool isDark,
    Color headingColor, {
    dynamic sd,
    dynamic distribution,
    Color? subtleText,
  }) {
    final score = ((val ?? 0) as num).toDouble();
    final sdVal = ((sd ?? 0) as num).toDouble();
    final interp = _likertInterpretation(score);
    final distList = distribution is List
        ? distribution.map((e) => (e as num).toInt()).toList()
        : null;
    final hasDist =
        distList != null && distList.length == 5 && distList.any((n) => n > 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: headingColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${score.toStringAsFixed(2)} ± ${sdVal.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: headingColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: interp.color.withAlpha(isDark ? 45 : 20),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              interp.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: interp.color,
              ),
            ),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (score / 5.0).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor:
                  isDark ? AppTheme.darkElevated : AppTheme.lightBorder,
              color: score > 0 ? interp.color : AppTheme.primaryAccent,
            ),
          ),
          if (hasDist) ...[
            const SizedBox(height: 3),
            Text(
              '5★:${distList[4]}  4★:${distList[3]}  3★:${distList[2]}  2★:${distList[1]}  1★:${distList[0]}',
              style: TextStyle(
                fontSize: 11,
                color: subtleText ?? AppTheme.mutedSlate,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiCard({
    required bool isDark,
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String sub,
    required Color headingColor,
    required Color subtleText,
    VoidCallback? onTap,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withAlpha(isDark ? 45 : 20),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.arrow_outward_rounded,
                      size: 16,
                      color: subtleText.withAlpha(160),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: headingColor,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: headingColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: subtleText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
