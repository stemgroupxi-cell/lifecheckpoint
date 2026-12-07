import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/emergency_contact.dart';
import '../models/evacuation_center.dart';
import '../models/emergency_plan.dart';
import '../data/emergency_hotlines_data.dart';
import '../data/evacuation_centers_data.dart';
import '../utils/location_service.dart';
import '../utils/pwa_bridge.dart';

class EmergencyProvider extends ChangeNotifier {
  static const String _personalContactsKey =
      'lifecheckpoint_personal_contacts_v1';
  static const String _emergencyPlanKey =
      'lifecheckpoint_emergency_plan_v1';
  static const String _customSheltersKey =
      'lifecheckpoint_custom_shelters_v1';
  static const String _officialSheltersCacheKey =
      'lifecheckpoint_official_shelters_cache_v1';

  List<EmergencyContact> _defaultContacts = [];
  List<EmergencyContact> _personalContacts = [];
  List<EvacuationCenter> _defaultCenters = [];
  List<EvacuationCenter> _customCenters = [];
  HouseholdEmergencyPlan _emergencyPlan = HouseholdEmergencyPlan();

  String _selectedCity = 'All';
  FacilityType? _selectedFacilityType;
  bool _onlyOpenFacilities = false;
  String _shelterSearchQuery = '';
  bool _isLoading = true;

  // GPS state (defaults to Paco, Manila reference until live GPS is fetched)
  double _userLat = 14.5822;
  double _userLng = 120.9882;
  bool _hasLiveGps = false;
  bool _isLocating = false;
  double? _gpsAccuracyMeters;

  void Function(Map<String, dynamic> planMap)? onPlanSaved;
  void Function(Map<String, dynamic> shelterMap)? onShelterAdded;
  void Function(String shelterId)? onShelterDeleted;
  Future<List<Map<String, dynamic>>> Function()? publicSheltersFetcher;
  bool _isRefreshingShelters = false;

  bool get isRefreshingShelters => _isRefreshingShelters;

  EmergencyProvider() {
    _defaultContacts = getDefaultEmergencyContacts();
    _defaultCenters = getDefaultEvacuationCenters();
    _loadAllData();
  }

  bool get isLoading => _isLoading;
  String get selectedCity => _selectedCity;
  FacilityType? get selectedFacilityType => _selectedFacilityType;
  bool get onlyOpenFacilities => _onlyOpenFacilities;
  String get shelterSearchQuery => _shelterSearchQuery;
  HouseholdEmergencyPlan get emergencyPlan => _emergencyPlan;

  double get userLat => _userLat;
  double get userLng => _userLng;
  bool get hasLiveGps => _hasLiveGps;
  bool get isLocating => _isLocating;
  double? get gpsAccuracyMeters => _gpsAccuracyMeters;

  List<EmergencyContact> get allContacts =>
      [..._defaultContacts, ..._personalContacts];
  List<EmergencyContact> get defaultContacts =>
      List.unmodifiable(_defaultContacts);
  List<EmergencyContact> get personalContacts =>
      List.unmodifiable(_personalContacts);

  List<EvacuationCenter> get allEvacuationCenters =>
      [..._customCenters, ..._defaultCenters];

  List<String> get availableCities {
    return ['All', ...manilaDistrictFilters.keys];
  }

  List<EvacuationCenter> _exactDistrictMatches() {
    final district = manilaDistrictFilters[_selectedCity];
    final query = _shelterSearchQuery.trim().toLowerCase();
    return allEvacuationCenters.where((center) {
      if (_selectedCity != 'All') {
        if (district != null) {
          final hay =
              '${center.name} ${center.address} ${center.city} ${center.facilities}'
                  .toLowerCase();
          final matchesDistrict =
              district.keywords.any((kw) => hay.contains(kw));
          if (!matchesDistrict) return false;
        } else if (center.city != _selectedCity) {
          return false;
        }
      }
      if (_selectedFacilityType != null &&
          center.facilityType != _selectedFacilityType) {
        return false;
      }
      if (_onlyOpenFacilities && !center.isOpen) {
        return false;
      }
      if (query.isNotEmpty) {
        final searchHay =
            '${center.name} ${center.address} ${center.city} ${center.facilities} ${center.contactPerson} ${center.contactNumber}'
                .toLowerCase();
        if (!searchHay.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  /// True when a selected Manila district has 0 exact in-border matches for the chosen
  /// category (e.g. a district without a city hospital or major shelter) and we fall back
  /// to showing the 3 closest serving City of Manila facilities instead of an empty list.
  bool get isUsingNearestDistrictFallback {
    if (_selectedCity == 'All') return false;
    if (_shelterSearchQuery.trim().isNotEmpty) return false;
    final district = manilaDistrictFilters[_selectedCity];
    if (district == null) return false;
    if (_exactDistrictMatches().isNotEmpty) return false;
    return allEvacuationCenters.any((center) {
      if (_selectedFacilityType != null &&
          center.facilityType != _selectedFacilityType) {
        return false;
      }
      if (_onlyOpenFacilities && !center.isOpen) return false;
      return true;
    });
  }

  /// Returns facilities sorted by nearest Haversine distance from current GPS
  /// (or nearest 3 City of Manila serving facilities when a district lacks that category).
  List<EvacuationCenter> get filteredEvacuationCenters {
    final base = _exactDistrictMatches();
    if (base.isEmpty &&
        _selectedCity != 'All' &&
        _shelterSearchQuery.trim().isEmpty) {
      final district = manilaDistrictFilters[_selectedCity];
      if (district != null) {
        final nearbyManila = allEvacuationCenters.where((center) {
          if (_selectedFacilityType != null &&
              center.facilityType != _selectedFacilityType) {
            return false;
          }
          if (_onlyOpenFacilities && !center.isOpen) return false;
          return true;
        }).toList();
        nearbyManila.sort((a, b) {
          final distA = LocationService.distanceInKm(
            district.lat,
            district.lng,
            a.latitude,
            a.longitude,
          );
          final distB = LocationService.distanceInKm(
            district.lat,
            district.lng,
            b.latitude,
            b.longitude,
          );
          return distA.compareTo(distB);
        });
        return nearbyManila.take(3).toList();
      }
    }

    final sorted = List<EvacuationCenter>.from(base);
    sorted.sort((a, b) {
      final distA =
          LocationService.distanceInKm(_userLat, _userLng, a.latitude, a.longitude);
      final distB =
          LocationService.distanceInKm(_userLat, _userLng, b.latitude, b.longitude);
      return distA.compareTo(distB);
    });
    return sorted;
  }

  double distanceToCenterKm(EvacuationCenter center) {
    return LocationService.distanceInKm(
        _userLat, _userLng, center.latitude, center.longitude);
  }

  String bearingToCenter(EvacuationCenter center) {
    return LocationService.bearingTo(
            _userLat, _userLng, center.latitude, center.longitude)
        .cardinal;
  }

  void setSelectedCity(String city) {
    _selectedCity = city;
    notifyListeners();
  }

  void setSelectedFacilityType(FacilityType? type) {
    _selectedFacilityType = type;
    notifyListeners();
  }

  void setOnlyOpenFacilities(bool onlyOpen) {
    _onlyOpenFacilities = onlyOpen;
    notifyListeners();
  }

  void setShelterSearchQuery(String query) {
    _shelterSearchQuery = query;
    notifyListeners();
  }

  Future<void> _loadAllData() async {
    _isLoading = true;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();

      // Load personal contacts
      final contactsJson = prefs.getString(_personalContactsKey);
      if (contactsJson != null && contactsJson.isNotEmpty) {
        final List<dynamic> decoded = json.decode(contactsJson);
        _personalContacts =
            decoded.map((c) => EmergencyContact.fromMap(c)).toList();
      }

      // Load emergency plan
      final planJson = prefs.getString(_emergencyPlanKey);
      if (planJson != null && planJson.isNotEmpty) {
        _emergencyPlan = HouseholdEmergencyPlan.fromJson(planJson);
      }

      // Load custom shelters
      final sheltersJson = prefs.getString(_customSheltersKey);
      if (sheltersJson != null && sheltersJson.isNotEmpty) {
        final List<dynamic> decodedShelters = json.decode(sheltersJson);
        _customCenters = decodedShelters
            .map((s) => EvacuationCenter(
                  id: s['id'] ?? '',
                  name: s['name'] ?? '',
                  address: s['address'] ?? '',
                  city: s['city'] ?? 'Local',
                  latitude: (s['latitude'] ?? 14.5822).toDouble(),
                  longitude: (s['longitude'] ?? 120.9882).toDouble(),
                  contactPerson: s['contactPerson'] ?? 'Barangay Officer',
                  contactNumber: s['contactNumber'] ?? '911',
                  capacityPeople: s['capacityPeople'] ?? 500,
                  currentOccupancy: (s['currentOccupancy'] as num?)?.toInt() ?? 0,
                  isOpen: s['isOpen'] ?? true,
                  facilities: s['facilities'] ?? 'Community Shelter',
                ))
            .toList();
      }

      // Load cached live official Manila shelter status (Open/Standby & occupancy)
      final cachedOfficialJson = prefs.getString(_officialSheltersCacheKey);
      if (cachedOfficialJson != null && cachedOfficialJson.isNotEmpty) {
        final List<dynamic> decodedOfficial = json.decode(cachedOfficialJson);
        final cachedList = decodedOfficial
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (cachedList.isNotEmpty) {
          _applyOfficialShelterRecords(cachedList);
        }
      }
    } catch (e) {
      debugPrint('Error loading emergency data: $e');
    }

    _isLoading = false;
    notifyListeners();
  }

  void _applyOfficialShelterRecords(List<Map<String, dynamic>> officialMaps) {
    final existingById = {for (final c in _defaultCenters) c.id: c};
    final nonShelterFacilities = _defaultCenters
        .where((c) => c.facilityType != FacilityType.evacuationShelter)
        .toList();

    final nextOfficialShelters = <EvacuationCenter>[];
    for (final s in officialMaps) {
      final id = (s['id'] ?? '').toString();
      if (id.isEmpty || id == 'eac_campus_reference') continue;
      final city = (s['city'] ?? 'Manila').toString();
      if (city.trim().toLowerCase() != 'manila') continue;
      final existing = existingById[id];
      nextOfficialShelters.add(
        EvacuationCenter(
          id: id,
          name: (s['name'] ?? '').toString(),
          address: (s['address'] ?? '').toString(),
          city: city,
          latitude: (s['latitude'] as num?)?.toDouble() ?? 14.5822,
          longitude: (s['longitude'] as num?)?.toDouble() ?? 120.9882,
          contactPerson: (s['contactPerson'] ?? 'Manila DRRMO').toString(),
          contactNumber: (s['contactNumber'] ?? '(02) 8568-6909').toString(),
          capacityPeople: (s['capacityPeople'] as num?)?.toInt() ?? 500,
          currentOccupancy:
              ((s['currentOccupancy'] as num?)?.toInt() ?? 0).clamp(0, 100000),
          isOpen: s['isOpen'] == null ? true : s['isOpen'] == true,
          facilities: (s['facilities'] ?? '').toString(),
          facilityType:
              existing?.facilityType ?? FacilityType.evacuationShelter,
        ),
      );
    }

    if (nextOfficialShelters.isNotEmpty) {
      _defaultCenters = [...nextOfficialShelters, ...nonShelterFacilities];
    }
  }

  Future<bool> refreshPublicShelters() async {
    if (publicSheltersFetcher == null || _isRefreshingShelters) return false;
    _isRefreshingShelters = true;
    notifyListeners();
    try {
      final remote = await publicSheltersFetcher!();
      if (remote.isNotEmpty) {
        await applyRemoteShelters(remote);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _isRefreshingShelters = false;
      notifyListeners();
    }
  }

  Future<void> _savePersonalContacts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString =
          json.encode(_personalContacts.map((c) => c.toMap()).toList());
      await prefs.setString(_personalContactsKey, jsonString);
    } catch (e) {
      debugPrint('Error saving personal contacts: $e');
    }
  }

  Future<void> saveEmergencyPlan(HouseholdEmergencyPlan plan) async {
    final mergedPlan = plan.copyWith(
      personalContacts: List<EmergencyContact>.from(_personalContacts),
      lastUpdated: plan.lastUpdated,
    );
    _emergencyPlan = mergedPlan;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_emergencyPlanKey, mergedPlan.toJson());
    } catch (e) {
      debugPrint('Error saving emergency plan: $e');
    }
    onPlanSaved?.call(mergedPlan.toMap());
  }

  Future<void> applyRemotePlan(
    Map<String, dynamic> planMap, {
    bool forceReplace = false,
  }) async {
    final remote = HouseholdEmergencyPlan.fromMap(planMap);
    final hasRemoteContactsKey = planMap.containsKey('personalContacts');
    if (forceReplace ||
        !remote.lastUpdated.isBefore(_emergencyPlan.lastUpdated) ||
        (_emergencyPlan.homeAddress.isEmpty && remote.homeAddress.isNotEmpty)) {
      if (forceReplace) {
        _personalContacts = List<EmergencyContact>.from(remote.personalContacts);
        await _savePersonalContacts();
      } else if (hasRemoteContactsKey) {
        final mergedById = <String, EmergencyContact>{
          for (final c in _personalContacts) c.id: c,
        };
        for (final c in remote.personalContacts) {
          mergedById[c.id] = c;
        }
        _personalContacts = mergedById.values.toList();
        await _savePersonalContacts();
      }
      _emergencyPlan = remote.copyWith(
        personalContacts: List<EmergencyContact>.from(_personalContacts),
        lastUpdated: remote.lastUpdated,
      );
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_emergencyPlanKey, _emergencyPlan.toJson());
      } catch (_) {}
      notifyListeners();
    }
  }

  /// Resets local household plan, personal contacts & custom shelters cleanly on Sign Out (cloud data stays safe).
  Future<void> resetLocalSession() async {
    _emergencyPlan = HouseholdEmergencyPlan();
    _customCenters = [];
    _personalContacts = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_emergencyPlanKey);
      await prefs.remove(_customSheltersKey);
      await prefs.remove(_personalContactsKey);
    } catch (_) {}
    notifyListeners();
  }

  bool isCustomCenter(String id) => _customCenters.any((c) => c.id == id);

  Future<void> removeCustomEvacuationCenter(String id) async {
    final removed = _customCenters.any((c) => c.id == id);
    if (!removed) return;
    _customCenters.removeWhere((c) => c.id == id);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _customCenters
          .map((c) => {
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
              })
          .toList();
      await prefs.setString(_customSheltersKey, json.encode(list));
    } catch (e) {
      debugPrint('Error removing custom shelter: $e');
    }
    onShelterDeleted?.call(id);
  }

  Future<void> addCustomEvacuationCenter(EvacuationCenter center) async {
    final normalizedId = center.id.startsWith('custom_')
        ? center.id
        : 'custom_${center.id}';
    final safeCenter = normalizedId == center.id
        ? center
        : EvacuationCenter(
            id: normalizedId,
            name: center.name,
            address: center.address,
            city: center.city,
            latitude: center.latitude,
            longitude: center.longitude,
            contactPerson: center.contactPerson,
            contactNumber: center.contactNumber,
            capacityPeople: center.capacityPeople,
            isOpen: center.isOpen,
            facilities: center.facilities,
            facilityType: center.facilityType,
          );
    _customCenters.insert(0, safeCenter);
    notifyListeners();
    final centerMap = {
      'id': safeCenter.id,
      'name': safeCenter.name,
      'address': safeCenter.address,
      'city': safeCenter.city,
      'latitude': safeCenter.latitude,
      'longitude': safeCenter.longitude,
      'contactPerson': safeCenter.contactPerson,
      'contactNumber': safeCenter.contactNumber,
      'capacityPeople': safeCenter.capacityPeople,
      'isOpen': safeCenter.isOpen,
      'facilities': safeCenter.facilities,
    };
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _customCenters
          .map((c) => {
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
              })
          .toList();
      await prefs.setString(_customSheltersKey, json.encode(list));
    } catch (e) {
      debugPrint('Error saving custom shelter: $e');
    }
    onShelterAdded?.call(centerMap);
  }

  Future<void> applyRemoteShelters(List<Map<String, dynamic>> shelters) async {
    if (shelters.isEmpty) return;

    final officialMaps = <Map<String, dynamic>>[];
    final customList = <EvacuationCenter>[];

    for (final s in shelters) {
      if (s['isOfficial'] == true) {
        officialMaps.add(s);
      } else {
        customList.add(
          EvacuationCenter(
            id: (s['id'] ?? '').toString(),
            name: (s['name'] ?? '').toString(),
            address: (s['address'] ?? '').toString(),
            city: (s['city'] ?? 'Manila').toString(),
            latitude: (s['latitude'] as num?)?.toDouble() ?? 14.5822,
            longitude: (s['longitude'] as num?)?.toDouble() ?? 120.9882,
            contactPerson: (s['contactPerson'] ?? 'DRRMO Officer').toString(),
            contactNumber: (s['contactNumber'] ?? '911').toString(),
            capacityPeople: (s['capacityPeople'] as num?)?.toInt() ?? 500,
            currentOccupancy:
                ((s['currentOccupancy'] as num?)?.toInt() ?? 0).clamp(0, 100000),
            isOpen: s['isOpen'] == null ? true : s['isOpen'] == true,
            facilities: (s['facilities'] ?? '').toString(),
          ),
        );
      }
    }

    if (officialMaps.isNotEmpty) {
      _applyOfficialShelterRecords(officialMaps);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _officialSheltersCacheKey,
          json.encode(officialMaps),
        );
      } catch (_) {}
    }
    if (customList.isNotEmpty) {
      final merged = {for (final c in _customCenters) c.id: c};
      for (final c in customList) {
        merged[c.id] = c;
      }
      _customCenters = merged.values.toList();
      try {
        final prefs = await SharedPreferences.getInstance();
        final list = _customCenters
            .map((c) => {
                  'id': c.id,
                  'name': c.name,
                  'address': c.address,
                  'city': c.city,
                  'latitude': c.latitude,
                  'longitude': c.longitude,
                  'contactPerson': c.contactPerson,
                  'contactNumber': c.contactNumber,
                  'capacityPeople': c.capacityPeople,
                  'currentOccupancy': c.currentOccupancy,
                  'isOpen': c.isOpen,
                  'facilities': c.facilities,
                })
            .toList();
        await prefs.setString(_customSheltersKey, json.encode(list));
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<bool> detectLiveGps() async {
    _isLocating = true;
    notifyListeners();

    final pos = await LocationService.getCurrentPosition();
    _isLocating = false;

    if (pos != null) {
      _userLat = pos.lat;
      _userLng = pos.lng;
      _gpsAccuracyMeters = pos.accuracy;
      _hasLiveGps = true;
      notifyListeners();
      return true;
    }

    notifyListeners();
    return false;
  }

  void setManualLocation(double lat, double lng) {
    _userLat = lat;
    _userLng = lng;
    _hasLiveGps = false;
    notifyListeners();
  }

  void addPersonalContact(EmergencyContact contact) {
    _personalContacts.add(contact);
    _savePersonalContacts();
    _syncPlanWithPersonalContacts();
    notifyListeners();
  }

  void removePersonalContact(String id) {
    _personalContacts.removeWhere((c) => c.id == id);
    _savePersonalContacts();
    _syncPlanWithPersonalContacts();
    notifyListeners();
  }

  void _syncPlanWithPersonalContacts() {
    _emergencyPlan = _emergencyPlan.copyWith(
      personalContacts: List<EmergencyContact>.from(_personalContacts),
    );
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(_emergencyPlanKey, _emergencyPlan.toJson());
    }).catchError((_) {});
    onPlanSaved?.call(_emergencyPlan.toMap());
  }

  /// Launch phone dialer directly (Works offline via native cellular telecommunications)
  Future<bool> makePhoneCall(String phoneNumber) async {
    final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanNumber.isEmpty) return false;
    final Uri callUri = Uri(scheme: 'tel', path: cleanNumber);
    try {
      if (kIsWeb) {
        // Call launchUrl immediately without an async canLaunchUrl gap so
        // iOS Safari / standalone PWAs preserve the user tap gesture.
        return await launchUrl(callUri, webOnlyWindowName: '_self');
      }
      if (await canLaunchUrl(callUri)) {
        return await launchUrl(callUri);
      }
    } catch (e) {
      debugPrint('Cannot launch dialer: $e');
    }
    return false;
  }

  /// Send emergency SMS broadcast beacon with location info
  Future<bool> sendEmergencySms({
    required String phoneNumber,
    required String message,
  }) async {
    final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanNumber.isEmpty) return false;
    // Use %20 encoding (not '+') so Android/iOS SMS apps render clean spaces.
    // iOS Messages expects '&body=' when a recipient is present; Android uses '?body='.
    final encodedBody = Uri.encodeComponent(message);
    final bool useIosSeparator = (kIsWeb && isIosBrowser()) ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
    final String separator = useIosSeparator ? '&' : '?';
    final Uri smsUri =
        Uri.parse('sms:$cleanNumber${separator}body=$encodedBody');
    try {
      if (kIsWeb) {
        return await launchUrl(smsUri, webOnlyWindowName: '_self');
      }
      if (await canLaunchUrl(smsUri)) {
        return await launchUrl(smsUri);
      }
    } catch (e) {
      debugPrint('Cannot launch SMS: $e');
    }
    return false;
  }

  /// Open coordinates in Maps app or browser
  Future<bool> openMapLocation(double lat, double lng, String label) async {
    final Uri mapUri =
        Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    try {
      if (await canLaunchUrl(mapUri)) {
        return await launchUrl(mapUri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Cannot launch maps: $e');
    }
    return false;
  }
}
