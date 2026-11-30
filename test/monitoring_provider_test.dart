import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:life_checkpoint/data/disaster_data.dart';
import 'package:life_checkpoint/models/disaster_protocol.dart';
import 'package:life_checkpoint/providers/monitoring_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  MonitoringProvider createIsolatedProvider({
    Map<String, dynamic>? weatherMap,
    List<Map<String, dynamic>>? earthquakes,
    List<Map<String, dynamic>>? advisories,
    List<Map<String, dynamic>>? floodCorridors,
  }) {
    final mon = MonitoringProvider();
    addTearDown(mon.dispose);
    mon.telemetryProxyFetcher = (_, __) async => {
          'weather': weatherMap ??
              const WeatherSnapshot(
                temperatureC: 30.0,
                apparentTemperatureC: 33.0,
                humidityPct: 70,
                windSpeedKmh: 12.0,
                precipitationMm: 0.0,
                rainChance6hPct: 10,
                rainExpected6hMm: 0.0,
                weatherCode: 1,
                conditionText: 'Partly Cloudy',
              ).toMap(),
          'earthquakes': earthquakes ?? [],
        };
    mon.advisoriesFetcher = () async => advisories ?? [];
    mon.floodCorridorsFetcher = () async =>
        floodCorridors ??
        getDefaultManilaFloodCorridors().map((c) => c.toMap()).toList();
    return mon;
  }

  group('MonitoringProvider hazard thresholds & flood corridors', () {
    test('PAGASA Danger Heat Index (>= 42C) triggers isHeatDanger and isHazardActive', () async {
      final mon = createIsolatedProvider(
        weatherMap: const WeatherSnapshot(
          temperatureC: 37.0,
          apparentTemperatureC: 43.0,
          humidityPct: 68,
          windSpeedKmh: 10.0,
          precipitationMm: 0.0,
          weatherCode: 0,
          conditionText: 'Clear Sky',
        ).toMap(),
      );

      await mon.refreshLiveFeeds();
      expect(mon.isHeatDanger, isTrue);
      expect(mon.isHazardActive, isTrue);
      expect(mon.currentThreatLevel, 'DANGER HEAT INDEX');
      expect(mon.friendlyStatusLabel(false), contains('Heat Index'));
      expect(mon.friendlyStatusLabel(true), contains('Init'));
    });

    test('dynamic Manila flood corridor status updates flood risk, hazard alert, and offline cache', () async {
      final mon = createIsolatedProvider(
        floodCorridors: [
          {
            'id': 'manila_espana_dapitan',
            'corridor': 'España Blvd & Dapitan St.',
            'district': 'Sampaloc',
            'nearestShelter': 'Dapitan Sports Complex',
            'status': 'impassable',
            'notes': 'Waist-deep floodwaters; impassable to all vehicles.',
            'updatedBy': 'Manila DRRMO',
          },
        ],
      );

      await mon.refreshLiveFeeds();
      expect(mon.floodCorridors.length, 1);
      expect(mon.floodCorridors.first.isFlooded, isTrue);
      expect(mon.floodCorridors.first.isSevere, isTrue);
      expect(mon.floodCorridors.first.localizedStatusLabel(false), 'Not Passable');
      expect(mon.floodCorridors.first.localizedStatusLabel(true), 'Hindi Madaanan');
      expect(mon.isFloodRiskElevated, isTrue);
      expect(mon.hasImpassableCorridor, isTrue);
      expect(mon.isHazardActive, isTrue);
      expect(mon.currentThreatLevel, 'FLOODED CORRIDOR ALERT');
      expect(mon.friendlyStatusLabel(false), contains('Not Passable'));

      // Verify offline cache restores flood corridor status on fresh provider
      final mon2 = MonitoringProvider();
      addTearDown(mon2.dispose);
      mon2.telemetryProxyFetcher = (_, __) async => {
            'weather': mon.weather!.toMap(),
            'earthquakes': [],
          };
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(
        mon2.floodCorridors.any((c) => c.id == 'manila_espana_dapitan' && c.status == 'impassable'),
        isTrue,
      );
    });

    test('significant Manila earthquake activates hazard while minor/distant quake stays clear', () async {
      final quietMon = createIsolatedProvider(
        earthquakes: [
          {
            'id': 'far_quake',
            'magnitude': 4.6,
            'place': 'Mindanao Offshore',
            'time': DateTime.now().toIso8601String(),
            'depthKm': 35.0,
            'latitude': 7.1,
            'longitude': 125.6,
          },
        ],
      );
      await quietMon.refreshLiveFeeds();
      expect(quietMon.isHazardActive, isFalse);
      expect(quietMon.currentThreatLevel, 'All Clear');

      final strongMon = createIsolatedProvider(
        earthquakes: [
          {
            'id': 'near_manila_quake',
            'magnitude': 5.9,
            'place': 'Batangas — Luzon',
            'time': DateTime.now().toIso8601String(),
            'depthKm': 12.0,
            'latitude': 13.85,
            'longitude': 120.95,
          },
        ],
      );
      await strongMon.refreshLiveFeeds();
      expect(strongMon.isHazardActive, isTrue);
      expect(strongMon.currentThreatLevel, 'SIGNIFICANT SEISMIC ACTIVITY');
    });

    test('applyRemoteCheckins deduplicates near-simultaneous entries and preserves DRRM acknowledgement', () async {
      final mon = createIsolatedProvider();
      await mon.refreshLiveFeeds();

      await mon.addSafetyCheckIn(
        'NEED ASSISTANCE',
        'Floodwater entering ground floor',
        authorName: 'Ana',
      );
      expect(mon.safetyLog.length, 1);

      final localTs = mon.safetyLog.first['timestamp']!;
      await mon.applyRemoteCheckins([
        {
          'id': 'remote-uuid-1',
          'status': 'NEED ASSISTANCE',
          'note': 'Floodwater entering ground floor',
          'authorName': 'Ana',
          'timestamp': localTs,
          'acknowledgedAt': DateTime.now().toIso8601String(),
          'acknowledgedBy': 'Manila DRRMO Officer',
        },
        {
          'id': 'remote-uuid-2',
          'status': 'SAFE',
          'note': 'Arrived at Paco Arena',
          'authorName': 'Ben',
          'timestamp': DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
        },
      ]);

      expect(mon.safetyLog.length, 2);
      final sosEntry =
          mon.safetyLog.firstWhere((e) => e['status'] == 'NEED ASSISTANCE');
      expect(sosEntry['acknowledgedBy'], 'Manila DRRMO Officer');
    });

    test('offline/network failure (null advisories) preserves cached DRRM advisories instead of wiping them', () async {
      final mon = createIsolatedProvider(
        advisories: [
          {
            'id': 'adv-manila-001',
            'title': 'Critical Typhoon Signal #3',
            'message': 'Evacuate immediately to Rizal Memorial Sports Complex.',
            'severity': 'critical',
            'area': 'City of Manila',
            'authorName': 'Manila DRRMO',
            'createdAt': DateTime.now().toIso8601String(),
          },
        ],
      );

      await mon.refreshLiveFeeds();
      expect(mon.advisories.length, 1);
      expect(mon.advisories.first.id, 'adv-manila-001');
      expect(mon.isHazardActive, isTrue);

      // Simulate offline / failed fetch returning null -> must KEEP cached advisory intact
      mon.advisoriesFetcher = () async => null;
      await mon.refreshAdvisoriesOnly(notify: true, detectNew: true);
      expect(mon.advisories.length, 1);
      expect(mon.advisories.first.id, 'adv-manila-001');

      // Actual server HTTP 200 with empty list [] clears resolved advisories cleanly
      mon.advisoriesFetcher = () async => [];
      await mon.refreshAdvisoriesOnly(notify: true, detectNew: true);
      expect(mon.advisories, isEmpty);
    });
  });

  group('Bilingual Disaster Guides localization', () {
    test('all 6 disaster protocols provide distinct English and Tagalog content', () {
      final enGuides = getDefaultDisasterGuides(isFil: false);
      final filGuides = getDefaultDisasterGuides(isFil: true);

      expect(enGuides.length, 6);
      expect(filGuides.length, 6);

      for (int i = 0; i < enGuides.length; i++) {
        final en = enGuides[i];
        final fil = filGuides[i];
        expect(en.type, fil.type);
        expect(fil.overview, isNot(equals(en.overview)));
        expect(fil.beforeSteps.length, en.beforeSteps.length);
        expect(fil.duringSteps.length, en.duringSteps.length);
        expect(fil.afterSteps.length, en.afterSteps.length);
        expect(fil.type.localizedTitle(true), isNot(equals(en.type.localizedTitle(false))));
        expect(fil.type.localizedQuickTip(true), isNot(equals(en.type.localizedQuickTip(false))));
      }
    });
  });
}
