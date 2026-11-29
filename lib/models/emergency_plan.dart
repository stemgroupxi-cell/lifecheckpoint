import 'dart:convert';
import 'emergency_contact.dart';

class FamilyMemberProfile {
  final String id;
  final String name;
  final String roleOrAge;
  final String bloodType;
  final String medicalConditions;

  const FamilyMemberProfile({
    required this.id,
    required this.name,
    this.roleOrAge = '',
    this.bloodType = 'Unknown',
    this.medicalConditions = 'None',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'roleOrAge': roleOrAge,
        'bloodType': bloodType,
        'medicalConditions': medicalConditions,
      };

  factory FamilyMemberProfile.fromMap(Map<String, dynamic> map) {
    return FamilyMemberProfile(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      roleOrAge: map['roleOrAge'] ?? '',
      bloodType: map['bloodType'] ?? 'Unknown',
      medicalConditions: map['medicalConditions'] ?? 'None',
    );
  }
}

class HouseholdEmergencyPlan {
  final String householdName;
  final String homeAddress;
  final String primaryMeetingPoint;
  final String secondaryEvacuationSite;
  final String goBagLocation;
  final String mainBreakerLocation;
  final String lpgValveLocation;
  final String waterValveLocation;
  final List<FamilyMemberProfile> members;
  final List<EmergencyContact> personalContacts;
  final DateTime lastUpdated;

  HouseholdEmergencyPlan({
    this.householdName = 'My Household',
    this.homeAddress = '',
    this.primaryMeetingPoint = 'Outside front gate / Barangay Covered Court',
    this.secondaryEvacuationSite = 'Rizal Memorial Sports Complex / Local School Shelter',
    this.goBagLocation = 'Hallway closet beside the main exit door',
    this.mainBreakerLocation = 'Near kitchen / utility panel',
    this.lpgValveLocation = 'Under kitchen counter stove',
    this.waterValveLocation = 'Front yard meter box',
    this.members = const [],
    this.personalContacts = const [],
    DateTime? lastUpdated,
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  HouseholdEmergencyPlan copyWith({
    String? householdName,
    String? homeAddress,
    String? primaryMeetingPoint,
    String? secondaryEvacuationSite,
    String? goBagLocation,
    String? mainBreakerLocation,
    String? lpgValveLocation,
    String? waterValveLocation,
    List<FamilyMemberProfile>? members,
    List<EmergencyContact>? personalContacts,
    DateTime? lastUpdated,
  }) {
    return HouseholdEmergencyPlan(
      householdName: householdName ?? this.householdName,
      homeAddress: homeAddress ?? this.homeAddress,
      primaryMeetingPoint: primaryMeetingPoint ?? this.primaryMeetingPoint,
      secondaryEvacuationSite:
          secondaryEvacuationSite ?? this.secondaryEvacuationSite,
      goBagLocation: goBagLocation ?? this.goBagLocation,
      mainBreakerLocation: mainBreakerLocation ?? this.mainBreakerLocation,
      lpgValveLocation: lpgValveLocation ?? this.lpgValveLocation,
      waterValveLocation: waterValveLocation ?? this.waterValveLocation,
      members: members ?? this.members,
      personalContacts: personalContacts ?? this.personalContacts,
      lastUpdated: lastUpdated ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'householdName': householdName,
        'homeAddress': homeAddress,
        'primaryMeetingPoint': primaryMeetingPoint,
        'secondaryEvacuationSite': secondaryEvacuationSite,
        'goBagLocation': goBagLocation,
        'mainBreakerLocation': mainBreakerLocation,
        'lpgValveLocation': lpgValveLocation,
        'waterValveLocation': waterValveLocation,
        'members': members.map((m) => m.toMap()).toList(),
        'personalContacts': personalContacts.map((c) => c.toMap()).toList(),
        'lastUpdated': lastUpdated.toIso8601String(),
      };

  factory HouseholdEmergencyPlan.fromMap(Map<String, dynamic> map) {
    final rawSecondary = (map['secondaryEvacuationSite'] ?? '').toString();
    final cleanedSecondary =
        rawSecondary.isEmpty || rawSecondary.contains('EAC Sports Gymnasium')
            ? 'Rizal Memorial Sports Complex / Local School Shelter'
            : rawSecondary;
    final rawContacts = map['personalContacts'];
    final parsedContacts = rawContacts is List
        ? rawContacts
            .whereType<Map>()
            .map((e) => EmergencyContact.fromMap(Map<String, dynamic>.from(e)))
            .toList()
        : <EmergencyContact>[];
    return HouseholdEmergencyPlan(
      householdName: map['householdName'] ?? 'My Household',
      homeAddress: map['homeAddress'] ?? '',
      primaryMeetingPoint: map['primaryMeetingPoint'] ??
          'Outside front gate / Barangay Covered Court',
      secondaryEvacuationSite: cleanedSecondary,
      goBagLocation: map['goBagLocation'] ??
          'Hallway closet beside the main exit door',
      mainBreakerLocation:
          map['mainBreakerLocation'] ?? 'Near kitchen / utility panel',
      lpgValveLocation:
          map['lpgValveLocation'] ?? 'Under kitchen counter stove',
      waterValveLocation: map['waterValveLocation'] ?? 'Front yard meter box',
      members: (map['members'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => FamilyMemberProfile.fromMap(Map<String, dynamic>.from(e)))
              .toList() ??
          [],
      personalContacts: parsedContacts,
      lastUpdated: map['lastUpdated'] != null
          ? DateTime.tryParse(map['lastUpdated'])
          : null,
    );
  }

  String toJson() => json.encode(toMap());

  factory HouseholdEmergencyPlan.fromJson(String source) =>
      HouseholdEmergencyPlan.fromMap(json.decode(source));
}
