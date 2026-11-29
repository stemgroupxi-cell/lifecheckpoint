enum DisasterType {
  typhoon,
  earthquake,
  flood,
  fire,
  landslide,
  volcanicEruption,
}

extension DisasterTypeExtension on DisasterType {
  String get title {
    switch (this) {
      case DisasterType.typhoon:
        return 'Typhoon & Tropical Cyclone (Bagyo)';
      case DisasterType.earthquake:
        return 'Earthquake (Lindol)';
      case DisasterType.flood:
        return 'Flooding & Flashflood (Baha)';
      case DisasterType.fire:
        return 'Structural Fire (Sunog)';
      case DisasterType.landslide:
        return 'Landslide & Mudslide (Pagguho ng Lupa)';
      case DisasterType.volcanicEruption:
        return 'Volcanic Eruption (Pagputok ng Bulkan)';
    }
  }

  String get shortName {
    switch (this) {
      case DisasterType.typhoon:
        return 'Typhoon';
      case DisasterType.earthquake:
        return 'Earthquake';
      case DisasterType.flood:
        return 'Flood';
      case DisasterType.fire:
        return 'Fire';
      case DisasterType.landslide:
        return 'Landslide';
      case DisasterType.volcanicEruption:
        return 'Volcano';
    }
  }

  String get quickTip {
    switch (this) {
      case DisasterType.typhoon:
        return 'Secure roofs, charge devices, and know your LGU evacuation zone.';
      case DisasterType.earthquake:
        return 'Duck, Cover, and Hold! Stay away from glass and heavy objects.';
      case DisasterType.flood:
        return 'Evacuate before waters rise. Cut main electrical circuit breakers.';
      case DisasterType.fire:
        return 'Crawl low under smoke, feel doors before opening, get out and stay out!';
      case DisasterType.landslide:
        return 'Watch for soil cracks, tilting trees, or muddy water — move away from slopes immediately!';
      case DisasterType.volcanicEruption:
        return 'Wear N95 masks, protect eyes, and prepare for ashfall accumulation.';
    }
  }

  String localizedTitle(bool isFil) {
    if (!isFil) return title;
    switch (this) {
      case DisasterType.typhoon:
        return 'Bagyo (Typhoon & Tropical Cyclone)';
      case DisasterType.earthquake:
        return 'Lindol (Earthquake)';
      case DisasterType.flood:
        return 'Baha at Biglaang Pagbaha (Flooding)';
      case DisasterType.fire:
        return 'Sunog sa Gusali o Tahanan (Fire)';
      case DisasterType.landslide:
        return 'Pagguho ng Lupa (Landslide)';
      case DisasterType.volcanicEruption:
        return 'Pagputok ng Bulkan at Ashfall';
    }
  }

  String localizedShortName(bool isFil) {
    if (!isFil) return shortName;
    switch (this) {
      case DisasterType.typhoon:
        return 'Bagyo';
      case DisasterType.earthquake:
        return 'Lindol';
      case DisasterType.flood:
        return 'Baha';
      case DisasterType.fire:
        return 'Sunog';
      case DisasterType.landslide:
        return 'Pagguho';
      case DisasterType.volcanicEruption:
        return 'Bulkan';
    }
  }

  String localizedQuickTip(bool isFil) {
    if (!isFil) return quickTip;
    switch (this) {
      case DisasterType.typhoon:
        return 'Patibayin ang bubong, i-charge ang mga gadget, at alamin ang evacuation center sa Maynila.';
      case DisasterType.earthquake:
        return 'Duck, Cover, and Hold! Lumayo sa salamin at mabibigat na gamit.';
      case DisasterType.flood:
        return 'Lumikas bago tumaas ang baha. Patayin ang main electrical breaker.';
      case DisasterType.fire:
        return 'Gumapang nang mababa sa ilalim ng usok, pakiramdaman ang pinto bago buksan, at lumabas agad!';
      case DisasterType.landslide:
        return 'Magbantay sa bitak ng lupa, nakahilig na puno, o maputik na agos — lumayo agad sa dalisdis!';
      case DisasterType.volcanicEruption:
        return 'Magsuot ng N95 mask, protektahan ang mata, at maghanda sa pagbagsak ng abo (ashfall).';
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
