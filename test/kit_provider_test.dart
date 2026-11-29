import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:life_checkpoint/data/default_kit_items.dart';
import 'package:life_checkpoint/models/household_profile.dart';
import 'package:life_checkpoint/models/kit_item.dart';
import 'package:life_checkpoint/providers/kit_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('KitItem model & bounds safety', () {
    test('KitItem.fromMap clamps out-of-range category index safely', () {
      final highCat = KitItem.fromMap({
        'id': 'cat_high',
        'name': 'Future Category Item',
        'category': 99,
        'quantity': 1,
        'targetQuantity': 1,
        'isPacked': true,
      });
      expect(highCat.category, KitCategory.values.last);

      final lowCat = KitItem.fromMap({
        'id': 'cat_low',
        'name': 'Negative Category Item',
        'category': -5,
        'quantity': 2,
        'targetQuantity': 2,
        'isPacked': true,
      });
      expect(lowCat.category, KitCategory.values.first);
    });

    test('KitItem.fromMap enforces isPacked consistency with targetQuantity', () {
      final inconsistent = KitItem.fromMap({
        'id': 'water_test',
        'name': 'Water',
        'category': 0,
        'quantity': 2,
        'targetQuantity': 6,
        'isPacked': true,
      });
      expect(inconsistent.isPacked, isFalse);
      expect(inconsistent.isComplete, isFalse);
      expect(inconsistent.isPartial, isTrue);
    });
  });

  group('KitProvider weighted readiness & inventory logic', () {
    test('calculates 3x/2x/1x weighted readiness, partial credit, and excludes expired items', () async {
      final kit = KitProvider();
      await kit.loadItems();

      // Replace default items with a controlled 4-item set:
      // 1. Water (3x, packed & valid) -> +3.0 / 3.0
      // 2. Meds (3x, packed & EXPIRED) -> +0.0 / 3.0
      // 3. Flashlight (2x, partial 1/2 = 0.5) -> +1.0 / 2.0
      // 4. Blanket (1x, unpacked 0/1) -> +0.0 / 1.0
      // Total weight = 3 + 3 + 2 + 1 = 9.0
      // Ready weight = 3.0 + 0.0 + 1.0 + 0.0 = 4.0 -> 44.444...%
      for (final existing in List<KitItem>.from(kit.allItems)) {
        kit.deleteItem(existing.id);
      }

      final now = DateTime.now();
      kit.addItem(KitItem(
        id: 't_water',
        name: 'Drinking Water',
        category: KitCategory.waterAndFood,
        quantity: 6,
        targetQuantity: 6,
        isPacked: true,
        expirationDate: now.add(const Duration(days: 120)),
      ));
      kit.addItem(KitItem(
        id: 't_meds_exp',
        name: 'Expired Antiseptic',
        category: KitCategory.medicalAndFirstAid,
        quantity: 1,
        targetQuantity: 1,
        isPacked: true,
        expirationDate: now.subtract(const Duration(days: 3)),
      ));
      kit.addItem(KitItem(
        id: 't_tools_partial',
        name: 'LED Flashlight',
        category: KitCategory.toolsAndLighting,
        quantity: 1,
        targetQuantity: 2,
        isPacked: false,
      ));
      kit.addItem(KitItem(
        id: 't_clothes_empty',
        name: 'Thermal Blanket',
        category: KitCategory.clothingAndBedding,
        quantity: 0,
        targetQuantity: 1,
        isPacked: false,
      ));

      expect(kit.expiredItemsCount, 1);
      expect(kit.readinessPercentage, closeTo((4.0 / 9.0) * 100.0, 0.01));
      expect(kit.rawCompletionPercentage, closeTo(25.0, 0.01));
    });

    test('togglePacked maintains quantity consistency and returns previous quantity for undo', () async {
      final kit = KitProvider();
      await kit.loadItems();

      final waterBefore =
          kit.allItems.firstWhere((e) => e.id == 'water_bottles');
      expect(waterBefore.isComplete, isFalse);
      expect(waterBefore.quantity, 0);

      // Packing sets quantity to targetQuantity (6)
      final prevWhenPacking = kit.togglePacked('water_bottles');
      expect(prevWhenPacking, 0);
      final waterPacked =
          kit.allItems.firstWhere((e) => e.id == 'water_bottles');
      expect(waterPacked.isComplete, isTrue);
      expect(waterPacked.quantity, waterPacked.targetQuantity);

      // Unchecking resets quantity to 0 and returns previous quantity (6)
      final prevWhenUnchecking = kit.togglePacked('water_bottles');
      expect(prevWhenUnchecking, waterPacked.targetQuantity);
      final waterUnpacked =
          kit.allItems.firstWhere((e) => e.id == 'water_bottles');
      expect(waterUnpacked.isComplete, isFalse);
      expect(waterUnpacked.quantity, 0);
    });

    test('applySmartRecommendations scales targets by household size and adds specialized kits', () async {
      final kit = KitProvider();
      await kit.loadItems();

      const profile = HouseholdProfile(
        adults: 2,
        children: 1,
        infants: 1,
        seniors: 1,
        pets: 2,
        isFloodProne: true,
        isEarthquakeZone: true,
        hasChronicMedicalNeeds: true,
      );

      final result = await kit.applySmartRecommendations(profile);
      expect(result.updatedCount, greaterThan(0));
      expect(result.addedCount, 6);

      // 5 total people -> 15 gallons water (3/person), 30 cans (6/person)
      final water = kit.allItems.firstWhere((e) => e.id == 'water_bottles');
      final cans = kit.allItems.firstWhere((e) => e.id == 'canned_goods');
      expect(water.targetQuantity, 15);
      expect(cans.targetQuantity, 30);

      final ids = kit.allItems.map((e) => e.id).toSet();
      expect(ids, containsAll([
        'rec_infant_kit',
        'rec_senior_kit',
        'rec_pet_kit',
        'rec_flood_boots',
        'rec_quake_gloves',
        'rec_chronic_meds',
      ]));
    });

    test('Filipino localization translates default items, preserves custom edits, and supports Filipino search', () async {
      final kit = KitProvider();
      await kit.loadItems();

      final water = kit.allItems.firstWhere((e) => e.id == 'water_bottles');
      expect(localizedKitItemName(water, false), water.name);
      expect(localizedKitItemName(water, true), contains('Inuming Tubig'));
      expect(localizedKitItemNotes(water, true), contains('tubig'));

      // Custom user edit should NOT be overwritten by Filipino catalog
      final customEdited = water.copyWith(
        name: 'Wilkins Distilled Water (6L)',
        notes: 'Stored under stairs',
      );
      expect(
        localizedKitItemName(customEdited, true),
        'Wilkins Distilled Water (6L)',
      );
      expect(
        localizedKitItemNotes(customEdited, true),
        'Stored under stairs',
      );

      // Searching Filipino terms like "tubig" or "gamot" matches starter items
      kit.setSearchQuery('tubig');
      expect(
        kit.filteredItems.any((e) => e.id == 'water_bottles'),
        isTrue,
      );

      kit.setSearchQuery('gamot');
      expect(
        kit.filteredItems.any((e) => e.id == 'paracetamol'),
        isTrue,
      );
    });

    test('resetLocalSession restores clean starter defaults', () async {
      final kit = KitProvider();
      await kit.loadItems();

      kit.togglePacked('water_bottles');
      await kit.setExpiryAlertDays(14);
      expect(kit.packedItemsCount, 1);
      expect(kit.expiryAlertDays, 14);

      await kit.resetLocalSession();
      expect(kit.packedItemsCount, 0);
      expect(kit.expiryAlertDays, 30);
      expect(kit.allItems.length, 22);
    });
  });
}
