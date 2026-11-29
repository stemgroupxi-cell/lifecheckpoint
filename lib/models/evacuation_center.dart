enum FacilityType {
  evacuationShelter,
  hospital,
  policeFire,
}

extension FacilityTypeExtension on FacilityType {
  String get displayName {
    switch (this) {
      case FacilityType.evacuationShelter:
        return 'Evacuation Center';
      case FacilityType.hospital:
        return 'Hospital / Medical';
      case FacilityType.policeFire:
        return 'Police & Fire Station';
    }
  }

  String get shortLabel {
    switch (this) {
      case FacilityType.evacuationShelter:
        return 'Shelters';
      case FacilityType.hospital:
        return 'Hospitals';
      case FacilityType.policeFire:
        return 'Police & Fire';
    }
  }

  static FacilityType fromString(String? value) {
    switch (value) {
      case 'hospital':
        return FacilityType.hospital;
      case 'policeFire':
        return FacilityType.policeFire;
      default:
        return FacilityType.evacuationShelter;
    }
  }
}

class EvacuationCenter {
  final String id;
  final String name;
  final String address;
  final String city;
  final double latitude;
  final double longitude;
  final String contactPerson;
  final String contactNumber;
  final int capacityPeople;
  final int currentOccupancy;
  final bool isOpen;
  final String facilities;
  final FacilityType facilityType;

  const EvacuationCenter({
    required this.id,
    required this.name,
    required this.address,
    required this.city,
    required this.latitude,
    required this.longitude,
    required this.contactPerson,
    required this.contactNumber,
    required this.capacityPeople,
    this.currentOccupancy = 0,
    this.isOpen = true,
    required this.facilities,
    this.facilityType = FacilityType.evacuationShelter,
  });

  double get occupancyRatio => capacityPeople > 0
      ? (currentOccupancy / capacityPeople).clamp(0.0, 1.0)
      : 0.0;

  int get occupancyPercent => (occupancyRatio * 100).round();

  bool get isFull => capacityPeople > 0 && currentOccupancy >= capacityPeople;

  bool get isNearlyFull =>
      capacityPeople > 0 && occupancyRatio >= 0.8 && !isFull;

  String occupancyStatusLabel(bool isFil) {
    if (!isOpen) return 'Standby';
    if (isFull) return isFil ? 'Puno Na' : 'Full';
    if (isNearlyFull) return isFil ? 'Halos Puno' : 'Nearly Full';
    if (occupancyRatio >= 0.5) return isFil ? 'Medyo Puno' : 'Filling Up';
    return isFil ? 'Maluwag' : 'Available';
  }
}
