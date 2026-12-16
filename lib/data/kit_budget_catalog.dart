import '../models/household_profile.dart';
import '../models/kit_item.dart';

class _TierPrice {
  final int budget;
  final int standard;
  final int comprehensive;
  final String budgetTipEn;
  final String budgetTipFil;
  final String standardTipEn;
  final String standardTipFil;
  final String comprehensiveTipEn;
  final String comprehensiveTipFil;

  const _TierPrice({
    required this.budget,
    required this.standard,
    required this.comprehensive,
    required this.budgetTipEn,
    required this.budgetTipFil,
    required this.standardTipEn,
    required this.standardTipFil,
    required this.comprehensiveTipEn,
    required this.comprehensiveTipFil,
  });

  int priceFor(KitBudgetTier tier) {
    switch (tier) {
      case KitBudgetTier.budget:
        return budget;
      case KitBudgetTier.standard:
        return standard;
      case KitBudgetTier.comprehensive:
        return comprehensive;
    }
  }

  String tipFor(KitBudgetTier tier, {required bool isFil}) {
    switch (tier) {
      case KitBudgetTier.budget:
        return isFil ? budgetTipFil : budgetTipEn;
      case KitBudgetTier.standard:
        return isFil ? standardTipFil : standardTipEn;
      case KitBudgetTier.comprehensive:
        return isFil ? comprehensiveTipFil : comprehensiveTipEn;
    }
  }
}

/// Offline Philippine Peso (₱) cost estimator & Manila budget-swap guide
/// aligned with household income tiers.
class KitBudgetCatalog {
  static const Map<String, _TierPrice> _catalog = {
    'water_bottles': _TierPrice(
      budget: 15,
      standard: 65,
      comprehensive: 95,
      budgetTipEn:
          'Tipid swap: Refill clean 1-gallon (4L) containers at a ₱30 Manila water station & rotate every 6 months.',
      budgetTipFil:
          'Tipid tip: Magpa-refill ng malinis na 1-gallon (4L) sa ₱30 water station; palitan kada 6 buwan.',
      standardTipEn:
          'Sealed 4L/1-gallon purified water (Wilkins, Nature\'s Spring, Absolute) stored cool.',
      standardTipFil:
          'Selyadong 4L/1-gallon na tubig (Wilkins, Nature\'s Spring, Absolute) sa malamig na lugar.',
      comprehensiveTipEn:
          'Sealed distilled 1-gallon jugs plus Aquatabs water purification tablets as backup.',
      comprehensiveTipFil:
          'Selyadong distilled 1-gallon na tubig at water purification tablets bilang backup.',
    ),
    'canned_goods': _TierPrice(
      budget: 24,
      standard: 42,
      comprehensive: 68,
      budgetTipEn:
          'Tipid swap: Easy-open sardines (₱22–₱25) & meat loaf — eat & replace before expiry (zero waste).',
      budgetTipFil:
          'Tipid tip: Easy-open na sardinas (₱22–₱25) at meat loaf — kainin at palitan bago ma-expire.',
      standardTipEn:
          'Mix of easy-open tuna, sardines, and corned beef (no cooking needed).',
      standardTipFil:
          'Halu-halong easy-open na tuna, sardinas, at corned beef na hindi kailangan lutuin.',
      comprehensiveTipEn:
          'High-protein tuna, corned beef, and ready-to-eat retort meal pouches.',
      comprehensiveTipFil:
          'High-protein na tuna, corned beef, at ready-to-eat meal pouches.',
    ),
    'energy_biscuits': _TierPrice(
      budget: 14,
      standard: 32,
      comprehensive: 65,
      budgetTipEn:
          'Tipid swap: SkyFlakes / Fita single packs or sari-sari crackers sealed in zip-lock.',
      budgetTipFil:
          'Tipid tip: SkyFlakes / Fita packs o crackers sa sari-sari na naka-zip-lock.',
      standardTipEn:
          'Multipack crackers, oat biscuits, and peanut packs for quick energy.',
      standardTipFil:
          'Multipack na crackers, oat biscuits, at mani para sa mabilisang lakas.',
      comprehensiveTipEn:
          'High-calorie oat bars, trail mix, and vacuum-sealed emergency rations.',
      comprehensiveTipFil:
          'High-calorie oat bars, trail mix, at vacuum-sealed emergency rations.',
    ),
    'water_purification': _TierPrice(
      budget: 6,
      standard: 12,
      comprehensive: 20,
      budgetTipEn:
          'Tipid swap: Boil water for 1–3 mins or use DOH-recommended Aquatabs (₱6–₱12/tab).',
      budgetTipFil:
          'Tipid tip: Pakuluan ang tubig ng 1–3 minuto o gumamit ng Aquatabs (₱6–₱12/tablet).',
      standardTipEn: 'Water purification tablets (Aquatabs) for emergency filtration.',
      standardTipFil: 'Water purification tablets (Aquatabs) para sa malinis na tubig.',
      comprehensiveTipEn: 'Aquatabs tablets plus portable hollow-fiber water filter straw.',
      comprehensiveTipFil: 'Aquatabs tablets at portable emergency water filter straw.',
    ),
    'paracetamol': _TierPrice(
      budget: 4,
      standard: 7,
      comprehensive: 10,
      budgetTipEn:
          'Free / Tipid: Ask your Manila Barangay Health Center for free generic paracetamol (₱2–₱4/tab at Generika/TGP).',
      budgetTipFil:
          'Libre / Tipid: May libreng generic paracetamol sa Barangay Health Center (o ₱2–₱4 sa TGP/Generika).',
      standardTipEn: '500mg Paracetamol blister strip (Biogesic or generic).',
      standardTipFil: '500mg Paracetamol blister strip (Biogesic o generic).',
      comprehensiveTipEn:
          'Adult + child paracetamol and antihistamine in a waterproof pill case.',
      comprehensiveTipFil:
          'Paracetamol pang-matanda at bata + antihistamine sa waterproof na lalagyan.',
    ),
    'antidiarrheal': _TierPrice(
      budget: 10,
      standard: 18,
      comprehensive: 28,
      budgetTipEn:
          'Free / Tipid: Manila Barangay Health Centers distribute free ORS sachets for flood-season diarrhea.',
      budgetTipFil:
          'Libre / Tipid: Humingi ng libreng ORS sachet sa Barangay Health Center (pang-iwas dehydration sa baha).',
      standardTipEn: 'Hydrite / generic ORS sachets + basic loperamide.',
      standardTipFil: 'Hydrite / generic ORS sachets at loperamide.',
      comprehensiveTipEn: 'Electrolyte ORS sachets, loperamide, and zinc tabs.',
      comprehensiveTipFil: 'Electrolyte ORS, loperamide, at zinc supplements.',
    ),
    'ors_loperamide': _TierPrice(
      budget: 10,
      standard: 18,
      comprehensive: 28,
      budgetTipEn:
          'Free / Tipid: Manila Barangay Health Centers distribute free ORS sachets for flood-season diarrhea.',
      budgetTipFil:
          'Libre / Tipid: Humingi ng libreng ORS sachet sa Barangay Health Center (pang-iwas dehydration sa baha).',
      standardTipEn: 'Hydrite / generic ORS sachets + basic loperamide.',
      standardTipFil: 'Hydrite / generic ORS sachets at loperamide.',
      comprehensiveTipEn: 'Electrolyte ORS sachets, loperamide, and zinc tabs.',
      comprehensiveTipFil: 'Electrolyte ORS, loperamide, at zinc supplements.',
    ),
    'antiseptic_solution': _TierPrice(
      budget: 45,
      standard: 95,
      comprehensive: 165,
      budgetTipEn:
          'Tipid swap: Small 70% ethyl alcohol bottle (₱35–₱45) + 15ml generic povidone-iodine.',
      budgetTipFil:
          'Tipid tip: Maliit na 70% ethyl alcohol (₱35–₱45) + 15ml generic povidone-iodine.',
      standardTipEn: '250ml 70% rubbing alcohol & 30ml Betadine wound cleanser.',
      standardTipFil: '250ml 70% alcohol at 30ml Betadine panlinis ng sugat.',
      comprehensiveTipEn:
          'Antiseptic spray, Betadine, and alcohol wipes for flood-wound care.',
      comprehensiveTipFil:
          'Antiseptic spray, Betadine, at alcohol wipes pang-iwas impeksyon sa baha.',
    ),
    'first_aid_kit': _TierPrice(
      budget: 85,
      standard: 180,
      comprehensive: 360,
      budgetTipEn:
          'Tipid swap: Basic cotton balls, 2 gauze rolls, micropore tape, and plaster strips.',
      budgetTipFil:
          'Tipid tip: Bulak, 2 gauze rolls, micropore tape, at band-aid strips.',
      standardTipEn: 'Complete wound dressing kit with sterile gauze & scissors.',
      standardTipFil: 'Kumpletong dressing kit na may sterile gauze at gunting.',
      comprehensiveTipEn:
          'Full trauma pouch with elastic bandage, triangular sling, and EMT shears.',
      comprehensiveTipFil:
          'Buong trauma pouch na may elastic bandage, sling, at medical shears.',
    ),
    'bandages_gauze': _TierPrice(
      budget: 85,
      standard: 180,
      comprehensive: 360,
      budgetTipEn:
          'Tipid swap: Basic cotton balls, 2 gauze rolls, micropore tape, and plaster strips.',
      budgetTipFil:
          'Tipid tip: Bulak, 2 gauze rolls, micropore tape, at band-aid strips.',
      standardTipEn: 'Complete wound dressing kit with sterile gauze & scissors.',
      standardTipFil: 'Kumpletong dressing kit na may sterile gauze at gunting.',
      comprehensiveTipEn:
          'Full trauma pouch with elastic bandage, triangular sling, and EMT shears.',
      comprehensiveTipFil:
          'Buong trauma pouch na may elastic bandage, sling, at medical shears.',
    ),
    'maintenance_meds': _TierPrice(
      budget: 120,
      standard: 280,
      comprehensive: 550,
      budgetTipEn:
          'Free / Tipid: Check Manila Health Center free maintenance medicine program for seniors & hypertensives.',
      budgetTipFil:
          'Libre / Tipid: Magtanong sa Manila Health Center para sa libreng maintenance meds ng senior/may altapresyon.',
      standardTipEn: '7-day spare supply of prescriptions in labeled zip-lock.',
      standardTipFil: '7-araw na reserbang maintenance meds sa may label na pouch.',
      comprehensiveTipEn:
          '14-day spare supply with insulated organizer and doctor prescription copy.',
      comprehensiveTipFil:
          '14-araw na reserba na may insulated pouch at kopya ng reseta.',
    ),
    'wet_wipes': _TierPrice(
      budget: 38,
      standard: 85,
      comprehensive: 145,
      budgetTipEn:
          'Tipid swap: Travel bar soap (₱20) + pocket tissue + small hand towel cuts cost in half.',
      budgetTipFil:
          'Tipid tip: Maliit na sabon (₱20) + pocket tissue + maliit na bimpo — mas mura at matagal gamitin.',
      standardTipEn: 'Unscented wet wipes, bath soap, toothpaste & toothbrush.',
      standardTipFil: 'Wet wipes, sabon, toothpaste, at toothbrush.',
      comprehensiveTipEn:
          'Antibacterial wipes, biodegradable wash, sanitizer & feminine/family hygiene pack.',
      comprehensiveTipFil:
          'Antibacterial wipes, sanitizer, at kumpletong family hygiene pack.',
    ),
    'n95_masks': _TierPrice(
      budget: 12,
      standard: 25,
      comprehensive: 55,
      budgetTipEn:
          'Tipid swap: 3-ply surgical masks or affordable KN95 masks (₱8–₱12/pc) against smoke & dust.',
      budgetTipFil:
          'Tipid tip: 3-ply surgical o abot-kayang KN95 mask (₱8–₱12) pangontra usok at alikabok.',
      standardTipEn: 'KN95 dust & smoke masks sealed individually.',
      standardTipFil: 'KN95 masks na nakahiwalay sa malinis na supot.',
      comprehensiveTipEn: 'NIOSH-rated N95 respirators + protective goggles.',
      comprehensiveTipFil: 'NIOSH N95 respirators at safety goggles.',
    ),
    'flashlight': _TierPrice(
      budget: 120,
      standard: 280,
      comprehensive: 650,
      budgetTipEn:
          'Tipid swap: Basic AA LED flashlight from hardware/divisoria (₱100–₱150).',
      budgetTipFil:
          'Tipid tip: Simpleng AA LED flashlight sa hardware (₱100–₱150).',
      standardTipEn: 'Bright waterproof rechargeable LED flashlight.',
      standardTipFil: 'Maliwanag at rechargeable na waterproof LED flashlight.',
      comprehensiveTipEn:
          'Dual headlamp + waterproof tactical LED lantern with SOS strobe.',
      comprehensiveTipFil:
          'Headlamp + waterproof LED lantern na may SOS strobe.',
    ),
    'spare_batteries': _TierPrice(
      budget: 14,
      standard: 28,
      comprehensive: 55,
      budgetTipEn: 'Tipid swap: Heavy-duty AA/AAA cells (₱12–₱15/pc) stored in dry plastic.',
      budgetTipFil: 'Tipid tip: AA/AAA batteries (₱12–₱15/pc) na nakatago sa tuyong plastic.',
      standardTipEn: 'Alkaline AA/AAA batteries (Eveready / Energizer).',
      standardTipFil: 'Alkaline AA/AAA batteries (Eveready / Energizer).',
      comprehensiveTipEn: 'Long-shelf-life lithium AA/AAA cells (10-yr life).',
      comprehensiveTipFil: 'Lithium AA/AAA batteries na tumatagal ng 10 taon.',
    ),
    'emergency_whistle': _TierPrice(
      budget: 25,
      standard: 55,
      comprehensive: 120,
      budgetTipEn: 'Tipid swap: Pea-less plastic whistle on a string (₱20–₱30).',
      budgetTipFil: 'Tipid tip: Simpleng plastic whistle na may tali (₱20–₱30).',
      standardTipEn: 'High-decibel emergency whistle with lanyard.',
      standardTipFil: 'Malakas na emergency whistle na may lanyard.',
      comprehensiveTipEn: '120dB dual-chamber rescue whistle with reflective cord.',
      comprehensiveTipFil: '120dB dual-chamber rescue whistle na may reflector.',
    ),
    'whistle': _TierPrice(
      budget: 25,
      standard: 55,
      comprehensive: 120,
      budgetTipEn: 'Tipid swap: Pea-less plastic whistle on a string (₱20–₱30).',
      budgetTipFil: 'Tipid tip: Simpleng plastic whistle na may tali (₱20–₱30).',
      standardTipEn: 'High-decibel emergency whistle with lanyard.',
      standardTipFil: 'Malakas na emergency whistle na may lanyard.',
      comprehensiveTipEn: '120dB dual-chamber rescue whistle with reflective cord.',
      comprehensiveTipFil: '120dB dual-chamber rescue whistle na may reflector.',
    ),
    'power_bank': _TierPrice(
      budget: 350,
      standard: 750,
      comprehensive: 1450,
      budgetTipEn:
          'Tipid swap: Entry 10,000mAh powerbank kept charged at 80% + spare short cable.',
      budgetTipFil:
          'Tipid tip: Simpleng 10,000mAh powerbank na laging may karga at cable.',
      standardTipEn: '10,000–20,000mAh fast-charge powerbank + multi-tip cable.',
      standardTipFil: '10,000–20,000mAh powerbank na may multi-tip cable.',
      comprehensiveTipEn: '20,000mAh rugged powerbank with solar trickle charge.',
      comprehensiveTipFil: '20,000mAh rugged powerbank na may solar backup.',
    ),
    'multi_tool': _TierPrice(
      budget: 90,
      standard: 220,
      comprehensive: 550,
      budgetTipEn:
          'Tipid swap: Basic pocket folding knife/can opener & small scissors from hardware (₱80–₱100).',
      budgetTipFil:
          'Tipid tip: Simpleng folding tool o gunting at abrelata sa hardware (₱80–₱100).',
      standardTipEn: 'Stainless steel pocket multi-tool with pliers, blade & opener.',
      standardTipFil: 'Stainless multi-tool na may pliers, kutsilyo, at abrelata.',
      comprehensiveTipEn: 'Heavy-duty locking rescue multi-tool with belt pouch.',
      comprehensiveTipFil: 'Heavy-duty rescue multi-tool na may pouch.',
    ),
    'powerbank': _TierPrice(
      budget: 350,
      standard: 750,
      comprehensive: 1450,
      budgetTipEn:
          'Tipid swap: Entry 10,000mAh powerbank kept charged at 80% + spare short cable.',
      budgetTipFil:
          'Tipid tip: Simpleng 10,000mAh powerbank na laging may karga at cable.',
      standardTipEn: '10,000–20,000mAh fast-charge powerbank + multi-tip cable.',
      standardTipFil: '10,000–20,000mAh powerbank na may multi-tip cable.',
      comprehensiveTipEn: '20,000mAh rugged powerbank with solar trickle charge.',
      comprehensiveTipFil: '20,000mAh rugged powerbank na may solar backup.',
    ),
    'portable_radio': _TierPrice(
      budget: 220,
      standard: 480,
      comprehensive: 980,
      budgetTipEn:
          'Tipid swap: Pocket AM/FM battery radio (₱200–₱250) to hear PAGASA/DZBB/DZMM during blackouts.',
      budgetTipFil:
          'Tipid tip: Maliit na de-bateryang AM/FM radyo (₱200–₱250) para sa PAGASA balita kahit brownout.',
      standardTipEn: 'Compact AM/FM emergency radio with LED light.',
      standardTipFil: 'AM/FM emergency radio na may kasamang LED light.',
      comprehensiveTipEn: 'Hand-crank + solar AM/FM weather radio with USB out.',
      comprehensiveTipFil: 'Hand-crank at solar AM/FM radio na nakaka-charge ng phone.',
    ),
    'waterproof_docs': _TierPrice(
      budget: 35,
      standard: 90,
      comprehensive: 220,
      budgetTipEn:
          'Tipid swap: Photocopy IDs/birth certificates & double-bag inside two sealed zip-lock bags.',
      budgetTipFil:
          'Tipid tip: I-photocopy ang IDs at doblehin ang selyadong zip-lock plastic.',
      standardTipEn: 'Waterproof zipper document envelope with ID copies.',
      standardTipFil: 'Waterproof na document envelope na may kopya ng IDs.',
      comprehensiveTipEn: 'Fire- & water-resistant document bag + USB backup.',
      comprehensiveTipFil: 'Fire- at water-resistant document bag + USB backup.',
    ),
    'garbage_bags': _TierPrice(
      budget: 8,
      standard: 15,
      comprehensive: 25,
      budgetTipEn:
          'Tipid swap: Thick XL black trash bags (₱8/pc) double as emergency poncho or waterproof liner.',
      budgetTipFil:
          'Tipid tip: Makapal na XL trash bag (₱8/pc) — pwedeng gawing kapote o pangbalot sa gamit.',
      standardTipEn: 'Heavy-duty XL trash bags & sealable gallon zip-locks.',
      standardTipFil: 'Matibay na XL trash bags at selyadong zip-lock bags.',
      comprehensiveTipEn: 'Contractor-grade 3-mil waterproof bags & dry-sack liners.',
      comprehensiveTipFil: 'Extra-thick waterproof bags at dry-sack liners.',
    ),
    'important_docs': _TierPrice(
      budget: 35,
      standard: 90,
      comprehensive: 220,
      budgetTipEn:
          'Tipid swap: Photocopy IDs/birth certificates & double-bag inside two sealed zip-lock bags.',
      budgetTipFil:
          'Tipid tip: I-photocopy ang IDs at doblehin ang selyadong zip-lock plastic.',
      standardTipEn: 'Waterproof zipper document envelope with ID copies.',
      standardTipFil: 'Waterproof na document envelope na may kopya ng IDs.',
      comprehensiveTipEn: 'Fire- & water-resistant document bag + USB backup.',
      comprehensiveTipFil: 'Fire- at water-resistant document bag + USB backup.',
    ),
    'emergency_cash': _TierPrice(
      budget: 300,
      standard: 1000,
      comprehensive: 3000,
      budgetTipEn:
          'Tipid goal: Save ₱300–₱500 in ₱20/₱50 bills & coins for jeep/trike fare & water when ATMs fail.',
      budgetTipFil:
          'Tipid goal: Magtabi ng ₱300–₱500 sa barya at ₱20/₱50 para sa pamasahe at tubig kung sira ang ATM.',
      standardTipEn:
          'Keep ₱1,000–₱2,000 in small bills (₱20, ₱50, ₱100) for 72-hr transport & food.',
      standardTipFil:
          'Magtabi ng ₱1,000–₱2,000 sa maliliit na papel para sa 3 araw na pamasahe at pagkain.',
      comprehensiveTipEn:
          'Keep ₱3,000–₱5,000 in small bills across two waterproof pouches.',
      comprehensiveTipFil:
          'Magtabi ng ₱3,000–₱5,000 sa maliliit na papel sa 2 waterproof pouch.',
    ),
    'thermal_blanket': _TierPrice(
      budget: 60,
      standard: 130,
      comprehensive: 250,
      budgetTipEn:
          '₱0–₱60 swap: Pack a clean lightweight malong/kumot from home in a sealed plastic bag.',
      budgetTipFil:
          '₱0–₱60 tip: Gamitin ang malinis at manipis na malong o kumot sa bahay na naka-plastic.',
      standardTipEn: 'Foil emergency mylar blanket or compact fleece throw.',
      standardTipFil: 'Emergency thermal blanket o manipis na fleece kumot.',
      comprehensiveTipEn: 'Heavy-duty thermal sleeping bivvy & compact mat.',
      comprehensiveTipFil: 'Heavy-duty thermal bivvy at foldable sleeping mat.',
    ),
    'extra_clothes': _TierPrice(
      budget: 0,
      standard: 0,
      comprehensive: 350,
      budgetTipEn:
          '₱0 Cost: Pack clean extra t-shirts, shorts & underwear you already own in a plastic bag.',
      budgetTipFil:
          '₱0 Gastos: Maglagay ng malinis na t-shirt, shorts at underwear mula sa bahay sa selyadong plastic.',
      standardTipEn:
          '₱0 Cost: Rotate 1 set of dry home clothes per person every 6 months.',
      standardTipFil:
          '₱0 Gastos: Mag-impake ng 1 set ng tuyong damit bawat miyembro mula sa bahay.',
      comprehensiveTipEn: 'Quick-dry microfiber clothing set in compression bag.',
      comprehensiveTipFil: 'Quick-dry na damit na nakalagay sa waterproof dry bag.',
    ),
    'rain_poncho': _TierPrice(
      budget: 35,
      standard: 95,
      comprehensive: 240,
      budgetTipEn: 'Tipid swap: Reusable EVA raincoat/poncho (₱30–₱45).',
      budgetTipFil: 'Tipid tip: Reusable na EVA kapote/poncho (₱30–₱45).',
      standardTipEn: 'Thick reusable hooded rain poncho.',
      standardTipFil: 'Makapal at reusable na hooded rain poncho.',
      comprehensiveTipEn: 'Ripstop waterproof poncho with reflective strips.',
      comprehensiveTipFil: 'Ripstop waterproof poncho na may reflector.',
    ),
    'rec_infant_kit': _TierPrice(
      budget: 9,
      standard: 14,
      comprehensive: 22,
      budgetTipEn: 'Tipid swap: Value-pack diapers + clean feeding bottle.',
      budgetTipFil: 'Tipid tip: Value-pack diapers + malinis na dede/bote.',
      standardTipEn: '3-day diapers, baby wipes, and sealed infant formula.',
      standardTipFil: '3-araw na diapers, baby wipes, at selyadong gatas.',
      comprehensiveTipEn: 'Hypoallergenic diapers, ready-to-feed milk & sterilizer bags.',
      comprehensiveTipFil: 'Hypoallergenic diapers, ready-to-feed milk at sterilizer bags.',
    ),
    'rec_senior_kit': _TierPrice(
      budget: 150,
      standard: 350,
      comprehensive: 650,
      budgetTipEn: 'Pack spare reading glasses, senior ID photocopy & walking stick.',
      budgetTipFil: 'Isama ang ekstrang salamin, photocopy ng Senior ID, at tungkod.',
      standardTipEn: 'Spare eyewear, hearing batteries & adult care essentials.',
      standardTipFil: 'Ekstrang salamin, baterya ng hearing aid, at gamit ng senior.',
      comprehensiveTipEn: 'Full senior mobility kit, adult briefs & medical ID tag.',
      comprehensiveTipFil: 'Kumpletong senior kit, adult diapers, at medical ID tag.',
    ),
    'rec_pet_kit': _TierPrice(
      budget: 35,
      standard: 70,
      comprehensive: 130,
      budgetTipEn: 'Tipid swap: Repack 3 days of dry kibble + spare nylon leash.',
      budgetTipFil: 'Tipid tip: Magtabi ng 3-araw na dry pet food + ekstrang tali.',
      standardTipEn: '3-day pet food, collapsible bowl, and spare leash.',
      standardTipFil: '3-araw na pagkain ng alaga, foldable bowl, at tali.',
      comprehensiveTipEn: '3-day food, carrier, vaccination card & pet first aid.',
      comprehensiveTipFil: '3-araw na pagkain, pet carrier, vaccine card at first aid.',
    ),
    'rec_flood_boots': _TierPrice(
      budget: 180,
      standard: 350,
      comprehensive: 680,
      budgetTipEn:
          'Tipid swap: Standard Manila rubber rain boots (₱160–₱200) to avoid leptospirosis.',
      budgetTipFil:
          'Tipid tip: Simpleng bota sa baha (₱160–₱200) pang-iwas leptospirosis.',
      standardTipEn: 'Knee-high rubber boots + 10L waterproof dry bag.',
      standardTipFil: 'Hanggang tuhod na bota + 10L waterproof dry bag.',
      comprehensiveTipEn: 'Heavy-duty anti-slip flood boots + 20L dry pack.',
      comprehensiveTipFil: 'Anti-slip flood boots + 20L waterproof dry pack.',
    ),
    'rec_quake_gloves': _TierPrice(
      budget: 55,
      standard: 140,
      comprehensive: 320,
      budgetTipEn:
          'Tipid swap: Cotton construction gloves (₱45–₱60) + keep old sturdy sneakers by the bed.',
      budgetTipFil:
          'Tipid tip: Cotton work gloves (₱45–₱60) + lumang matibay na sapatos sa tabi ng kama.',
      standardTipEn: 'Cut-resistant rubber-coated work gloves + closed shoes.',
      standardTipFil: 'Makapal na work gloves + saradong sapatos.',
      comprehensiveTipEn: 'Heavy-duty leather/kevlar rescue gloves + hard-sole shoes.',
      comprehensiveTipFil: 'Heavy-duty rescue gloves at matibay na sapatos.',
    ),
    'rec_chronic_meds': _TierPrice(
      budget: 65,
      standard: 150,
      comprehensive: 320,
      budgetTipEn: 'Photocopied prescriptions + small insulated lunch pouch.',
      budgetTipFil: 'Photocopy ng reseta + maliit na insulated pouch.',
      standardTipEn: 'Insulated cold-pack pouch + laminated prescription list.',
      standardTipFil: 'Insulated cold-pack pouch + laminated na reseta.',
      comprehensiveTipEn: 'Medical-grade cooling wallet + full dosage tracker.',
      comprehensiveTipFil: 'Medical cooling wallet + kumpletong listahan ng gamot.',
    ),
  };

  static int _categoryFallbackPrice(KitCategory category, KitBudgetTier tier) {
    switch (category) {
      case KitCategory.waterAndFood:
        return tier == KitBudgetTier.budget
            ? 25
            : (tier == KitBudgetTier.standard ? 45 : 75);
      case KitCategory.medicalAndFirstAid:
        return tier == KitBudgetTier.budget
            ? 45
            : (tier == KitBudgetTier.standard ? 95 : 180);
      case KitCategory.sanitationAndHygiene:
        return tier == KitBudgetTier.budget
            ? 35
            : (tier == KitBudgetTier.standard ? 75 : 140);
      case KitCategory.toolsAndLighting:
        return tier == KitBudgetTier.budget
            ? 80
            : (tier == KitBudgetTier.standard ? 180 : 380);
      case KitCategory.documentsAndCash:
        return tier == KitBudgetTier.budget
            ? 50
            : (tier == KitBudgetTier.standard ? 120 : 250);
      case KitCategory.clothingAndBedding:
        return tier == KitBudgetTier.budget
            ? 40
            : (tier == KitBudgetTier.standard ? 100 : 220);
      case KitCategory.specialNeeds:
        return tier == KitBudgetTier.budget
            ? 60
            : (tier == KitBudgetTier.standard ? 140 : 280);
    }
  }

  /// Estimated unit cost in Philippine Pesos (₱) for a kit item under the chosen budget tier.
  static int unitPricePhp(KitItem item, KitBudgetTier tier) {
    final entry = _catalog[item.id];
    if (entry != null) return entry.priceFor(tier);
    return _categoryFallbackPrice(item.category, tier);
  }

  /// Estimated total cost for a full target quantity of one item.
  static int targetItemCostPhp(KitItem item, KitBudgetTier tier) {
    if (item.id == 'emergency_cash') {
      return unitPricePhp(item, tier);
    }
    return unitPricePhp(item, tier) * item.targetQuantity.clamp(1, 200);
  }

  /// Estimated restock cost needed right now (0 if packed & fresh).
  static int missingItemCostPhp(KitItem item, KitBudgetTier tier) {
    if (item.isExpired) {
      return targetItemCostPhp(item, tier);
    }
    if (item.isComplete) return 0;
    if (item.id == 'emergency_cash') {
      return unitPricePhp(item, tier);
    }
    final needed = (item.targetQuantity - item.quantity).clamp(1, 200);
    return unitPricePhp(item, tier) * needed;
  }

  /// Full cost to assemble the entire kit from scratch at the chosen budget tier.
  static int totalKitCostPhp(List<KitItem> items, KitBudgetTier tier) {
    int sum = 0;
    for (final item in items) {
      sum += targetItemCostPhp(item, tier);
    }
    return sum;
  }

  /// Remaining ₱ needed to buy all missing & expired items.
  static int remainingRestockCostPhp(List<KitItem> items, KitBudgetTier tier) {
    int sum = 0;
    for (final item in items) {
      sum += missingItemCostPhp(item, tier);
    }
    return sum;
  }

  /// Concise budget swap tip for an item under the chosen tier.
  static String? budgetTip(
    KitItem item,
    KitBudgetTier tier, {
    required bool isFil,
  }) {
    final entry = _catalog[item.id];
    if (entry == null) return null;
    return entry.tipFor(tier, isFil: isFil);
  }

  /// Formats integer Peso amount as e.g. `₱1,250`.
  static String formatPhp(int amount) {
    final neg = amount < 0;
    final digits = amount.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      final posFromRight = digits.length - i;
      if (i > 0 && posFromRight % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    return '${neg ? '-' : ''}₱$buf';
  }
}
