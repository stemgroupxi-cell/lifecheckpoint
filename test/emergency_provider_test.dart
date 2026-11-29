import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:life_checkpoint/data/emergency_hotlines_data.dart';
import 'package:life_checkpoint/data/evacuation_centers_data.dart';
import 'package:life_checkpoint/models/emergency_contact.dart';
import 'package:life_checkpoint/models/emergency_plan.dart';
import 'package:life_checkpoint/models/evacuation_center.dart';
import 'package:life_checkpoint/providers/emergency_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<EmergencyProvider> createReadyEmergencyProvider() async {
    final provider = EmergencyProvider();
    for (int i = 0; i < 40 && provider.isLoading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return provider;
  }

  group('EvacuationCenter live occupancy helpers', () {
    test('computes ratio, percentage, full/nearly-full flags, and EN/FIL labels accurately', () {
      const openAvailable = EvacuationCenter(
        id: 's1',
        name: 'Shelter 1',
        address: 'Manila',
        city: 'Manila',
        latitude: 14.58,
        longitude: 120.98,
        contactPerson: 'DRRMO',
        contactNumber: '(02) 8568-6909',
        capacityPeople: 1000,
        currentOccupancy: 200,
        isOpen: true,
        facilities: 'Gym',
      );
      expect(openAvailable.occupancyRatio, closeTo(0.2, 0.001));
      expect(openAvailable.occupancyPercent, 20);
      expect(openAvailable.isNearlyFull, isFalse);
      expect(openAvailable.isFull, isFalse);
      expect(openAvailable.occupancyStatusLabel(false), 'Available');
      expect(openAvailable.occupancyStatusLabel(true), 'Maluwag');

      const nearlyFull = EvacuationCenter(
        id: 's2',
        name: 'Shelter 2',
        address: 'Manila',
        city: 'Manila',
        latitude: 14.58,
        longitude: 120.98,
        contactPerson: 'DRRMO',
        contactNumber: '(02) 8568-6909',
        capacityPeople: 1000,
        currentOccupancy: 850,
        isOpen: true,
        facilities: 'Gym',
      );
      expect(nearlyFull.isNearlyFull, isTrue);
      expect(nearlyFull.isFull, isFalse);
      expect(nearlyFull.occupancyStatusLabel(false), 'Nearly Full');
      expect(nearlyFull.occupancyStatusLabel(true), 'Halos Puno');

      const fullShelter = EvacuationCenter(
        id: 's3',
        name: 'Shelter 3',
        address: 'Manila',
        city: 'Manila',
        latitude: 14.58,
        longitude: 120.98,
        contactPerson: 'DRRMO',
        contactNumber: '(02) 8568-6909',
        capacityPeople: 500,
        currentOccupancy: 520,
        isOpen: true,
        facilities: 'Gym',
      );
      expect(fullShelter.isFull, isTrue);
      expect(fullShelter.occupancyRatio, 1.0);
      expect(fullShelter.occupancyPercent, 100);
      expect(fullShelter.occupancyStatusLabel(false), 'Full');
      expect(fullShelter.occupancyStatusLabel(true), 'Puno Na');

      const standbyShelter = EvacuationCenter(
        id: 's4',
        name: 'Standby Shelter',
        address: 'Manila',
        city: 'Manila',
        latitude: 14.58,
        longitude: 120.98,
        contactPerson: 'DRRMO',
        contactNumber: '(02) 8568-6909',
        capacityPeople: 500,
        currentOccupancy: 0,
        isOpen: false,
        facilities: 'Gym',
      );
      expect(standbyShelter.occupancyStatusLabel(false), 'Standby');
    });
  });

  group('EmergencyProvider public shelter refresh & personal contacts cloud-sync', () {
    test('refreshPublicShelters updates occupancy, reconciles deleted shelters, and keeps hospitals/police', () async {
      final emergency = await createReadyEmergencyProvider();
      final initialHospitalCount = emergency.allEvacuationCenters
          .where((c) => c.facilityType == FacilityType.hospital)
          .length;
      final initialPoliceFireCount = emergency.allEvacuationCenters
          .where((c) => c.facilityType == FacilityType.policeFire)
          .length;

      emergency.publicSheltersFetcher = () async => [
            {
              'id': 'manila_rizal_memorial',
              'name': 'Rizal Memorial Sports Complex (Official City Shelter)',
              'address': 'Pablo Ocampo Sr. St., Malate, Manila',
              'city': 'Manila',
              'latitude': 14.5633,
              'longitude': 120.9922,
              'contactPerson': 'Manila DRRMO',
              'contactNumber': '(02) 8568-6909',
              'capacityPeople': 3000,
              'currentOccupancy': 2450,
              'isOpen': true,
              'facilities': 'Arena & Medical Triage',
              'isOfficial': true,
            },
          ];

      final ok = await emergency.refreshPublicShelters();
      expect(ok, isTrue);

      final sheltersOnly = emergency.allEvacuationCenters
          .where((c) => c.facilityType == FacilityType.evacuationShelter)
          .toList();
      expect(sheltersOnly.length, 1);
      expect(sheltersOnly.single.id, 'manila_rizal_memorial');
      expect(sheltersOnly.single.currentOccupancy, 2450);

      // Built-in hospitals and MPD/BFP stations stay intact
      expect(
        emergency.allEvacuationCenters
            .where((c) => c.facilityType == FacilityType.hospital)
            .length,
        initialHospitalCount,
      );
      expect(
        emergency.allEvacuationCenters
            .where((c) => c.facilityType == FacilityType.policeFire)
            .length,
        initialPoliceFireCount,
      );
    });

    test('personal contacts sync via HouseholdEmergencyPlan and resetLocalSession wipes them cleanly', () async {
      final emergency = await createReadyEmergencyProvider();
      Map<String, dynamic>? lastSyncedPlan;
      emergency.onPlanSaved = (map) => lastSyncedPlan = map;

      final contact = EmergencyContact(
        id: 'pc_mama',
        name: 'Mama Elena',
        agencyOrRelationship: 'Mother',
        phoneNumber: '0917-555-1234',
        category: ContactCategory.familyAndPersonal,
      );
      emergency.addPersonalContact(contact);

      expect(emergency.personalContacts.length, 1);
      expect(lastSyncedPlan, isNotNull);
      expect((lastSyncedPlan!['personalContacts'] as List).length, 1);

      // Saving a new plan from EmergencyPlanScreen (which omits personalContacts) must preserve them
      await emergency.saveEmergencyPlan(
        HouseholdEmergencyPlan(
          householdName: 'Reyes Family',
          homeAddress: 'Paco, Manila',
        ),
      );
      expect(emergency.emergencyPlan.personalContacts.length, 1);
      expect(emergency.emergencyPlan.personalContacts.first.id, 'pc_mama');

      // Remote plan sync updates personalContacts cleanly
      await emergency.applyRemotePlan(
        {
          'householdName': 'Reyes Family',
          'homeAddress': 'Ermita, Manila',
          'lastUpdated': DateTime.now().add(const Duration(minutes: 1)).toIso8601String(),
          'personalContacts': [
            {
              'id': 'pc_tito',
              'name': 'Tito Marco',
              'agencyOrRelationship': 'Uncle',
              'phoneNumber': '0918-222-3333',
              'category': ContactCategory.familyAndPersonal.index,
            },
          ],
        },
        forceReplace: true,
      );
      expect(emergency.personalContacts.length, 1);
      expect(emergency.personalContacts.first.id, 'pc_tito');

      // resetLocalSession clears personal contacts from memory and storage
      await emergency.resetLocalSession();
      expect(emergency.personalContacts, isEmpty);
      expect(emergency.emergencyPlan.personalContacts, isEmpty);
    });
  });

  group('City of Manila hotline & directory integrity', () {
    test('all (02) Metro Manila landlines use valid NTC 8-digit format (no legacy 7-digit numbers)', () {
      final validManila8Digit = RegExp(r'^\(02\)\s\d{4}-\d{4}$');

      void checkNumber(String label, String numStr) {
        if (numStr.contains('(02)')) {
          expect(
            validManila8Digit.hasMatch(numStr.trim()),
            isTrue,
            reason: '$label has invalid/legacy Manila landline format: $numStr',
          );
        }
      }

      for (final c in getDefaultEmergencyContacts()) {
        checkNumber('${c.id} primary', c.phoneNumber);
        checkNumber('${c.id} alt', c.alternativeNumber);
        for (final sub in c.subHotlines) {
          checkNumber('${c.id}/${sub.label}', sub.number);
        }
      }

      for (final center in getDefaultEvacuationCenters()) {
        checkNumber('${center.id} contact', center.contactNumber);
      }
    });

    test('MPD Station 7 (J. Abad Santos) is present in both Hotlines and Nearby Map directory', () {
      final hotlines = getDefaultEmergencyContacts();
      final centers = getDefaultEvacuationCenters();

      expect(hotlines.any((c) => c.id == 'mpd_station_7'), isTrue);
      expect(centers.any((c) => c.id == 'police_mpd_station7'), isTrue);
    });
  });
}
