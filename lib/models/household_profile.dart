import 'dart:convert';

enum KitBudgetTier {
  budget,
  standard,
  comprehensive;

  String localizedName(bool isFil) {
    switch (this) {
      case KitBudgetTier.budget:
        return isFil ? 'Tipid (Budget-Saver)' : 'Budget-Saver';
      case KitBudgetTier.standard:
        return isFil ? 'Karaniwan (Standard)' : 'Standard';
      case KitBudgetTier.comprehensive:
        return isFil ? 'Kumpleto (Comprehensive)' : 'Comprehensive';
    }
  }

  String shortBadge(bool isFil) {
    switch (this) {
      case KitBudgetTier.budget:
        return isFil ? 'Tipid' : 'Budget';
      case KitBudgetTier.standard:
        return 'Standard';
      case KitBudgetTier.comprehensive:
        return isFil ? 'Kumpleto' : 'Full';
    }
  }

  String incomeBracket(bool isFil) {
    switch (this) {
      case KitBudgetTier.budget:
        return isFil
            ? 'Mas mababa sa ₱15,000 / buwan'
            : 'Under ₱15,000 / month';
      case KitBudgetTier.standard:
        return isFil
            ? '₱15,000 – ₱45,000 / buwan'
            : '₱15,000 – ₱45,000 / month';
      case KitBudgetTier.comprehensive:
        return isFil
            ? 'Higit sa ₱45,000 / buwan'
            : 'Above ₱45,000 / month';
    }
  }

  String description(bool isFil) {
    switch (this) {
      case KitBudgetTier.budget:
        return isFil
            ? 'Mga abot-kayang suplay sa palengke/sari-sari, refill na tubig, at mga libreng opsyon sa barangay.'
            : 'Affordable palengke & sari-sari basics, refillable water jugs, and zero-cost home swaps.';
      case KitBudgetTier.standard:
        return isFil
            ? 'Balanse at kumpletong 72-oras na Manila DRRMO emergency kit para sa pamilya.'
            : 'Balanced 72-hour Manila DRRMO household emergency kit with reliable everyday brands.';
      case KitBudgetTier.comprehensive:
        return isFil
            ? 'Pinahabang 72-oras+ kit na may hand-crank solar radio, waterproof gear, at mas malaking backup.'
            : 'Extended 72-hour+ kit with solar/hand-crank radio, high-capacity powerbank, and heavy-duty gear.';
    }
  }

  static KitBudgetTier fromString(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    for (final tier in KitBudgetTier.values) {
      if (tier.name == v) return tier;
    }
    return KitBudgetTier.standard;
  }
}

class HouseholdProfile {
  final int adults;
  final int children;
  final int infants;
  final int seniors;
  final int pets;
  final bool isFloodProne;
  final bool isEarthquakeZone;
  final bool hasChronicMedicalNeeds;
  final KitBudgetTier budgetTier;

  const HouseholdProfile({
    this.adults = 2,
    this.children = 0,
    this.infants = 0,
    this.seniors = 0,
    this.pets = 0,
    this.isFloodProne = true,
    this.isEarthquakeZone = true,
    this.hasChronicMedicalNeeds = false,
    this.budgetTier = KitBudgetTier.standard,
  });

  int get totalPeople => (adults + children + infants + seniors).clamp(1, 50);

  HouseholdProfile copyWith({
    int? adults,
    int? children,
    int? infants,
    int? seniors,
    int? pets,
    bool? isFloodProne,
    bool? isEarthquakeZone,
    bool? hasChronicMedicalNeeds,
    KitBudgetTier? budgetTier,
  }) {
    return HouseholdProfile(
      adults: adults ?? this.adults,
      children: children ?? this.children,
      infants: infants ?? this.infants,
      seniors: seniors ?? this.seniors,
      pets: pets ?? this.pets,
      isFloodProne: isFloodProne ?? this.isFloodProne,
      isEarthquakeZone: isEarthquakeZone ?? this.isEarthquakeZone,
      hasChronicMedicalNeeds:
          hasChronicMedicalNeeds ?? this.hasChronicMedicalNeeds,
      budgetTier: budgetTier ?? this.budgetTier,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'adults': adults,
      'children': children,
      'infants': infants,
      'seniors': seniors,
      'pets': pets,
      'isFloodProne': isFloodProne,
      'isEarthquakeZone': isEarthquakeZone,
      'hasChronicMedicalNeeds': hasChronicMedicalNeeds,
      'budgetTier': budgetTier.name,
    };
  }

  factory HouseholdProfile.fromMap(Map<String, dynamic> map) {
    return HouseholdProfile(
      adults: map['adults'] ?? 2,
      children: map['children'] ?? 0,
      infants: map['infants'] ?? 0,
      seniors: map['seniors'] ?? 0,
      pets: map['pets'] ?? 0,
      isFloodProne: map['isFloodProne'] ?? true,
      isEarthquakeZone: map['isEarthquakeZone'] ?? true,
      hasChronicMedicalNeeds: map['hasChronicMedicalNeeds'] ?? false,
      budgetTier: KitBudgetTier.fromString(map['budgetTier']?.toString()),
    );
  }

  String toJson() => json.encode(toMap());

  factory HouseholdProfile.fromJson(String source) =>
      HouseholdProfile.fromMap(json.decode(source));
}
