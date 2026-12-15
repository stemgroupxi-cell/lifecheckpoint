enum DisasterType {
  general,
  flood,
  fire,
  earthquake,
}

extension DisasterTypeExtension on DisasterType {
  String get title {
    switch (this) {
      case DisasterType.general:
        return 'General Emergency Readiness (Pangkalahatan)';
      case DisasterType.flood:
        return 'Flood & Typhoon (Baha at Bagyo)';
      case DisasterType.fire:
        return 'Structural Fire (Sunog)';
      case DisasterType.earthquake:
        return 'Earthquake (Lindol)';
    }
  }

  String get shortName {
    switch (this) {
      case DisasterType.general:
        return 'General';
      case DisasterType.flood:
        return 'Flood & Typhoon';
      case DisasterType.fire:
        return 'Fire';
      case DisasterType.earthquake:
        return 'Earthquake';
    }
  }

  String get quickTip {
    switch (this) {
      case DisasterType.general:
        return 'Keep your 72-hour Go-Bag near the exit, know your Manila shelter, and save emergency numbers offline.';
      case DisasterType.flood:
        return 'Evacuate before floodwaters rise. Cut main electrical breakers and never wade in rushing water.';
      case DisasterType.fire:
        return 'Crawl low under smoke, feel doors before opening, get out and stay out!';
      case DisasterType.earthquake:
        return 'Duck, Cover, and Hold! Stay away from glass and heavy objects.';
    }
  }

  String localizedTitle(bool isFil) {
    if (!isFil) return title;
    switch (this) {
      case DisasterType.general:
        return 'Pangkalahatang Kahandaan sa Sakuna';
      case DisasterType.flood:
        return 'Baha at Bagyo (Flood & Typhoon)';
      case DisasterType.fire:
        return 'Sunog sa Gusali o Tahanan (Fire)';
      case DisasterType.earthquake:
        return 'Lindol (Earthquake)';
    }
  }

  String localizedShortName(bool isFil) {
    if (!isFil) return shortName;
    switch (this) {
      case DisasterType.general:
        return 'Pangkalahatan';
      case DisasterType.flood:
        return 'Baha at Bagyo';
      case DisasterType.fire:
        return 'Sunog';
      case DisasterType.earthquake:
        return 'Lindol';
    }
  }

  String localizedQuickTip(bool isFil) {
    if (!isFil) return quickTip;
    switch (this) {
      case DisasterType.general:
        return 'Ilagay ang 72-oras na Go-Bag malapit sa pinto, alamin ang shelter sa Maynila, at i-save ang hotlines offline.';
      case DisasterType.flood:
        return 'Lumikas bago tumaas ang baha. Patayin ang main electrical breaker at huwag lumusong sa agos.';
      case DisasterType.fire:
        return 'Gumapang nang mababa sa ilalim ng usok, pakiramdaman ang pinto bago buksan, at lumabas agad!';
      case DisasterType.earthquake:
        return 'Duck, Cover, and Hold! Lumayo sa salamin at mabibigat na gamit.';
    }
  }
}

class DisasterGuide {
  final DisasterType type;
  final String overview;
  final List<String> beforeSteps;
  final List<String> duringSteps;
  final List<String> afterSteps;
  final List<String> essentialSupplies;

  const DisasterGuide({
    required this.type,
    required this.overview,
    required this.beforeSteps,
    required this.duringSteps,
    required this.afterSteps,
    required this.essentialSupplies,
  });
}
