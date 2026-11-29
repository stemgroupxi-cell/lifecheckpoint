import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:life_checkpoint/services/offline_sync_queue.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('OfflineSyncQueue', () {
    test('deduplicates upsert_kit and save_plan while preserving add_checkin and delete_kit', () async {
      final queue = OfflineSyncQueue();
      await queue.load();
      expect(queue.length, 0);

      await queue.enqueue('upsert_kit', {'version': 1});
      await queue.enqueue('add_checkin', {'status': 'SAFE', 'note': 'First'});
      await queue.enqueue('upsert_kit', {'version': 2});
      await queue.enqueue('save_plan', {'householdName': 'Old Name'});
      await queue.enqueue('delete_kit', {'id': 'item_a'});
      await queue.enqueue('save_plan', {'householdName': 'Santos Family'});
      await queue.enqueue('add_checkin', {'status': 'NEED ASSISTANCE', 'note': 'Second'});

      expect(queue.length, 5);
      final types = queue.items.map((m) => m.type).toList();
      expect(
        types.where((t) => t == 'upsert_kit').length,
        1,
      );
      expect(
        types.where((t) => t == 'save_plan').length,
        1,
      );
      expect(
        types.where((t) => t == 'add_checkin').length,
        2,
      );
      expect(
        types.where((t) => t == 'delete_kit').length,
        1,
      );

      final kitMutation = queue.items.firstWhere((m) => m.type == 'upsert_kit');
      expect(kitMutation.payload['version'], 2);

      final planMutation = queue.items.firstWhere((m) => m.type == 'save_plan');
      expect(planMutation.payload['householdName'], 'Santos Family');
    });

    test('persists across reload and supports removeById and clear', () async {
      final queue1 = OfflineSyncQueue();
      await queue1.enqueue('add_checkin', {'status': 'SAFE'});
      await queue1.enqueue('delete_kit', {'id': 'flashlight'});
      expect(queue1.length, 2);

      final firstId = queue1.items.first.id;

      // Fresh instance loads persisted queue from SharedPreferences
      final queue2 = OfflineSyncQueue();
      await queue2.load();
      expect(queue2.length, 2);
      expect(queue2.items.first.type, 'add_checkin');
      expect(queue2.items.last.payload['id'], 'flashlight');

      await queue2.removeById(firstId);
      expect(queue2.length, 1);
      expect(queue2.items.single.type, 'delete_kit');

      await queue2.clear();
      expect(queue2.length, 0);

      final queue3 = OfflineSyncQueue();
      await queue3.load();
      expect(queue3.length, 0);
    });
  });
}
