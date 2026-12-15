import '../models/kit_item.dart';

class ScannedKitProduct {
  final String barcode;
  final String nameEn;
  final String nameFil;
  final String? matchedItemId;
  final KitCategory category;
  final String unit;
  final int defaultTarget;
  final int? shelfLifeDays;
  final bool isExactMatch;
  final bool isPhilippineGs1;

  const ScannedKitProduct({
    required this.barcode,
    required this.nameEn,
    required this.nameFil,
    this.matchedItemId,
    required this.category,
    required this.unit,
    this.defaultTarget = 3,
    this.shelfLifeDays,
    this.isExactMatch = true,
    this.isPhilippineGs1 = true,
  });

  String localizedName(bool isFil) => isFil ? nameFil : nameEn;
}

class QuickPackPreset {
  final String labelEn;
  final String labelFil;
  final String matchedItemId;
  final KitCategory category;
  final String unit;
  final int addQty;
  final int? shelfLifeDays;
  final String sampleBarcode;

  const QuickPackPreset({
    required this.labelEn,
    required this.labelFil,
    required this.matchedItemId,
    required this.category,
    required this.unit,
    this.addQty = 1,
    this.shelfLifeDays,
    required this.sampleBarcode,
  });

  String localizedLabel(bool isFil) => isFil ? labelFil : labelEn;
}

/// 100% offline Philippine grocery & pharmacy barcode resolver + 1-tap quick-pack presets
/// for LifeCheckpoint Go-Bag inventory. Recognizes popular PH retail EAN-13 (480...) codes
/// and falls back cleanly for any scanned supermarket/pharmacy barcode.
class PhBarcodeCatalog {
  static const Map<String, ScannedKitProduct> _knownBarcodes = {
    // Bottled Drinking Water (PH brands)
    '4800016644801': ScannedKitProduct(
      barcode: '4800016644801',
      nameEn: 'Wilkins Distilled Water (1L)',
      nameFil: 'Wilkins Distilled Water (1L)',
      matchedItemId: 'water_bottles',
      category: KitCategory.waterAndFood,
      unit: 'liters',
      defaultTarget: 6,
      shelfLifeDays: 365,
    ),
    '4800361390804': ScannedKitProduct(
      barcode: '4800361390804',
      nameEn: 'Nature\'s Spring Purified Water (1L)',
      nameFil: 'Nature\'s Spring Purified Water (1L)',
      matchedItemId: 'water_bottles',
      category: KitCategory.waterAndFood,
      unit: 'liters',
      defaultTarget: 6,
      shelfLifeDays: 365,
    ),
    '4800016123108': ScannedKitProduct(
      barcode: '4800016123108',
      nameEn: 'Absolute Pure Distilled Water (1L)',
      nameFil: 'Absolute Pure Distilled Water (1L)',
      matchedItemId: 'water_bottles',
      category: KitCategory.waterAndFood,
      unit: 'liters',
      defaultTarget: 6,
      shelfLifeDays: 365,
    ),
    // Canned Goods (PH easy-open staples)
    '4800010075014': ScannedKitProduct(
      barcode: '4800010075014',
      nameEn: 'Century Tuna Flakes in Oil (Easy-Open)',
      nameFil: 'Century Tuna (Easy-Open Can)',
      matchedItemId: 'canned_goods',
      category: KitCategory.waterAndFood,
      unit: 'cans',
      defaultTarget: 6,
      shelfLifeDays: 540,
    ),
    '4800010075038': ScannedKitProduct(
      barcode: '4800010075038',
      nameEn: '555 Sardines in Tomato Sauce (Easy-Open)',
      nameFil: '555 Sardinas (Easy-Open Can)',
      matchedItemId: 'canned_goods',
      category: KitCategory.waterAndFood,
      unit: 'cans',
      defaultTarget: 6,
      shelfLifeDays: 540,
    ),
    '4807770270017': ScannedKitProduct(
      barcode: '4807770270017',
      nameEn: 'Mega Sardines Easy-Open (155g)',
      nameFil: 'Mega Sardinas Easy-Open (155g)',
      matchedItemId: 'canned_goods',
      category: KitCategory.waterAndFood,
      unit: 'cans',
      defaultTarget: 6,
      shelfLifeDays: 540,
    ),
    '4800010076011': ScannedKitProduct(
      barcode: '4800010076011',
      nameEn: 'Argentina Corned Beef (Easy-Open)',
      nameFil: 'Argentina Corned Beef (Easy-Open)',
      matchedItemId: 'canned_goods',
      category: KitCategory.waterAndFood,
      unit: 'cans',
      defaultTarget: 6,
      shelfLifeDays: 540,
    ),
    // Crackers & Biscuits
    '4800016641015': ScannedKitProduct(
      barcode: '4800016641015',
      nameEn: 'SkyFlakes Crackers Pack',
      nameFil: 'SkyFlakes Crackers Pack',
      matchedItemId: 'energy_biscuits',
      category: KitCategory.waterAndFood,
      unit: 'packs',
      defaultTarget: 4,
      shelfLifeDays: 180,
    ),
    '4800016642012': ScannedKitProduct(
      barcode: '4800016642012',
      nameEn: 'Fita Crackers Pack',
      nameFil: 'Fita Crackers Pack',
      matchedItemId: 'energy_biscuits',
      category: KitCategory.waterAndFood,
      unit: 'packs',
      defaultTarget: 4,
      shelfLifeDays: 180,
    ),
    // Medicines & Antiseptics
    '4800067401019': ScannedKitProduct(
      barcode: '4800067401019',
      nameEn: 'Biogesic Paracetamol 500mg',
      nameFil: 'Biogesic Paracetamol 500mg',
      matchedItemId: 'paracetamol',
      category: KitCategory.medicalAndFirstAid,
      unit: 'tablets',
      defaultTarget: 10,
      shelfLifeDays: 365,
    ),
    '4800067402016': ScannedKitProduct(
      barcode: '4800067402016',
      nameEn: 'Hydrite Oral Rehydration Salts (ORS)',
      nameFil: 'Hydrite Oral Rehydration Salts (ORS)',
      matchedItemId: 'ors_loperamide',
      category: KitCategory.medicalAndFirstAid,
      unit: 'sachets',
      defaultTarget: 6,
      shelfLifeDays: 365,
    ),
    '4800047820120': ScannedKitProduct(
      barcode: '4800047820120',
      nameEn: 'Green Cross 70% Ethyl Alcohol (250ml)',
      nameFil: 'Green Cross 70% Ethyl Alcohol (250ml)',
      matchedItemId: 'antiseptic_solution',
      category: KitCategory.medicalAndFirstAid,
      unit: 'bottle',
      defaultTarget: 1,
      shelfLifeDays: 730,
    ),
    '4800067403013': ScannedKitProduct(
      barcode: '4800067403013',
      nameEn: 'Betadine Povidone-Iodine Antiseptic',
      nameFil: 'Betadine Antiseptic Panlinis ng Sugat',
      matchedItemId: 'antiseptic_solution',
      category: KitCategory.medicalAndFirstAid,
      unit: 'bottle',
      defaultTarget: 1,
      shelfLifeDays: 540,
    ),
    // Hygiene & Masks
    '4800888135018': ScannedKitProduct(
      barcode: '4800888135018',
      nameEn: 'Safeguard Antibacterial Bar Soap / Hygiene',
      nameFil: 'Safeguard Antibacterial Soap / Hygiene',
      matchedItemId: 'wet_wipes',
      category: KitCategory.sanitationAndHygiene,
      unit: 'packs',
      defaultTarget: 2,
      shelfLifeDays: 730,
    ),
    '4806518330016': ScannedKitProduct(
      barcode: '4806518330016',
      nameEn: 'Sanicare Unscented Wet Wipes',
      nameFil: 'Sanicare Unscented Wet Wipes',
      matchedItemId: 'wet_wipes',
      category: KitCategory.sanitationAndHygiene,
      unit: 'packs',
      defaultTarget: 2,
      shelfLifeDays: 365,
    ),
    // Batteries
    '8888021100118': ScannedKitProduct(
      barcode: '8888021100118',
      nameEn: 'Energizer / Eveready AA Alkaline Batteries',
      nameFil: 'Energizer / Eveready AA Batteries',
      matchedItemId: 'spare_batteries',
      category: KitCategory.toolsAndLighting,
      unit: 'packs',
      defaultTarget: 2,
      shelfLifeDays: 1095,
    ),
  };

  /// 1-Tap Quick-Pack Philippine essentials (for super-fast input or devices without camera)
  static const List<QuickPackPreset> quickPresets = [
    QuickPackPreset(
      labelEn: '+1L Drinking Water',
      labelFil: '+1L Inuming Tubig',
      matchedItemId: 'water_bottles',
      category: KitCategory.waterAndFood,
      unit: 'liters',
      addQty: 1,
      shelfLifeDays: 365,
      sampleBarcode: '4800016644801',
    ),
    QuickPackPreset(
      labelEn: '+1 Canned Food (Tuna/Sardines)',
      labelFil: '+1 De-lata (Tuna/Sardinas)',
      matchedItemId: 'canned_goods',
      category: KitCategory.waterAndFood,
      unit: 'cans',
      addQty: 1,
      shelfLifeDays: 540,
      sampleBarcode: '4800010075014',
    ),
    QuickPackPreset(
      labelEn: '+1 Biscuits / Crackers',
      labelFil: '+1 Biskwit / SkyFlakes',
      matchedItemId: 'energy_biscuits',
      category: KitCategory.waterAndFood,
      unit: 'packs',
      addQty: 1,
      shelfLifeDays: 180,
      sampleBarcode: '4800016641015',
    ),
    QuickPackPreset(
      labelEn: '+5 Paracetamol Tabs',
      labelFil: '+5 Paracetamol',
      matchedItemId: 'paracetamol',
      category: KitCategory.medicalAndFirstAid,
      unit: 'tablets',
      addQty: 5,
      shelfLifeDays: 365,
      sampleBarcode: '4800067401019',
    ),
    QuickPackPreset(
      labelEn: '+1 Alcohol / Betadine',
      labelFil: '+1 Alcohol / Betadine',
      matchedItemId: 'antiseptic_solution',
      category: KitCategory.medicalAndFirstAid,
      unit: 'bottle',
      addQty: 1,
      shelfLifeDays: 730,
      sampleBarcode: '4800047820120',
    ),
    QuickPackPreset(
      labelEn: '+1 Wet Wipes / Soap',
      labelFil: '+1 Wet Wipes / Sabon',
      matchedItemId: 'wet_wipes',
      category: KitCategory.sanitationAndHygiene,
      unit: 'packs',
      addQty: 1,
      shelfLifeDays: 365,
      sampleBarcode: '4806518330016',
    ),
    QuickPackPreset(
      labelEn: '+2 KN95 / N95 Masks',
      labelFil: '+2 KN95 / N95 Masks',
      matchedItemId: 'n95_masks',
      category: KitCategory.sanitationAndHygiene,
      unit: 'pcs',
      addQty: 2,
      shelfLifeDays: 730,
      sampleBarcode: '4800000009501',
    ),
    QuickPackPreset(
      labelEn: '+1 Spare AA Batteries',
      labelFil: '+1 Reserbang Baterya (AA)',
      matchedItemId: 'spare_batteries',
      category: KitCategory.toolsAndLighting,
      unit: 'packs',
      addQty: 1,
      shelfLifeDays: 1095,
      sampleBarcode: '8888021100118',
    ),
  ];

  /// Looks up a scanned or typed barcode offline (also accepts brand keywords like "tuna" or "water").
  static ScannedKitProduct? lookup(String rawInput) {
    final cleaned = rawInput.trim();
    if (cleaned.isEmpty) return null;

    final digits = cleaned.replaceAll(RegExp(r'\s+'), '');
    if (_knownBarcodes.containsKey(digits)) {
      return _knownBarcodes[digits];
    }

    // Keyword/brand matching for typed queries or QR payloads
    final lower = cleaned.toLowerCase();
    if (lower.contains('water') ||
        lower.contains('wilkins') ||
        lower.contains('spring') ||
        lower.contains('absolute') ||
        lower.contains('tubig')) {
      return _knownBarcodes['4800016644801'];
    }
    if (lower.contains('tuna') ||
        lower.contains('sardine') ||
        lower.contains('sardinas') ||
        lower.contains('corned') ||
        lower.contains('555') ||
        lower.contains('mega') ||
        lower.contains('century') ||
        lower.contains('argentina') ||
        lower.contains('lata')) {
      return _knownBarcodes['4800010075014'];
    }
    if (lower.contains('skyflakes') ||
        lower.contains('fita') ||
        lower.contains('biscuit') ||
        lower.contains('cracker') ||
        lower.contains('biskwit')) {
      return _knownBarcodes['4800016641015'];
    }
    if (lower.contains('biogesic') ||
        lower.contains('paracetamol') ||
        lower.contains('tempra')) {
      return _knownBarcodes['4800067401019'];
    }
    if (lower.contains('hydrite') ||
        lower.contains('ors') ||
        lower.contains('diatabs') ||
        lower.contains('loperamide')) {
      return _knownBarcodes['4800067402016'];
    }
    if (lower.contains('alcohol') ||
        lower.contains('betadine') ||
        lower.contains('green cross') ||
        lower.contains('antiseptic')) {
      return _knownBarcodes['4800047820120'];
    }
    if (lower.contains('wipes') ||
        lower.contains('safeguard') ||
        lower.contains('soap') ||
        lower.contains('sabon') ||
        lower.contains('sanicare')) {
      return _knownBarcodes['4806518330016'];
    }
    if (lower.contains('battery') ||
        lower.contains('batteries') ||
        lower.contains('energizer') ||
        lower.contains('eveready')) {
      return _knownBarcodes['8888021100118'];
    }

    // Any unrecognized numeric retail barcode (e.g., PH GS1 480... or standard UPC/EAN)
    if (RegExp(r'^\d{6,14}$').hasMatch(digits)) {
      final isPh = digits.startsWith('480');
      return ScannedKitProduct(
        barcode: digits,
        nameEn: isPh
            ? 'PH Retail Item (#$digits)'
            : 'Scanned Supply (#$digits)',
        nameFil: isPh
            ? 'Produktong Pilipino (#$digits)'
            : 'Na-scan na Gamit (#$digits)',
        matchedItemId: null,
        category: KitCategory.waterAndFood,
        unit: 'pcs',
        defaultTarget: 2,
        shelfLifeDays: 365,
        isExactMatch: false,
        isPhilippineGs1: isPh,
      );
    }

    return null;
  }
}
