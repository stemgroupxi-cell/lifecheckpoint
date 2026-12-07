import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/location_service.dart';
import '../utils/pwa_bridge.dart';

class SeismicEvent {
  final String id;
  final double magnitude;
  final String place;
  final DateTime time;
  final double depthKm;
  final double? latitude;
  final double? longitude;

  const SeismicEvent({
    required this.id,
    required this.magnitude,
    required this.place,
    required this.time,
    required this.depthKm,
    this.latitude,
    this.longitude,
  });

  double? distanceFromManilaKm() {
    if (latitude == null || longitude == null) return null;
    return LocationService.distanceInKm(14.5822, 120.9882, latitude!, longitude!);
  }

  String? bearingFromManila() {
    if (latitude == null || longitude == null) return null;
    return LocationService.bearingTo(14.5822, 120.9882, latitude!, longitude!)
        .cardinal;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'magnitude': magnitude,
        'place': place,
        'time': time.toIso8601String(),
        'depthKm': depthKm,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
      };

  factory SeismicEvent.fromMap(Map<String, dynamic> map) {
    return SeismicEvent(
      id: map['id'] ?? '',
      magnitude: (map['magnitude'] ?? 0).toDouble(),
      place: map['place'] ?? 'Philippines Region',
      time: DateTime.tryParse(map['time'] ?? '') ?? DateTime.now(),
      depthKm: (map['depthKm'] ?? 10).toDouble(),
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
    );
  }
}

class WeatherSnapshot {
  final double temperatureC;
  final double apparentTemperatureC;
  final int humidityPct;
  final double windSpeedKmh;
  final double precipitationMm;
  final int rainChance6hPct;
  final double rainExpected6hMm;
  final int weatherCode;
  final String conditionText;

  const WeatherSnapshot({
    required this.temperatureC,
    double? apparentTemperatureC,
    this.humidityPct = 70,
    required this.windSpeedKmh,
    required this.precipitationMm,
    this.rainChance6hPct = 0,
    this.rainExpected6hMm = 0.0,
    required this.weatherCode,
    required this.conditionText,
  }) : apparentTemperatureC = apparentTemperatureC ?? temperatureC;

  Map<String, dynamic> toMap() => {
        'temperatureC': temperatureC,
        'apparentTemperatureC': apparentTemperatureC,
        'humidityPct': humidityPct,
        'windSpeedKmh': windSpeedKmh,
        'precipitationMm': precipitationMm,
        'rainChance6hPct': rainChance6hPct,
        'rainExpected6hMm': rainExpected6hMm,
        'weatherCode': weatherCode,
        'conditionText': conditionText,
      };

  factory WeatherSnapshot.fromMap(Map<String, dynamic> map) {
    final temp = (map['temperatureC'] ?? 30).toDouble();
    return WeatherSnapshot(
      temperatureC: temp,
      apparentTemperatureC:
          (map['apparentTemperatureC'] as num?)?.toDouble() ?? temp,
      humidityPct: (map['humidityPct'] as num?)?.round() ?? 70,
      windSpeedKmh: (map['windSpeedKmh'] ?? 12).toDouble(),
      precipitationMm: (map['precipitationMm'] ?? 0).toDouble(),
      rainChance6hPct: (map['rainChance6hPct'] as num?)?.round() ?? 0,
      rainExpected6hMm: (map['rainExpected6hMm'] as num?)?.toDouble() ?? 0.0,
      weatherCode: map['weatherCode'] ?? 0,
      conditionText: map['conditionText'] ?? 'Partly Cloudy',
    );
  }
}

class DrrmAdvisory {
  final String id;
  final String title;
  final String message;
  final String severity; // 'info' | 'warning' | 'critical'
  final String area;
  final String authorName;
  final DateTime createdAt;

  const DrrmAdvisory({
    required this.id,
    required this.title,
    required this.message,
    required this.severity,
    required this.area,
    required this.authorName,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'message': message,
        'severity': severity,
        'area': area,
        'authorName': authorName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory DrrmAdvisory.fromMap(Map<String, dynamic> map) {
    return DrrmAdvisory(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? 'DRRM Advisory').toString(),
      message: (map['message'] ?? '').toString(),
      severity: (map['severity'] ?? 'warning').toString().toLowerCase(),
      area: (map['area'] ?? 'City of Manila').toString(),
      authorName: (map['authorName'] ?? 'DRRM Admin').toString(),
      createdAt: DateTime.tryParse((map['createdAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class FloodCorridor {
  final String id;
  final String corridor;
  final String district;
  final String nearestShelter;
  final String status; // 'passable' | 'gutter_deep' | 'knee_deep' | 'impassable'
  final String notes;
  final String updatedBy;
  final DateTime? updatedAt;

  const FloodCorridor({
    required this.id,
    required this.corridor,
    required this.district,
    required this.nearestShelter,
    this.status = 'passable',
    this.notes = '',
    this.updatedBy = 'Manila DRRMO',
    this.updatedAt,
  });

  bool get isFlooded => status != 'passable';
  bool get isSevere => status == 'knee_deep' || status == 'impassable';

  String localizedStatusLabel(bool isFil) {
    switch (status) {
      case 'gutter_deep':
        return isFil ? 'Hanggang Gutter' : 'Gutter-Deep';
      case 'knee_deep':
        return isFil ? 'Hanggang Tuhod' : 'Knee-Deep';
      case 'impassable':
        return isFil ? 'Hindi Madaanan' : 'Not Passable';
      default:
        return isFil ? 'Madaanan' : 'Passable';
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'corridor': corridor,
        'district': district,
        'nearestShelter': nearestShelter,
        'status': status,
        'notes': notes,
        'updatedBy': updatedBy,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory FloodCorridor.fromMap(Map<String, dynamic> map) {
    final raw = (map['status'] ?? 'passable').toString().toLowerCase();
    final safeStatus = (raw == 'gutter_deep' ||
            raw == 'knee_deep' ||
            raw == 'impassable')
        ? raw
        : 'passable';
    return FloodCorridor(
      id: (map['id'] ?? '').toString(),
      corridor: (map['corridor'] ?? '').toString(),
      district: (map['district'] ?? '').toString(),
      nearestShelter: (map['nearestShelter'] ?? '').toString(),
      status: safeStatus,
      notes: (map['notes'] ?? '').toString(),
      updatedBy: (map['updatedBy'] ?? 'Manila DRRMO').toString(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'].toString())
          : null,
    );
  }
}

List<FloodCorridor> getDefaultManilaFloodCorridors() => const [
      FloodCorridor(
        id: 'manila_espana_dapitan',
        corridor: 'España Blvd & Dapitan St.',
        district: 'Sampaloc',
        nearestShelter: 'Dapitan Sports Complex',
        status: 'passable',
        notes: 'All lanes passable to all types of vehicles.',
      ),
      FloodCorridor(
        id: 'manila_taft_un_quirino',
        corridor: 'Taft Ave., UN Ave. & Quirino Ave.',
        district: 'Ermita / Malate',
        nearestShelter: 'Rizal Memorial / Paraiso Complex',
        status: 'passable',
        notes: 'Roadway clear and passable.',
      ),
      FloodCorridor(
        id: 'manila_pedro_gil_paco',
        corridor: 'Pedro Gil, Quirino & San Andres',
        district: 'Paco / San Andres',
        nearestShelter: 'Paco Arena / San Andres Complex',
        status: 'passable',
        notes: 'Normal drainage flow.',
      ),
      FloodCorridor(
        id: 'manila_rizal_delpan_tondo',
        corridor: 'Rizal Ave., Delpan & Gagalangin',
        district: 'Tondo / San Nicolas',
        nearestShelter: 'Delpan / Patricia Sports Complex',
        status: 'passable',
        notes: 'Passable to all vehicles.',
      ),
      FloodCorridor(
        id: 'manila_baseco_roxas',
        corridor: 'Baseco Compound & Roxas Blvd.',
        district: 'Port Area',
        nearestShelter: 'Baseco Evacuation Center',
        status: 'passable',
        notes: 'Coastal monitoring normal.',
      ),
    ];

class MonitoringProvider extends ChangeNotifier {
  static const String _cacheKey = 'lifecheckpoint_monitoring_cache_v1';
  static const String _checkInLogKey = 'lifecheckpoint_safety_log_v1';
  static const String _seenAdvisoriesKey = 'lifecheckpoint_seen_advisories_v1';
  static const String _liveAlertsEnabledKey = 'lifecheckpoint_live_alerts_v1';
  static const String _webPushActiveKey = 'lifecheckpoint_web_push_v1';

  bool _isRefreshing = false;
  bool _isOfflineMode = false;
  DateTime? _lastUpdated;
  WeatherSnapshot? _weather;
  List<SeismicEvent> _earthquakes = [];
  List<DrrmAdvisory> _advisories = [];
  List<FloodCorridor> _floodCorridors = getDefaultManilaFloodCorridors();
  List<Map<String, String>> _safetyLog = [];
  double _lastLat = 14.5822;
  double _lastLng = 120.9882;

  final Set<String> _knownAdvisoryIds = <String>{};
  final Set<String> _knownDispatchReplyKeys = <String>{};
  bool _hasAdvisoryBaseline = false;
  bool _hasDispatchReplyBaseline = false;
  bool _alertsEnabled = false;
  bool _webPushActive = false;
  bool _isPollingAdvisories = false;
  bool _isRefreshingCorridors = false;
  bool _isRefreshingCheckins = false;
  Timer? _advisoryPollTimer;

  Future<Map<String, dynamic>?> Function(double lat, double lng)?
      telemetryProxyFetcher;
  Future<List<Map<String, dynamic>>?> Function()? advisoriesFetcher;
  Future<List<Map<String, dynamic>>> Function()? floodCorridorsFetcher;
  Future<List<Map<String, dynamic>>?> Function()? checkinsFetcher;
  Future<String?> Function()? pushPublicKeyFetcher;
  Future<bool> Function(Map<String, dynamic> sub)? pushSubscriber;
  Future<bool> Function(String endpoint)? pushUnsubscriber;
  void Function(Map<String, dynamic> checkin)? onCheckinAdded;
  void Function(DrrmAdvisory advisory)? onNewAdvisoryReceived;
  void Function(Map<String, String> checkin)? onNewDispatchReplyReceived;

  MonitoringProvider() {
    _loadCachedData();
  }

  bool get isRefreshing => _isRefreshing;
  bool get isOfflineMode => _isOfflineMode;
  DateTime? get lastUpdated => _lastUpdated;
  WeatherSnapshot? get weather => _weather;
  List<SeismicEvent> get earthquakes => List.unmodifiable(_earthquakes);
  List<DrrmAdvisory> get advisories => List.unmodifiable(_advisories);
  List<FloodCorridor> get floodCorridors => List.unmodifiable(_floodCorridors);
  List<Map<String, String>> get safetyLog => List.unmodifiable(_safetyLog);

  /// Returns the latest household check-in containing a direct Manila DRRMO rescue reply
  /// received within the last 24 hours so Home & Alerts can display it prominently.
  Map<String, String>? get latestActiveDispatchReply {
    final now = DateTime.now();
    for (final entry in _safetyLog) {
      final reply = (entry['dispatchReply'] ?? '').trim();
      if (reply.isEmpty) continue;
      final repliedAt = DateTime.tryParse(entry['dispatchRepliedAt'] ?? '') ??
          DateTime.tryParse(entry['timestamp'] ?? '');
      if (repliedAt == null || now.difference(repliedAt).inHours <= 24) {
        return entry;
      }
    }
    return null;
  }

  bool get browserNotificationsSupported =>
      getBrowserNotificationPermission() != 'unsupported';
  bool get browserNotificationsGranted =>
      getBrowserNotificationPermission() == 'granted';
  bool get liveAlertsEnabled => _alertsEnabled && browserNotificationsGranted;
  bool get webPushActive => _webPushActive && liveAlertsEnabled;

  Future<bool> ensureWebPushSubscribed() async {
    if (!liveAlertsEnabled ||
        pushPublicKeyFetcher == null ||
        pushSubscriber == null) {
      return false;
    }
    try {
      final publicKey = await pushPublicKeyFetcher!();
      if (publicKey == null || publicKey.isEmpty) return false;
      final sub = await subscribeWebPush(publicKey);
      if (sub == null || sub.isEmpty) return false;
      final ok = await pushSubscriber!(sub);
      if (_webPushActive != ok) {
        _webPushActive = ok;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(_webPushActiveKey, ok);
        } catch (_) {}
        notifyListeners();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<String> enableLiveBrowserAlerts({bool isFil = false}) async {
    final perm = await requestBrowserNotificationPermission();
    if (perm == 'granted') {
      _alertsEnabled = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_liveAlertsEnabledKey, true);
      } catch (_) {}
      notifyListeners();
      final pushReady = await ensureWebPushSubscribed();
      showBrowserNotification(
        title: isFil
            ? 'Aktibo na ang LifeCheckpoint Live Alerts'
            : 'LifeCheckpoint Live Alerts Enabled',
        body: pushReady
            ? (isFil
                ? 'Aktibo na ang Background Web Push — aabisuhan ka kahit nakasara ang tab.'
                : 'Background Web Push active — you will receive Manila DRRMO alerts even when closed.')
            : (isFil
                ? 'Aabisuhan ka agad tuwing may bagong opisyal na abiso mula sa Manila DRRMO.'
                : 'You will be alerted automatically whenever Manila DRRMO publishes a new advisory.'),
        tag: 'lifecheckpoint-alerts-enabled',
      );
      playAlertChime(isCritical: false);
    }
    return perm;
  }

  Future<void> disableLiveBrowserAlerts() async {
    _alertsEnabled = false;
    _webPushActive = false;
    try {
      final oldEndpoint = await unsubscribeWebPush();
      if (oldEndpoint != null &&
          oldEndpoint.isNotEmpty &&
          pushUnsubscriber != null) {
        await pushUnsubscriber!(oldEndpoint);
      }
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_liveAlertsEnabledKey, false);
      await prefs.setBool(_webPushActiveKey, false);
    } catch (_) {}
    notifyListeners();
  }

  void startAdvisoryPolling({bool Function()? shouldPoll}) {
    _advisoryPollTimer?.cancel();
    _advisoryPollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!isDocumentVisible() || !isDeviceOnline()) return;
      if (shouldPoll != null && !shouldPoll()) return;
      if (!_isPollingAdvisories) {
        refreshAdvisoriesOnly(notify: true, detectNew: true);
      }
      if (!_isRefreshingCorridors) {
        refreshFloodCorridors(notify: true);
      }
      if (!_isRefreshingCheckins) {
        refreshCheckinsOnly(notify: true, detectNewReply: true);
      }
    });
  }

  void stopAdvisoryPolling() {
    _advisoryPollTimer?.cancel();
    _advisoryPollTimer = null;
  }

  @override
  void dispose() {
    stopAdvisoryPolling();
    super.dispose();
  }

  bool _hasSignificantManilaQuake() {
    return _earthquakes.any((q) {
      final dist = q.distanceFromManilaKm();
      if (dist != null) {
        return (q.magnitude >= 5.5 && dist <= 350) || q.magnitude >= 6.5;
      }
      return q.magnitude >= 5.8;
    });
  }

  bool get isHeatDanger =>
      _weather != null && _weather!.apparentTemperatureC >= 42.0;

  bool get isFloodRiskElevated {
    if (_floodCorridors.any((c) => c.isFlooded)) return true;
    if (_weather == null) return false;
    return _weather!.precipitationMm >= 5.0 ||
        _weather!.rainExpected6hMm >= 15.0 ||
        _weather!.rainChance6hPct >= 75;
  }

  bool get hasImpassableCorridor =>
      _floodCorridors.any((c) => c.status == 'impassable');

  bool get isHazardActive {
    if (_advisories
        .any((a) => a.severity == 'critical' || a.severity == 'warning')) {
      return true;
    }
    if (hasImpassableCorridor) return true;
    if (_weather != null &&
        (_weather!.windSpeedKmh >= 60 ||
            _weather!.precipitationMm >= 15 ||
            _weather!.apparentTemperatureC >= 42)) {
      return true;
    }
    if (_hasSignificantManilaQuake()) return true;
    return false;
  }

  String friendlyStatusLabel(bool isFil) {
    if (_advisories.any((a) => a.severity == 'critical')) {
      return isFil
          ? 'Opisyal na Kritikal na Abiso (Manila DRRMO)'
          : 'Official Critical DRRM Advisory';
    }
    if (_advisories.any((a) => a.severity == 'warning')) {
      return isFil
          ? 'Opisyal na Babala (Manila DRRMO)'
          : 'Official Manila DRRMO Warning';
    }
    if (hasImpassableCorridor) {
      return isFil
          ? 'May Bahang Kalsada sa Maynila (Hindi Madaanan)'
          : 'Flooded Manila Corridor — Not Passable';
    }
    if (_weather != null &&
        (_weather!.windSpeedKmh >= 60 || _weather!.precipitationMm >= 15)) {
      return isFil ? 'Babala sa Masamang Panahon' : 'Heavy Weather Advisory';
    }
    if (isHeatDanger) {
      return isFil
          ? 'Babala sa Matinding Init (Heat Index)'
          : 'PAGASA Danger Heat Index Advisory';
    }
    if (_hasSignificantManilaQuake()) {
      return isFil
          ? 'Malakas na Lindol Malapit sa Maynila'
          : 'Strong Earthquake Near Manila';
    }
    return isFil ? 'Walang Aktibong Alerto' : 'All Clear • No Active Alerts';
  }

  String get currentThreatLevel {
    if (_advisories.any((a) => a.severity == 'critical')) {
      return 'CRITICAL DRRM ADVISORY';
    }
    if (_advisories.any((a) => a.severity == 'warning')) {
      return 'MANILA DRRMO WARNING';
    }
    if (hasImpassableCorridor) return 'FLOODED CORRIDOR ALERT';
    if (_weather != null &&
        (_weather!.windSpeedKmh >= 60 || _weather!.precipitationMm >= 15)) {
      return 'ELEVATED WEATHER ADVISORY';
    }
    if (isHeatDanger) return 'DANGER HEAT INDEX';
    if (_hasSignificantManilaQuake()) return 'SIGNIFICANT SEISMIC ACTIVITY';
    return 'All Clear';
  }

  Future<void> _loadCachedData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cacheStr = prefs.getString(_cacheKey);
      if (cacheStr != null && cacheStr.isNotEmpty) {
        final map = json.decode(cacheStr) as Map<String, dynamic>;
        _lastUpdated = DateTime.tryParse(map['lastUpdated'] ?? '');
        if (map['weather'] != null) {
          _weather = WeatherSnapshot.fromMap(map['weather']);
        }
        if (map['earthquakes'] != null) {
          _earthquakes = (map['earthquakes'] as List<dynamic>)
              .map((e) => SeismicEvent.fromMap(e))
              .toList();
        }
        if (map['advisories'] is List) {
          _advisories = (map['advisories'] as List<dynamic>)
              .map((e) => DrrmAdvisory.fromMap(Map<String, dynamic>.from(e)))
              .toList();
        }
        if (map['floodCorridors'] is List &&
            (map['floodCorridors'] as List).isNotEmpty) {
          _floodCorridors = (map['floodCorridors'] as List<dynamic>)
              .whereType<Map>()
              .map((e) => FloodCorridor.fromMap(Map<String, dynamic>.from(e)))
              .toList();
        }
      }

      final logStr = prefs.getString(_checkInLogKey);
      if (logStr != null && logStr.isNotEmpty) {
        final decoded = json.decode(logStr) as List<dynamic>;
        _safetyLog = decoded.map((e) => Map<String, String>.from(e)).toList();
        for (final entry in _safetyLog) {
          final reply = (entry['dispatchReply'] ?? '').trim();
          if (reply.isNotEmpty) {
            _knownDispatchReplyKeys.add(
              '${entry['id'] ?? ''}|${entry['dispatchRepliedAt'] ?? ''}|$reply',
            );
          }
        }
      }

      final seenList = prefs.getStringList(_seenAdvisoriesKey);
      if (seenList != null) {
        _knownAdvisoryIds.addAll(seenList);
      }
      _alertsEnabled = prefs.getBool(_liveAlertsEnabledKey) ?? false;
      _webPushActive = prefs.getBool(_webPushActiveKey) ?? false;
    } catch (e) {
      debugPrint('Failed loading monitoring cache: $e');
    }
    notifyListeners();
    refreshLiveFeeds();
  }

  Future<void> refreshLiveFeeds({double? lat, double? lng}) async {
    if (_isRefreshing) return;
    if (lat != null) _lastLat = lat;
    if (lng != null) _lastLng = lng;

    // Instant offline fallback: preserve cached weather, quakes, advisories & flood corridors with zero network hang
    if (!isDeviceOnline()) {
      _isRefreshing = false;
      _isOfflineMode = true;
      if (_weather == null && _earthquakes.isEmpty) {
        _weather = const WeatherSnapshot(
          temperatureC: 30.0,
          apparentTemperatureC: 34.0,
          humidityPct: 72,
          windSpeedKmh: 14.0,
          precipitationMm: 0.0,
          rainChance6hPct: 20,
          rainExpected6hMm: 0.0,
          weatherCode: 2,
          conditionText: 'Partly Cloudy (Offline Reference)',
        );
        _earthquakes = [
          SeismicEvent(
            id: 'offline_ref_1',
            magnitude: 3.4,
            place: 'City of Manila / West Valley Fault Baseline Monitor',
            time: DateTime.now().subtract(const Duration(hours: 6)),
            depthKm: 12.0,
            latitude: 14.5822,
            longitude: 120.9882,
          ),
        ];
      }
      notifyListeners();
      return;
    }

    _isRefreshing = true;
    notifyListeners();

    bool anySuccess = false;

    // 0. Fetch active official Manila DRRMO advisories & flood corridors immediately
    await refreshAdvisoriesOnly(notify: false);
    await refreshFloodCorridors(notify: false);

    // 1. Try low-bandwidth cached backend proxy first when configured
    if (telemetryProxyFetcher != null) {
      try {
        final proxyData = await telemetryProxyFetcher!(_lastLat, _lastLng);
        if (proxyData != null) {
          if (proxyData['weather'] is Map) {
            _weather = WeatherSnapshot.fromMap(
              Map<String, dynamic>.from(proxyData['weather']),
            );
            anySuccess = true;
          }
          if (proxyData['earthquakes'] is List) {
            _earthquakes = (proxyData['earthquakes'] as List<dynamic>)
                .map((e) => SeismicEvent.fromMap(Map<String, dynamic>.from(e)))
                .toList();
            anySuccess = true;
          }
        }
      } catch (_) {}
    }

    // 2. Direct Open-Meteo weather + Heat Index + 6h Rain Risk fallback
    if (!anySuccess) {
      try {
        final weatherUri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$_lastLat&longitude=$_lastLng&current=temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,wind_speed_10m,weather_code&hourly=precipitation_probability,precipitation&forecast_hours=6&timezone=Asia%2FManila',
        );
        final resp =
            await http.get(weatherUri).timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final data = json.decode(resp.body);
          final current = data['current'];
          final hourly = data['hourly'];
          if (current != null) {
            final code = (current['weather_code'] ?? 0) as int;
            final tempC = (current['temperature_2m'] ?? 29.0).toDouble();
            int maxProb = 0;
            double sumRain = 0.0;
            if (hourly is Map) {
              final probs = (hourly['precipitation_probability'] as List?) ?? [];
              for (final p in probs) {
                final v = (p as num?)?.round() ?? 0;
                if (v > maxProb) maxProb = v;
              }
              final rains = (hourly['precipitation'] as List?) ?? [];
              for (final r in rains) {
                sumRain += (r as num?)?.toDouble() ?? 0.0;
              }
            }
            _weather = WeatherSnapshot(
              temperatureC: tempC,
              apparentTemperatureC:
                  (current['apparent_temperature'] as num?)?.toDouble() ?? tempC,
              humidityPct:
                  (current['relative_humidity_2m'] as num?)?.round() ?? 70,
              windSpeedKmh: (current['wind_speed_10m'] ?? 10.0).toDouble(),
              precipitationMm: (current['precipitation'] ?? 0.0).toDouble(),
              rainChance6hPct: maxProb,
              rainExpected6hMm: double.parse(sumRain.toStringAsFixed(1)),
              weatherCode: code,
              conditionText: _decodeWmoWeather(code),
            );
            anySuccess = true;
          }
        }
      } catch (_) {}

      // 3. Direct USGS Earthquakes (Prioritize Luzon / Manila bounding box)
      try {
        Future<List<SeismicEvent>> fetchQuakes(String url) async {
          final resp =
              await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
          if (resp.statusCode != 200) return [];
          final data = json.decode(resp.body);
          final features = (data['features'] as List<dynamic>?) ?? [];
          return features.map((f) {
            final props = f['properties'] ?? {};
            final geom = f['geometry'] ?? {};
            final coords =
                (geom['coordinates'] as List<dynamic>?) ?? [120.9882, 14.5822, 10];
            final ms =
                (props['time'] ?? DateTime.now().millisecondsSinceEpoch) as int;
            return SeismicEvent(
              id: (f['id'] ?? '').toString(),
              magnitude: (props['mag'] ?? 0.0).toDouble(),
              place: (props['place'] ?? 'Philippines').toString(),
              time: DateTime.fromMillisecondsSinceEpoch(ms),
              depthKm:
                  coords.length > 2 ? (coords[2] ?? 10.0).toDouble() : 10.0,
              longitude:
                  coords.isNotEmpty ? (coords[0] as num?)?.toDouble() : null,
              latitude:
                  coords.length > 1 ? (coords[1] as num?)?.toDouble() : null,
            );
          }).toList();
        }

        var quakes = await fetchQuakes(
          'https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson&minlatitude=11.5&maxlatitude=18.8&minlongitude=118.5&maxlongitude=124.5&limit=6&orderby=time',
        );
        if (quakes.isEmpty) {
          quakes = await fetchQuakes(
            'https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson&minlatitude=4.5&maxlatitude=21.5&minlongitude=116.0&maxlongitude=127.0&limit=5&orderby=time',
          );
        }
        if (quakes.isNotEmpty) {
          _earthquakes = quakes;
          anySuccess = true;
        }
      } catch (_) {}
    }

    _isRefreshing = false;
    _isOfflineMode = !anySuccess;
    if (anySuccess) {
      _lastUpdated = DateTime.now();
      await _saveCache();
    } else if (_weather == null && _earthquakes.isEmpty) {
      _weather = const WeatherSnapshot(
        temperatureC: 30.0,
        apparentTemperatureC: 34.0,
        humidityPct: 72,
        windSpeedKmh: 14.0,
        precipitationMm: 0.0,
        rainChance6hPct: 20,
        rainExpected6hMm: 0.0,
        weatherCode: 2,
        conditionText: 'Partly Cloudy (Offline Reference)',
      );
      _earthquakes = [
        SeismicEvent(
          id: 'offline_ref_1',
          magnitude: 3.4,
          place: 'City of Manila / West Valley Fault Baseline Monitor',
          time: DateTime.now().subtract(const Duration(hours: 6)),
          depthKm: 12.0,
          latitude: 14.5822,
          longitude: 120.9882,
        ),
      ];
    }

    notifyListeners();
  }

  Future<void> refreshAdvisoriesOnly({
    bool notify = true,
    bool detectNew = false,
  }) async {
    if (advisoriesFetcher == null || _isPollingAdvisories || !isDeviceOnline()) {
      return;
    }
    _isPollingAdvisories = true;
    try {
      final raw = await advisoriesFetcher!();
      // Preserve cached advisories if the network/API request failed (null)
      if (raw == null) return;
      final nextAdvisories = raw.map(DrrmAdvisory.fromMap).toList();
      final newlyArrived = <DrrmAdvisory>[];

      if (!_hasAdvisoryBaseline) {
        for (final adv in nextAdvisories) {
          if (adv.id.isNotEmpty) _knownAdvisoryIds.add(adv.id);
        }
        _hasAdvisoryBaseline = true;
      } else if (detectNew) {
        for (final adv in nextAdvisories) {
          if (adv.id.isNotEmpty && !_knownAdvisoryIds.contains(adv.id)) {
            _knownAdvisoryIds.add(adv.id);
            newlyArrived.add(adv);
          }
        }
      } else {
        for (final adv in nextAdvisories) {
          if (adv.id.isNotEmpty) _knownAdvisoryIds.add(adv.id);
        }
      }

      final prevKey = _advisories.map((a) => '${a.id}:${a.severity}:${a.title}').join('|');
      final nextKey = nextAdvisories.map((a) => '${a.id}:${a.severity}:${a.title}').join('|');
      _advisories = nextAdvisories;

      if (prevKey != nextKey || newlyArrived.isNotEmpty) {
        await _saveCache();
        try {
          final prefs = await SharedPreferences.getInstance();
          final trimmed = _knownAdvisoryIds.length > 60
              ? _knownAdvisoryIds.toList().sublist(_knownAdvisoryIds.length - 60)
              : _knownAdvisoryIds.toList();
          await prefs.setStringList(_seenAdvisoriesKey, trimmed);
        } catch (_) {}
      }

      if (notify) notifyListeners();

      for (final adv in newlyArrived) {
        onNewAdvisoryReceived?.call(adv);
      }
    } catch (_) {
    } finally {
      _isPollingAdvisories = false;
    }
  }

  Future<void> refreshFloodCorridors({bool notify = true}) async {
    if (floodCorridorsFetcher == null ||
        _isRefreshingCorridors ||
        !isDeviceOnline()) {
      return;
    }
    _isRefreshingCorridors = true;
    try {
      final raw = await floodCorridorsFetcher!();
      if (raw.isNotEmpty) {
        _floodCorridors = raw.map(FloodCorridor.fromMap).toList();
        await _saveCache();
        if (notify) notifyListeners();
      }
    } catch (_) {
    } finally {
      _isRefreshingCorridors = false;
    }
  }

  Future<void> refreshCheckinsOnly({
    bool notify = true,
    bool detectNewReply = false,
  }) async {
    if (checkinsFetcher == null ||
        _isRefreshingCheckins ||
        !isDeviceOnline()) {
      return;
    }
    _isRefreshingCheckins = true;
    try {
      final raw = await checkinsFetcher!();
      if (raw != null && raw.isNotEmpty) {
        await applyRemoteCheckins(
          raw,
          notify: notify,
          detectNewReply: detectNewReply,
        );
      } else if (raw != null && !_hasDispatchReplyBaseline) {
        _hasDispatchReplyBaseline = true;
      }
    } catch (_) {
    } finally {
      _isRefreshingCheckins = false;
    }
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = json.encode({
        'lastUpdated': _lastUpdated?.toIso8601String(),
        'weather': _weather?.toMap(),
        'earthquakes': _earthquakes.map((e) => e.toMap()).toList(),
        'advisories': _advisories.map((a) => a.toMap()).toList(),
        'floodCorridors': _floodCorridors.map((f) => f.toMap()).toList(),
      });
      await prefs.setString(_cacheKey, payload);
    } catch (_) {}
  }

  Future<bool> addSafetyCheckIn(
    String status,
    String note, {
    double? latitude,
    double? longitude,
    String? contactPhone,
    String authorName = 'Household Member',
  }) async {
    final now = DateTime.now();
    final upperStatus = status.trim().toUpperCase();
    // Guard against accidental double-taps within 10s for identical status+note
    if (_safetyLog.isNotEmpty) {
      final latest = _safetyLog.first;
      final latestTs = DateTime.tryParse(latest['timestamp'] ?? '');
      if (latestTs != null &&
          now.difference(latestTs).inSeconds.abs() < 10 &&
          (latest['status'] ?? '').trim().toUpperCase() == upperStatus &&
          (latest['note'] ?? '').trim() == note.trim()) {
        return false;
      }
    }

    final ts = now.toIso8601String();
    final cleanPhone = (contactPhone ?? '').trim();

    // If confirming SAFE, optimistically resolve prior unacknowledged SOS/Evac entries locally
    if (upperStatus == 'SAFE') {
      for (final entry in _safetyLog) {
        if ((entry['acknowledgedAt'] ?? '').isNotEmpty) continue;
        final st = (entry['status'] ?? '').toUpperCase();
        if (st.contains('ASSIST') ||
            st.contains('HELP') ||
            st.contains('SOS') ||
            st.contains('EVAC')) {
          entry['acknowledgedAt'] = ts;
          entry['acknowledgedBy'] = '$authorName (Confirmed Safe)';
        }
      }
    }

    _safetyLog.insert(0, {
      'status': status,
      'note': note,
      'authorName': authorName,
      'timestamp': ts,
      if (cleanPhone.isNotEmpty) 'contactPhone': cleanPhone,
    });
    if (_safetyLog.length > 20) {
      _safetyLog = _safetyLog.sublist(0, 20);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_checkInLogKey, json.encode(_safetyLog));
    } catch (_) {}

    onCheckinAdded?.call({
      'status': status,
      'note': note,
      if (cleanPhone.isNotEmpty) 'contactPhone': cleanPhone,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
    });
    return true;
  }

  Future<void> applyRemoteCheckins(
    List<Map<String, dynamic>> remote, {
    bool notify = true,
    bool detectNewReply = false,
  }) async {
    if (remote.isEmpty) return;
    final combined = List<Map<String, String>>.from(_safetyLog);
    final newlyReplied = <Map<String, String>>[];

    for (final r in remote) {
      final reply = (r['dispatchReply'] ?? '').toString().trim();
      final repliedAt = (r['dispatchRepliedAt'] ?? '').toString().trim();
      final repliedBy = (r['dispatchRepliedBy'] ?? '').toString().trim();
      final phone = (r['contactPhone'] ?? '').toString().trim();
      final entry = <String, String>{
        if (r['id'] != null) 'id': r['id'].toString(),
        'status': (r['status'] ?? 'SAFE').toString(),
        'note': (r['note'] ?? '').toString(),
        'authorName': (r['authorName'] ?? 'Family').toString(),
        'timestamp':
            (r['timestamp'] ?? DateTime.now().toIso8601String()).toString(),
        if (phone.isNotEmpty) 'contactPhone': phone,
        if (r['acknowledgedAt'] != null)
          'acknowledgedAt': r['acknowledgedAt'].toString(),
        if (r['acknowledgedBy'] != null)
          'acknowledgedBy': r['acknowledgedBy'].toString(),
        if (reply.isNotEmpty) 'dispatchReply': reply,
        if (repliedAt.isNotEmpty) 'dispatchRepliedAt': repliedAt,
        if (repliedBy.isNotEmpty) 'dispatchRepliedBy': repliedBy,
      };

      if (reply.isNotEmpty) {
        final key = '${entry['id'] ?? ''}|$repliedAt|$reply';
        if (!_hasDispatchReplyBaseline) {
          _knownDispatchReplyKeys.add(key);
        } else if (detectNewReply && !_knownDispatchReplyKeys.contains(key)) {
          _knownDispatchReplyKeys.add(key);
          newlyReplied.add(entry);
        } else {
          _knownDispatchReplyKeys.add(key);
        }
      }

      final rTime = DateTime.tryParse(entry['timestamp'] ?? '');
      final matchIdx = combined.indexWhere((existing) {
        if (entry['id'] != null &&
            existing['id'] != null &&
            existing['id'] == entry['id']) {
          return true;
        }
        if (existing['status'] == entry['status'] &&
            existing['note'] == entry['note']) {
          if (existing['timestamp'] == entry['timestamp']) return true;
          final eTime = DateTime.tryParse(existing['timestamp'] ?? '');
          if (eTime != null &&
              rTime != null &&
              eTime.difference(rTime).abs().inMinutes <= 2) {
            return true;
          }
        }
        return false;
      });

      if (matchIdx != -1) {
        combined[matchIdx] = entry;
      } else {
        combined.add(entry);
      }
    }
    _hasDispatchReplyBaseline = true;
    combined
        .sort((a, b) => (b['timestamp'] ?? '').compareTo(a['timestamp'] ?? ''));
    _safetyLog = combined.take(20).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_checkInLogKey, json.encode(_safetyLog));
    } catch (_) {}
    if (notify) notifyListeners();

    for (final item in newlyReplied) {
      onNewDispatchReplyReceived?.call(item);
    }
  }

  Future<void> clearLocalSafetyLog() async {
    _safetyLog = [];
    _knownDispatchReplyKeys.clear();
    _hasDispatchReplyBaseline = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_checkInLogKey);
    } catch (_) {}
    notifyListeners();
  }

  String localizedWeatherCondition(bool isFil) {
    final w = _weather;
    if (w == null) return isFil ? 'Walang Datos' : 'No Data';
    if (!isFil) return w.conditionText;
    final code = w.weatherCode;
    if (code == 0) return 'Maaliwalas ang Panahon';
    if (code <= 3) return 'Bahagyang Maulap';
    if (code <= 48) return 'Maulap / May Hamog';
    if (code <= 57) return 'Mahinang Ambon';
    if (code <= 67) return 'Katamtaman hanggang Malakas na Ulan';
    if (code <= 82) return 'Malakas na Pag-ulan';
    if (code >= 95) return 'Bagyo / Pagkidlat at Kulog';
    return 'Aktibong Panahon';
  }

  String _decodeWmoWeather(int code) {
    if (code == 0) return 'Clear Sky';
    if (code <= 3) return 'Partly Cloudy / Overcast';
    if (code <= 48) return 'Fog / Haze';
    if (code <= 57) return 'Light Drizzle';
    if (code <= 67) return 'Moderate to Heavy Rain';
    if (code <= 82) return 'Heavy Rain Showers';
    if (code >= 95) return 'Thunderstorm / Squall';
    return 'Active Weather';
  }
}
