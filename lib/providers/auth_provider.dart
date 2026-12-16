import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../services/api_client.dart';
import '../services/offline_sync_queue.dart';
import '../utils/pwa_bridge.dart';

class AuthProvider extends ChangeNotifier {
  static const String _sessionKey = 'lifecheckpoint_auth_session_v1';
  static const String _apiUrlKey = 'lifecheckpoint_api_url_v1';
  static const String _adminSnapshotKey = 'lifecheckpoint_admin_snapshot_v1';

  final ApiClient _api = ApiClient();
  final OfflineSyncQueue _queue = OfflineSyncQueue();

  String? _token;
  String? _userId;
  String? _email;
  String? _fullName;
  String? _phoneNumber;
  String _role = 'household';
  String? _householdId;
  String? _householdName;
  String? _inviteCode;
  String _customServerUrl = '';

  bool _isSyncing = false;
  bool _syncAgainAfterCurrent = false;
  bool _sessionExpired = false;
  DateTime? _lastSyncedAt;
  String? _lastSyncError;

  Map<String, dynamic> Function()? _kitPayloadReader;
  Future<void> Function(
    List<Map<String, dynamic>> items,
    Map<String, dynamic>? profile,
    int? expiryAlertDays, {
    bool replaceLocal,
  })? _kitBundleApplier;
  Future<void> Function(
    Map<String, dynamic> plan, {
    bool forceReplace,
  })? _planApplier;
  Future<void> Function(List<Map<String, dynamic>> shelters)? _sheltersApplier;
  Future<void> Function(List<Map<String, dynamic>> checkins)? _checkinsApplier;
  Future<void> Function()? _onLoggedOut;

  AuthProvider() {
    _init();
  }

  bool get isAuthenticated => _token != null && _token!.isNotEmpty;
  bool get isAdmin => _role == 'admin';
  bool get hasCloudEndpoint => _api.hasEndpoint;
  String? get resolvedApiBaseUrl => ApiConfig.resolveBaseUrl(_customServerUrl);
  String get customServerUrl => _customServerUrl;

  String? get userId => _userId;
  String? get email => _email;
  String? get fullName => _fullName;
  String? get phoneNumber => _phoneNumber;
  String get role => _role;
  String? get householdId => _householdId;
  String? get householdName => _householdName;
  String? get inviteCode => _inviteCode;

  bool get isSyncing => _isSyncing;
  bool get sessionExpired => _sessionExpired;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastSyncError => _lastSyncError;
  int get pendingSyncCount => _queue.length;

  void attachSyncHandlers({
    required Map<String, dynamic> Function() kitPayloadReader,
    required Future<void> Function(
      List<Map<String, dynamic>> items,
      Map<String, dynamic>? profile,
      int? expiryAlertDays, {
      bool replaceLocal,
    }) kitBundleApplier,
    required Future<void> Function(
      Map<String, dynamic> plan, {
      bool forceReplace,
    }) planApplier,
    required Future<void> Function(List<Map<String, dynamic>> shelters)
        sheltersApplier,
    required Future<void> Function(List<Map<String, dynamic>> checkins)
        checkinsApplier,
    Future<void> Function()? onLoggedOut,
  }) {
    _kitPayloadReader = kitPayloadReader;
    _kitBundleApplier = kitBundleApplier;
    _planApplier = planApplier;
    _sheltersApplier = sheltersApplier;
    _checkinsApplier = checkinsApplier;
    _onLoggedOut = onLoggedOut;
  }

  Future<void> _init() async {
    await _queue.load();
    try {
      final prefs = await SharedPreferences.getInstance();
      _customServerUrl = prefs.getString(_apiUrlKey) ?? '';
      _api.runtimeBaseUrlOverride = _customServerUrl;

      final raw = prefs.getString(_sessionKey);
      if (raw != null && raw.isNotEmpty) {
        final map = json.decode(raw) as Map<String, dynamic>;
        _token = map['token'] as String?;
        _userId = map['userId'] as String?;
        _email = map['email'] as String?;
        _fullName = map['fullName'] as String?;
        _phoneNumber = map['phoneNumber'] as String?;
        _role = (map['role'] ?? 'household').toString();
        _householdId = map['householdId'] as String?;
        _householdName = map['householdName'] as String?;
        _inviteCode = map['inviteCode'] as String?;
        final syncedStr = map['lastSyncedAt'] as String?;
        if (syncedStr != null) _lastSyncedAt = DateTime.tryParse(syncedStr);
      }
    } catch (_) {}
    notifyListeners();

    if (isAuthenticated && !isAdmin && hasCloudEndpoint && isDeviceOnline()) {
      syncNow(pushLocalKitFirst: false);
    }
  }

  Future<void> setCustomServerUrl(String url) async {
    _customServerUrl = url.trim();
    _api.runtimeBaseUrlOverride = _customServerUrl;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_customServerUrl.isEmpty) {
        await prefs.remove(_apiUrlKey);
      } else {
        await prefs.setString(_apiUrlKey, _customServerUrl);
      }
    } catch (_) {}
  }

  Future<({bool ok, String? error})> register({
    required String email,
    required String password,
    required String fullName,
    String phoneNumber = '',
    String householdName = '',
    String inviteCode = '',
    String adminCode = '',
  }) async {
    final res = await _api.request(
      'POST',
      '/auth/register',
      body: {
        'email': email.trim(),
        'password': password,
        'fullName': fullName.trim(),
        if (phoneNumber.trim().isNotEmpty) 'phoneNumber': phoneNumber.trim(),
        if (householdName.trim().isNotEmpty) 'householdName': householdName.trim(),
        if (inviteCode.trim().isNotEmpty) 'inviteCode': inviteCode.trim().toUpperCase(),
        if (adminCode.trim().isNotEmpty) 'adminCode': adminCode.trim(),
      },
    );

    if (!res.ok || res.data == null) {
      return (ok: false, error: res.error ?? 'Registration failed.');
    }

    await _applyAuthPayload(res.data!);
    if (isAdmin) {
      await _clearAccountMutations();
      return (ok: true, error: null);
    }
    final joinedExisting = inviteCode.trim().isNotEmpty;
    if (joinedExisting) {
      await _clearAccountMutations();
    }
    await syncNow(
      pushLocalKitFirst: !joinedExisting,
      replaceLocalFromCloud: joinedExisting,
    );
    return (ok: true, error: null);
  }

  Future<void> _clearAccountMutations() async {
    final toRemove = _queue.items
        .where((m) => m.type != 'submit_evaluation')
        .map((m) => m.id)
        .toList();
    for (final id in toRemove) {
      await _queue.removeById(id);
    }
  }

  Future<({bool ok, String? error})> login({
    required String email,
    required String password,
  }) async {
    final res = await _api.request(
      'POST',
      '/auth/login',
      body: {
        'email': email.trim(),
        'password': password,
      },
    );

    if (!res.ok || res.data == null) {
      return (ok: false, error: res.error ?? 'Sign in failed.');
    }

    final incomingUser = res.data!['user'] as Map<String, dynamic>?;
    final nextUserId = incomingUser?['id']?.toString();
    final nextEmail = incomingUser?['email']?.toString().trim().toLowerCase();
    final isSameAccountReauth = (_userId != null &&
            nextUserId != null &&
            _userId == nextUserId) ||
        (_email != null &&
            nextEmail != null &&
            _email!.trim().toLowerCase() == nextEmail);
    final preserveOfflineQueue = isSameAccountReauth && _queue.length > 0;

    if (!preserveOfflineQueue) {
      await _clearAccountMutations();
    }
    await _applyAuthPayload(res.data!);
    if (!isAdmin) {
      await syncNow(
        pushLocalKitFirst: false,
        replaceLocalFromCloud: !preserveOfflineQueue,
      );
    }
    return (ok: true, error: null);
  }

  Future<({bool ok, String? error})> joinHousehold(String code) async {
    if (!isAuthenticated) {
      return (ok: false, error: 'Sign in first to join a family household.');
    }
    final res = await _api.request(
      'POST',
      '/households/join',
      token: _token,
      body: {'inviteCode': code.trim().toUpperCase()},
    );
    if (!res.ok || res.data == null) {
      return (ok: false, error: res.error ?? 'Unable to join household.');
    }

    _token = res.data!['token']?.toString() ?? _token;
    final hh = res.data!['household'] as Map<String, dynamic>?;
    if (hh != null) {
      _householdId = hh['id']?.toString();
      _householdName = hh['name']?.toString();
      _inviteCode = hh['inviteCode']?.toString();
    }
    await _clearAccountMutations();
    await _persistSession();
    await syncNow(pushLocalKitFirst: false, replaceLocalFromCloud: true);
    return (ok: true, error: null);
  }

  Future<void> logout() async {
    _token = null;
    _userId = null;
    _email = null;
    _fullName = null;
    _phoneNumber = null;
    _role = 'household';
    _householdId = null;
    _householdName = null;
    _inviteCode = null;
    _sessionExpired = false;
    _lastSyncError = null;
    await _clearAccountMutations();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionKey);
      await prefs.remove(_adminSnapshotKey);
    } catch (_) {}
    if (_onLoggedOut != null) {
      await _onLoggedOut!();
    }
    notifyListeners();
  }

  /// Permanently deletes the signed-in user's cloud account (RA 10173 Right to Erasure)
  /// and wipes local session state.
  Future<({bool ok, String? error, bool householdDeleted})>
      deleteCloudAccount() async {
    if (!isAuthenticated) {
      return (ok: false, error: 'Not signed in.', householdDeleted: false);
    }
    final res = await _api.request('DELETE', '/auth/me', token: _token);
    if (!res.ok) {
      return (
        ok: false,
        error: res.error ?? 'Failed to delete cloud account.',
        householdDeleted: false,
      );
    }
    final hhDeleted = res.data?['householdDeleted'] == true;
    await logout();
    return (ok: true, error: null, householdDeleted: hhDeleted);
  }

  Future<void> enqueueMutation(String type, Map<String, dynamic> payload) async {
    if (isAdmin && type != 'submit_evaluation') return;
    await _queue.enqueue(type, payload);
    if (!isDeviceOnline()) {
      _lastSyncError = 'Offline: ${_queue.length} update(s) queued';
      notifyListeners();
      return;
    }
    notifyListeners();
    if (hasCloudEndpoint && (isAuthenticated || type == 'submit_evaluation')) {
      syncNow(pushLocalKitFirst: false);
    }
  }

  Future<({bool ok, String? error})> syncNow({
    bool pushLocalKitFirst = true,
    bool replaceLocalFromCloud = false,
  }) async {
    if (_isSyncing) {
      _syncAgainAfterCurrent = true;
      return (ok: true, error: null);
    }
    if (isAdmin) return (ok: true, error: null);
    if (!hasCloudEndpoint) {
      return (ok: false, error: 'No cloud server URL configured.');
    }
    if (!isDeviceOnline()) {
      if (pushLocalKitFirst && isAuthenticated && _kitPayloadReader != null) {
        await _queue.enqueue('upsert_kit', _kitPayloadReader!());
      }
      _lastSyncError = _queue.length > 0
          ? 'Offline: ${_queue.length} update(s) queued'
          : 'Offline — saved locally; will sync automatically when online.';
      notifyListeners();
      return (ok: false, error: _lastSyncError);
    }

    _isSyncing = true;
    _lastSyncError = null;
    notifyListeners();

    try {
      if (pushLocalKitFirst && isAuthenticated && _kitPayloadReader != null) {
        final kitPayload = _kitPayloadReader!();
        await _queue.enqueue('upsert_kit', kitPayload);
      }

      final pending = List<SyncMutation>.from(_queue.items);
      for (final mutation in pending) {
        final handled = await _dispatchMutation(mutation);
        if (handled.sent) {
          await _queue.removeById(mutation.id);
        } else if (handled.authError) {
          _sessionExpired = true;
          _lastSyncError =
              'Session expired — sign in again to finish syncing ${_queue.length} queued update(s).';
          _isSyncing = false;
          notifyListeners();
          return (ok: false, error: _lastSyncError);
        } else if (handled.networkError) {
          _lastSyncError = 'Offline: ${_queue.length} update(s) queued';
          _isSyncing = false;
          notifyListeners();
          return (ok: false, error: _lastSyncError);
        }
      }

      if (isAuthenticated) {
        final bundleRes = await _api.request('GET', '/sync/bundle', token: _token);
        if (!bundleRes.ok || bundleRes.data == null) {
          if (bundleRes.statusCode == 401) {
            _sessionExpired = true;
            _lastSyncError =
                'Session expired — please sign in again to resume family sync.';
          } else {
            _lastSyncError =
                bundleRes.error ?? 'Failed syncing household bundle.';
          }
          _isSyncing = false;
          notifyListeners();
          return (ok: false, error: _lastSyncError);
        }

        _sessionExpired = false;
        await _applySyncBundle(
          bundleRes.data!,
          replaceLocal: replaceLocalFromCloud,
        );
        _lastSyncedAt = DateTime.now();
        await _persistSession();
      }

      _isSyncing = false;
      notifyListeners();
      if (_syncAgainAfterCurrent) {
        _syncAgainAfterCurrent = false;
        if (_queue.length > 0 && isDeviceOnline() && !_sessionExpired) {
          return syncNow(pushLocalKitFirst: false);
        }
      }
      return (ok: true, error: null);
    } catch (e) {
      _lastSyncError = e.toString();
      _isSyncing = false;
      _syncAgainAfterCurrent = false;
      notifyListeners();
      return (ok: false, error: _lastSyncError);
    }
  }

  Future<({bool sent, bool networkError, bool authError})> _dispatchMutation(
    SyncMutation m,
  ) async {
    if (m.type != 'submit_evaluation' && !isAuthenticated) {
      return (sent: false, networkError: false, authError: false);
    }

    late final ApiResponse res;
    switch (m.type) {
      case 'upsert_kit':
        res = await _api.request('PUT', '/kit', token: _token, body: m.payload);
        break;
      case 'delete_kit':
        final id = (m.payload['id'] ?? '').toString();
        res = await _api.request(
          'DELETE',
          '/kit/${Uri.encodeComponent(id)}',
          token: _token,
        );
        break;
      case 'save_plan':
        res = await _api.request('PUT', '/plan', token: _token, body: m.payload);
        break;
      case 'add_checkin':
        res = await _api.request('POST', '/checkins', token: _token, body: m.payload);
        break;
      case 'add_shelter':
        res = await _api.request('POST', '/shelters', token: _token, body: m.payload);
        break;
      case 'delete_shelter':
        final sid = (m.payload['id'] ?? '').toString();
        res = await _api.request(
          'DELETE',
          '/shelters/${Uri.encodeComponent(sid)}',
          token: _token,
        );
        break;
      case 'submit_evaluation':
        res = await _api.request(
          'POST',
          '/evaluations',
          token: _token,
          body: m.payload,
        );
        break;
      case 'request_kit_assistance':
        res = await _api.request(
          'POST',
          '/kit-assistance',
          token: _token,
          body: m.payload,
        );
        break;
      default:
        return (sent: true, networkError: false, authError: false);
    }

    if (res.ok) return (sent: true, networkError: false, authError: false);
    if (res.statusCode == 401) {
      // Preserve queued mutations safely until the user re-authenticates
      return (sent: false, networkError: false, authError: true);
    }
    if (res.statusCode == 429) {
      // Duplicate identical SOS within 15s was already received — drop safely;
      // preserve all other rate-limited mutations so they retry later.
      final msg = (res.error ?? '').toLowerCase();
      if (m.type == 'add_checkin' && msg.contains('already received')) {
        return (sent: true, networkError: false, authError: false);
      }
      return (sent: false, networkError: true, authError: false);
    }
    if (res.isNetworkError || res.statusCode >= 500) {
      return (sent: false, networkError: true, authError: false);
    }
    return (sent: true, networkError: false, authError: false);
  }

  Future<void> _applySyncBundle(
    Map<String, dynamic> bundle, {
    bool replaceLocal = false,
  }) async {
    final household = bundle['household'] as Map<String, dynamic>?;
    final rawItems = (bundle['kitItems'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final rawCheckins = (bundle['checkins'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final rawShelters = (bundle['shelters'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    if (household != null) {
      _householdName = household['name']?.toString() ?? _householdName;
      _inviteCode = household['inviteCode']?.toString() ?? _inviteCode;

      if (rawItems.isEmpty && _kitPayloadReader != null) {
        // First time syncing this empty cloud household: seed with local kit
        final localPayload = _kitPayloadReader!();
        await _api.request('PUT', '/kit', token: _token, body: localPayload);
      } else if (_kitBundleApplier != null) {
        final profile = household['profile'] is Map
            ? Map<String, dynamic>.from(household['profile'])
            : null;
        final alertDays = household['expiryAlertDays'] as int?;
        await _kitBundleApplier!(
          rawItems,
          profile,
          alertDays,
          replaceLocal: replaceLocal,
        );
      }

      if (household['plan'] is Map &&
          (household['plan'] as Map).isNotEmpty &&
          _planApplier != null) {
        await _planApplier!(
          Map<String, dynamic>.from(household['plan']),
          forceReplace: replaceLocal,
        );
      }
    }

    if (_sheltersApplier != null && rawShelters.isNotEmpty) {
      await _sheltersApplier!(rawShelters);
    }
    if (_checkinsApplier != null && rawCheckins.isNotEmpty) {
      await _checkinsApplier!(rawCheckins);
    }
  }

  Future<Map<String, dynamic>?> fetchTelemetryProxy(
    double lat,
    double lng,
  ) async {
    if (!hasCloudEndpoint || !isDeviceOnline()) return null;
    final res = await _api.request(
      'GET',
      '/telemetry',
      queryParameters: {
        'lat': lat.toStringAsFixed(4),
        'lng': lng.toStringAsFixed(4),
      },
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<({bool ok, bool queuedOffline, String? error})> submitEvaluation({
    required String respondentLabel,
    String respondentRole = 'resident',
    required int functionalityScore,
    required int usabilityScore,
    required int reliabilityScore,
    required int effectivenessScore,
    required double readinessPercentage,
    required double rawCompletionPercentage,
    String comments = '',
  }) async {
    final payload = <String, dynamic>{
      'respondentLabel': respondentLabel.trim().isEmpty
          ? (_fullName ?? 'Anonymous Household')
          : respondentLabel.trim(),
      'respondentRole': respondentRole,
      'platform': ApiConfig.platformLabel,
      'functionalityScore': functionalityScore,
      'usabilityScore': usabilityScore,
      'reliabilityScore': reliabilityScore,
      'effectivenessScore': effectivenessScore,
      'readinessPercentage': readinessPercentage,
      'rawCompletionPercentage': rawCompletionPercentage,
      'comments': comments.trim(),
    };

    if (!hasCloudEndpoint) {
      await _queue.enqueue('submit_evaluation', payload);
      notifyListeners();
      return (ok: true, queuedOffline: true, error: null);
    }

    final res = await _api.request(
      'POST',
      '/evaluations',
      token: _token,
      body: payload,
    );
    if (res.ok) {
      return (ok: true, queuedOffline: false, error: null);
    }

    if (res.isNetworkError || res.statusCode >= 500) {
      await _queue.enqueue('submit_evaluation', payload);
      notifyListeners();
      return (ok: true, queuedOffline: true, error: null);
    }

    return (ok: false, queuedOffline: false, error: res.error);
  }

  Future<({bool ok, Map<String, dynamic>? summary, String? error})>
      fetchEvaluationSummary({String? adminCode}) async {
    final res = await _api.request(
      'GET',
      '/evaluations/summary',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.data != null) {
      return (ok: true, summary: res.data, error: null);
    }
    return (ok: false, summary: null, error: res.error);
  }

  Future<({bool ok, String? csv, String? error})> exportEvaluationsCsv({
    String? adminCode,
  }) async {
    final res = await _api.request(
      'GET',
      '/evaluations/export',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.rawText != null) {
      return (ok: true, csv: res.rawText, error: null);
    }
    return (ok: false, csv: null, error: res.error);
  }

  Future<({bool ok, String? csv, String? error})> exportAdminAuditLogsCsv({
    String? adminCode,
  }) async {
    final res = await _api.request(
      'GET',
      '/admin/audit-logs/export',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.rawText != null) {
      return (ok: true, csv: res.rawText, error: null);
    }
    return (ok: false, csv: null, error: res.error);
  }

  Future<({bool ok, String? csv, String? error})> exportAdminHouseholdsCsv({
    String? adminCode,
  }) async {
    final res = await _api.request(
      'GET',
      '/admin/households/export',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.rawText != null) {
      return (ok: true, csv: res.rawText, error: null);
    }
    return (ok: false, csv: null, error: res.error);
  }

  Future<({bool ok, String? csv, String? error})> exportAdminCheckinsCsv({
    String? adminCode,
  }) async {
    final res = await _api.request(
      'GET',
      '/admin/checkins/export',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.rawText != null) {
      return (ok: true, csv: res.rawText, error: null);
    }
    return (ok: false, csv: null, error: res.error);
  }

  Future<({bool ok, String? jsonText, String? error})>
      exportHouseholdDataJson() async {
    if (!isAuthenticated || !hasCloudEndpoint) {
      return (ok: false, jsonText: null, error: 'Offline or not signed in.');
    }
    final res = await _api.request(
      'GET',
      '/households/export',
      token: _token,
    );
    if (res.ok && res.rawText != null) {
      return (ok: true, jsonText: res.rawText, error: null);
    }
    return (ok: false, jsonText: null, error: res.error);
  }

  Future<({bool ok, Map<String, dynamic>? data, String? error})>
      fetchAdminOverview({String? adminCode}) async {
    final res = await _api.request(
      'GET',
      '/admin/overview',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.data != null) {
      return (ok: true, data: res.data, error: null);
    }
    return (ok: false, data: null, error: res.error ?? 'Admin access denied.');
  }

  Future<({bool ok, Map<String, dynamic>? shelter, String? error})>
      createOfficialShelter({
    required Map<String, dynamic> shelter,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'POST',
      '/admin/shelters',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: shelter,
    );
    if (res.ok && res.data?['shelter'] is Map) {
      return (
        ok: true,
        shelter: Map<String, dynamic>.from(res.data!['shelter']),
        error: null,
      );
    }
    return (
      ok: false,
      shelter: null,
      error: res.error ?? 'Could not add shelter.',
    );
  }

  Future<({bool ok, Map<String, dynamic>? shelter, String? error})>
      updateOfficialShelter({
    required String id,
    bool? isOpen,
    int? capacityPeople,
    int? currentOccupancy,
    String? name,
    String? address,
    String? city,
    double? latitude,
    double? longitude,
    String? contactPerson,
    String? contactNumber,
    String? facilities,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'PATCH',
      '/shelters/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        if (isOpen != null) 'isOpen': isOpen,
        if (capacityPeople != null) 'capacityPeople': capacityPeople,
        if (currentOccupancy != null) 'currentOccupancy': currentOccupancy,
        if (name != null) 'name': name,
        if (address != null) 'address': address,
        if (city != null) 'city': city,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        if (contactPerson != null) 'contactPerson': contactPerson,
        if (contactNumber != null) 'contactNumber': contactNumber,
        if (facilities != null) 'facilities': facilities,
      },
    );
    if (res.ok && res.data?['shelter'] is Map) {
      return (
        ok: true,
        shelter: Map<String, dynamic>.from(res.data!['shelter']),
        error: null,
      );
    }
    return (
      ok: false,
      shelter: null,
      error: res.error ?? 'Could not update shelter.',
    );
  }

  Future<({bool ok, Map<String, dynamic>? checkin, int pushSent, String? error})>
      acknowledgeCheckin({
    required String id,
    bool? acknowledged,
    String? dispatchReply,
    String? adminCode,
  }) async {
    final cleanReply = dispatchReply?.trim() ?? '';
    final res = await _api.request(
      'PATCH',
      '/admin/checkins/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        if (acknowledged != null) 'acknowledged': acknowledged,
        if (cleanReply.isNotEmpty) 'dispatchReply': cleanReply,
      },
    );
    if (res.ok && res.data?['checkin'] is Map) {
      return (
        ok: true,
        checkin: Map<String, dynamic>.from(res.data!['checkin']),
        pushSent: ((res.data?['pushSent'] ?? 0) as num).toInt(),
        error: null,
      );
    }
    return (
      ok: false,
      checkin: null,
      pushSent: 0,
      error: res.error ?? 'Could not update check-in status.',
    );
  }

  Future<List<Map<String, dynamic>>?> fetchHouseholdCheckins() async {
    if (!isAuthenticated || isAdmin || !hasCloudEndpoint || !isDeviceOnline()) {
      return null;
    }
    final res = await _api.request('GET', '/checkins', token: _token);
    if (res.ok && res.data?['checkins'] is List) {
      return (res.data!['checkins'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return null;
  }

  Future<List<Map<String, dynamic>>?> fetchPublicAdvisories() async {
    if (!hasCloudEndpoint || !isDeviceOnline()) return null;
    final res = await _api.request('GET', '/advisories');
    if (res.ok && res.data?['advisories'] is List) {
      return (res.data!['advisories'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> fetchPublicShelters() async {
    if (!hasCloudEndpoint || !isDeviceOnline()) return [];
    final res = await _api.request('GET', '/shelters', token: _token);
    if (res.ok && res.data?['shelters'] is List) {
      return (res.data!['shelters'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  Future<List<Map<String, dynamic>>> fetchFloodCorridors() async {
    if (!hasCloudEndpoint || !isDeviceOnline()) return [];
    final res = await _api.request('GET', '/flood-status');
    if (res.ok && res.data?['corridors'] is List) {
      return (res.data!['corridors'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  Future<({bool ok, Map<String, dynamic>? corridor, String? error})>
      updateFloodCorridor({
    required String id,
    required String status,
    String? notes,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'PATCH',
      '/admin/flood-status/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        'status': status,
        if (notes != null) 'notes': notes.trim(),
      },
    );
    if (res.ok && res.data?['corridor'] is Map) {
      return (
        ok: true,
        corridor: Map<String, dynamic>.from(res.data!['corridor']),
        error: null,
      );
    }
    return (
      ok: false,
      corridor: null,
      error: res.error ?? 'Could not update flood corridor status.',
    );
  }

  Future<({bool ok, List<Map<String, dynamic>> members, String? error})>
      fetchHouseholdMembers() async {
    if (!isAuthenticated) {
      return (ok: false, members: <Map<String, dynamic>>[], error: 'Not signed in.');
    }
    final res = await _api.request('GET', '/households/members', token: _token);
    if (res.ok && res.data?['members'] is List) {
      final list = (res.data!['members'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final hh = res.data?['household'];
      if (hh is Map && hh['inviteCode'] != null) {
        _inviteCode = hh['inviteCode'].toString();
        await _persistSession();
        notifyListeners();
      }
      return (ok: true, members: list, error: null);
    }
    return (
      ok: false,
      members: <Map<String, dynamic>>[],
      error: res.error ?? 'Could not load household members.',
    );
  }

  Future<({bool ok, String? inviteCode, String? error})>
      regenerateInviteCode() async {
    if (!isAuthenticated) {
      return (ok: false, inviteCode: null, error: 'Sign in first.');
    }
    final res = await _api.request(
      'POST',
      '/households/invite-code/regenerate',
      token: _token,
    );
    if (res.ok && res.data?['inviteCode'] != null) {
      final nextCode = res.data!['inviteCode'].toString();
      _inviteCode = nextCode;
      await _persistSession();
      notifyListeners();
      return (ok: true, inviteCode: nextCode, error: null);
    }
    return (
      ok: false,
      inviteCode: null,
      error: res.error ?? 'Could not rotate invite code.',
    );
  }

  Future<({bool ok, String? error})> leaveHousehold() async {
    if (!isAuthenticated) {
      return (ok: false, error: 'Sign in first.');
    }
    final res = await _api.request(
      'POST',
      '/households/leave',
      token: _token,
    );
    if (!res.ok || res.data == null) {
      return (ok: false, error: res.error ?? 'Could not leave household.');
    }
    _token = res.data!['token']?.toString() ?? _token;
    final hh = res.data!['household'] as Map<String, dynamic>?;
    if (hh != null) {
      _householdId = hh['id']?.toString();
      _householdName = hh['name']?.toString();
      _inviteCode = hh['inviteCode']?.toString();
    }
    await _clearAccountMutations();
    await _persistSession();
    await syncNow(pushLocalKitFirst: true, replaceLocalFromCloud: false);
    return (ok: true, error: null);
  }

  Future<({bool ok, Map<String, dynamic>? advisory, int pushSent, String? error})>
      createAdvisory({
    required String title,
    required String message,
    required String severity,
    required String area,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'POST',
      '/admin/advisories',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        'title': title.trim(),
        'message': message.trim(),
        'severity': severity,
        'area': area.trim().isEmpty ? 'City of Manila' : area.trim(),
      },
    );
    if (res.ok && res.data?['advisory'] is Map) {
      return (
        ok: true,
        advisory: Map<String, dynamic>.from(res.data!['advisory']),
        pushSent: ((res.data?['pushSent'] ?? 0) as num).toInt(),
        error: null,
      );
    }
    return (
      ok: false,
      advisory: null,
      pushSent: 0,
      error: res.error ?? 'Could not publish advisory.',
    );
  }

  Future<({bool ok, Map<String, dynamic>? advisory, String? error})>
      updateAdvisory({
    required String id,
    bool? isActive,
    String? title,
    String? message,
    String? severity,
    String? area,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'PATCH',
      '/admin/advisories/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        if (isActive != null) 'isActive': isActive,
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        if (message != null && message.trim().isNotEmpty)
          'message': message.trim(),
        if (severity != null && severity.trim().isNotEmpty)
          'severity': severity.trim(),
        if (area != null && area.trim().isNotEmpty) 'area': area.trim(),
      },
    );
    if (res.ok && res.data?['advisory'] is Map) {
      return (
        ok: true,
        advisory: Map<String, dynamic>.from(res.data!['advisory']),
        error: null,
      );
    }
    return (
      ok: false,
      advisory: null,
      error: res.error ?? 'Could not update advisory.',
    );
  }

  Future<({bool ok, String? error})> deleteAdvisory({
    required String id,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'DELETE',
      '/admin/advisories/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok) return (ok: true, error: null);
    return (ok: false, error: res.error ?? 'Could not delete advisory.');
  }

  Future<({bool ok, String? error})> deleteOfficialShelter({
    required String id,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'DELETE',
      '/admin/shelters/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok) return (ok: true, error: null);
    return (ok: false, error: res.error ?? 'Could not delete shelter.');
  }

  Future<({bool ok, String? message, String? error})> requestPasswordResetCode({
    required String email,
  }) async {
    final res = await _api.request(
      'POST',
      '/auth/forgot-password',
      body: {'email': email.trim()},
    );
    if (res.ok) {
      return (
        ok: true,
        message: res.data?['message']?.toString() ??
            'If an account exists for that email, a 6-digit reset code has been sent.',
        error: null,
      );
    }
    return (
      ok: false,
      message: null,
      error: res.error ?? 'Could not send reset code right now.',
    );
  }

  Future<({bool ok, String? error})> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final res = await _api.request(
      'POST',
      '/auth/reset-password',
      body: {
        'email': email.trim(),
        'code': code.trim(),
        'newPassword': newPassword,
      },
    );
    if (res.ok) return (ok: true, error: null);
    return (
      ok: false,
      error: res.error ?? 'Invalid or expired 6-digit reset code.',
    );
  }

  Future<({bool ok, String? error})> updatePhoneNumber(
    String phoneNumber,
  ) async {
    if (!isAuthenticated) {
      return (ok: false, error: 'Sign in first to update your contact number.');
    }
    final res = await _api.request(
      'PATCH',
      '/auth/profile',
      token: _token,
      body: {'phoneNumber': phoneNumber.trim()},
    );
    if (res.ok && res.data?['user'] is Map) {
      final user = Map<String, dynamic>.from(res.data!['user'] as Map);
      _phoneNumber = (user['phoneNumber'] ?? phoneNumber.trim()).toString();
      await _persistSession();
      notifyListeners();
      return (ok: true, error: null);
    }
    return (
      ok: false,
      error: res.error ?? 'Could not save your contact number.',
    );
  }

  Future<({bool ok, String? error})> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (!isAuthenticated) {
      return (ok: false, error: 'Sign in first to change your password.');
    }
    final res = await _api.request(
      'PATCH',
      '/auth/password',
      token: _token,
      body: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
    );
    if (res.ok) {
      final nextToken = res.data?['token']?.toString();
      if (nextToken != null && nextToken.isNotEmpty) {
        _token = nextToken;
        await _persistSession();
        notifyListeners();
      }
      return (ok: true, error: null);
    }
    return (
      ok: false,
      error: res.error ?? 'Could not update password.',
    );
  }

  Future<String?> fetchPushPublicKey() async {
    if (!hasCloudEndpoint) return null;
    final res = await _api.request('GET', '/push/public-key');
    final key = res.data?['publicKey']?.toString().trim();
    return (res.ok && key != null && key.isNotEmpty) ? key : null;
  }

  Future<bool> registerPushSubscription(Map<String, dynamic> sub) async {
    if (!hasCloudEndpoint) return false;
    final res = await _api.request(
      'POST',
      '/push/subscribe',
      token: _token,
      body: sub,
    );
    return res.ok;
  }

  Future<bool> unregisterPushSubscription(String endpoint) async {
    if (!hasCloudEndpoint || endpoint.trim().isEmpty) return false;
    final res = await _api.request(
      'POST',
      '/push/unsubscribe',
      token: _token,
      body: {'endpoint': endpoint.trim()},
    );
    return res.ok;
  }

  Future<({bool ok, String? error})> checkHealth() async {
    final res = await _api.request('GET', '/health');
    if (res.ok && res.data?['ok'] == true) {
      return (ok: true, error: null);
    }
    return (ok: false, error: res.error ?? 'Backend unavailable');
  }

  /// Looks up a real product name & brand from Open Food Facts / Open Beauty Facts
  /// via our same-origin `/api/barcode/:code` endpoint (100% free, no API key).
  Future<Map<String, dynamic>?> lookupBarcodeOnline(String barcode) async {
    final clean = barcode.trim();
    if (!hasCloudEndpoint ||
        !isDeviceOnline() ||
        !RegExp(r'^\d{6,14}$').hasMatch(clean)) {
      return null;
    }
    final res = await _api.request(
      'GET',
      '/barcode/${Uri.encodeComponent(clean)}',
    );
    if (res.ok && res.data != null && res.data!['found'] == true) {
      return Map<String, dynamic>.from(res.data!);
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> fetchVoiceCallIceConfig({
    String? adminCode,
  }) async {
    if (!hasCloudEndpoint) return const [];
    final res = await _api.request(
      'GET',
      '/calls/ice-config',
      token: _token,
      headers: (adminCode != null && adminCode.trim().isNotEmpty)
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.data?['iceServers'] is List) {
      return (res.data!['iceServers'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  Future<({bool ok, Map<String, dynamic>? call, int pushSent, String? error})>
      startAdminVoiceCall({
    required String householdId,
    required Map<String, dynamic> offer,
    List<Map<String, dynamic>> candidates = const [],
    String? callerName,
    String? adminCode,
  }) async {
    if (!hasCloudEndpoint) {
      return (
        ok: false,
        call: null,
        pushSent: 0,
        error: 'Cloud server unavailable while offline.',
      );
    }
    final res = await _api.request(
      'POST',
      '/admin/calls',
      token: _token,
      headers: (adminCode != null && adminCode.trim().isNotEmpty)
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        'householdId': householdId,
        'offer': offer,
        if (candidates.isNotEmpty) 'candidates': candidates,
        if (callerName != null && callerName.trim().isNotEmpty)
          'callerName': callerName.trim(),
      },
    );
    if (res.ok && res.data?['call'] is Map) {
      return (
        ok: true,
        call: Map<String, dynamic>.from(res.data!['call'] as Map),
        pushSent: ((res.data?['pushSent'] ?? 0) as num).toInt(),
        error: null,
      );
    }
    return (
      ok: false,
      call: null,
      pushSent: 0,
      error: res.error ?? 'Could not initiate in-app voice call.',
    );
  }

  Future<Map<String, dynamic>?> fetchIncomingVoiceCall() async {
    if (!isAuthenticated || isAdmin || !hasCloudEndpoint) return null;
    final res = await _api.request('GET', '/calls/incoming', token: _token);
    if (res.ok && res.data?['call'] is Map) {
      return Map<String, dynamic>.from(res.data!['call'] as Map);
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchVoiceCall(
    String callId, {
    String? adminCode,
  }) async {
    if (!hasCloudEndpoint || callId.trim().isEmpty) return null;
    final res = await _api.request(
      'GET',
      '/calls/$callId',
      token: _token,
      headers: (adminCode != null && adminCode.trim().isNotEmpty)
          ? {'x-admin-code': adminCode.trim()}
          : null,
    );
    if (res.ok && res.data?['call'] is Map) {
      return Map<String, dynamic>.from(res.data!['call'] as Map);
    }
    return null;
  }

  Future<({bool ok, Map<String, dynamic>? call, String? error})>
      answerVoiceCall({
    required String callId,
    required Map<String, dynamic> answer,
    List<Map<String, dynamic>> candidates = const [],
  }) async {
    if (!isAuthenticated || !hasCloudEndpoint) {
      return (ok: false, call: null, error: 'Sign in required to answer call.');
    }
    final res = await _api.request(
      'POST',
      '/calls/$callId/answer',
      token: _token,
      body: {
        'answer': answer,
        if (candidates.isNotEmpty) 'candidates': candidates,
      },
    );
    if (res.ok && res.data?['call'] is Map) {
      return (
        ok: true,
        call: Map<String, dynamic>.from(res.data!['call'] as Map),
        error: null,
      );
    }
    return (
      ok: false,
      call: null,
      error: res.error ?? 'Could not connect voice call.',
    );
  }

  Future<bool> sendVoiceCallIce({
    required String callId,
    required List<Map<String, dynamic>> candidates,
    String? adminCode,
  }) async {
    if (!hasCloudEndpoint || candidates.isEmpty) return false;
    final res = await _api.request(
      'POST',
      '/calls/$callId/ice',
      token: _token,
      headers: (adminCode != null && adminCode.trim().isNotEmpty)
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {'candidates': candidates},
    );
    return res.ok;
  }

  Future<bool> endVoiceCall(
    String callId, {
    String reason = 'ended',
    String? adminCode,
  }) async {
    if (!hasCloudEndpoint || callId.trim().isEmpty) return false;
    final res = await _api.request(
      'POST',
      '/calls/$callId/end',
      token: _token,
      headers: (adminCode != null && adminCode.trim().isNotEmpty)
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {'reason': reason},
    );
    return res.ok;
  }

  Future<
      ({
        bool ok,
        bool queuedOffline,
        Map<String, dynamic>? request,
        String? error,
      })> submitKitAssistanceRequest({
    required String district,
    required String barangay,
    required String contactPhone,
    required String budgetTier,
    required List<String> requestedItems,
    String notes = '',
  }) async {
    if (!isAuthenticated) {
      return (
        ok: false,
        queuedOffline: false,
        request: null,
        error: 'Sign in first so Manila DRRMO / your Barangay can send pickup updates.',
      );
    }
    final payload = <String, dynamic>{
      'district': district.trim(),
      'barangay': barangay.trim(),
      'contactPhone': contactPhone.trim(),
      'budgetTier': budgetTier.trim(),
      'requestedItems': requestedItems,
      'notes': notes.trim(),
    };
    if (!hasCloudEndpoint || !isDeviceOnline()) {
      await _queue.enqueue('request_kit_assistance', payload);
      notifyListeners();
      return (ok: true, queuedOffline: true, request: null, error: null);
    }
    final res = await _api.request(
      'POST',
      '/kit-assistance',
      token: _token,
      body: payload,
    );
    if (res.ok && res.data?['request'] is Map) {
      return (
        ok: true,
        queuedOffline: false,
        request: Map<String, dynamic>.from(res.data!['request'] as Map),
        error: null,
      );
    }
    if (res.isNetworkError || res.statusCode >= 500) {
      await _queue.enqueue('request_kit_assistance', payload);
      notifyListeners();
      return (ok: true, queuedOffline: true, request: null, error: null);
    }
    return (
      ok: false,
      queuedOffline: false,
      request: null,
      error: res.error ?? 'Could not submit Barangay kit assistance request.',
    );
  }

  Future<List<Map<String, dynamic>>> fetchHouseholdKitAssistance() async {
    if (!isAuthenticated || isAdmin || !hasCloudEndpoint || !isDeviceOnline()) {
      return const [];
    }
    final res = await _api.request('GET', '/kit-assistance', token: _token);
    if (res.ok && res.data?['requests'] is List) {
      return (res.data!['requests'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  Future<({bool ok, Map<String, dynamic>? request, int pushSent, String? error})>
      updateAdminKitAssistance({
    required String id,
    required String status,
    required String lguReply,
    String? adminCode,
  }) async {
    final res = await _api.request(
      'PATCH',
      '/admin/kit-assistance/${Uri.encodeComponent(id)}',
      token: _token,
      headers: adminCode != null && adminCode.trim().isNotEmpty
          ? {'x-admin-code': adminCode.trim()}
          : null,
      body: {
        'status': status,
        'lguReply': lguReply.trim(),
      },
    );
    if (res.ok && res.data?['request'] is Map) {
      return (
        ok: true,
        request: Map<String, dynamic>.from(res.data!['request'] as Map),
        pushSent: ((res.data?['pushSent'] ?? 0) as num).toInt(),
        error: null,
      );
    }
    return (
      ok: false,
      request: null,
      pushSent: 0,
      error: res.error ?? 'Could not update kit assistance request.',
    );
  }

  Future<void> _applyAuthPayload(Map<String, dynamic> data) async {
    _sessionExpired = false;
    _token = data['token']?.toString();
    final user = data['user'] as Map<String, dynamic>?;
    final hh = data['household'] as Map<String, dynamic>?;
    if (user != null) {
      _userId = user['id']?.toString();
      _email = user['email']?.toString();
      _fullName = user['fullName']?.toString();
      _phoneNumber = user['phoneNumber']?.toString();
      _role = (user['role'] ?? 'household').toString();
    }
    if (hh != null) {
      _householdId = hh['id']?.toString();
      _householdName = hh['name']?.toString();
      _inviteCode = hh['inviteCode']?.toString();
    }
    await _persistSession();
    notifyListeners();
  }

  Future<void> _persistSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _sessionKey,
        json.encode({
          'token': _token,
          'userId': _userId,
          'email': _email,
          'fullName': _fullName,
          'phoneNumber': _phoneNumber,
          'role': _role,
          'householdId': _householdId,
          'householdName': _householdName,
          'inviteCode': _inviteCode,
          'lastSyncedAt': _lastSyncedAt?.toIso8601String(),
        }),
      );
    } catch (_) {}
  }
}
