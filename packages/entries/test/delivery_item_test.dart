import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:test/test.dart';

final _a = ObjectId.parse('a' * 64)!;

void main() {
  test('a delivery item is its entry and a position from 0', () {
    expect(DeliveryItem(_a, 3).position, 3);
    expect(DeliveryItem.first(_a), DeliveryItem(_a, 0));
    expect(DeliveryItem(_a, 1), isNot(DeliveryItem(_a, 0)));
    expect(() => DeliveryItem(_a, -1), throwsArgumentError);
  });

  test('reads back what it writes, and nothing else', () {
    final item = DeliveryItem(_a, 2);
    expect(DeliveryItem.fromJson(item.toJson()), item);
    expect(DeliveryItem.readFields(JsonObject.of(item.toFields())), item);
    for (final bad in <Object?>[
      null,
      'a' * 64,
      {'event': 'a' * 64},
      {'position': 0},
      {'event': 'a' * 64, 'position': -1},
      {'event': 'a' * 64, 'position': 1.5},
      {'event': 'a' * 64, 'position': '1'},
      {'event': 'not a hash', 'position': 0},
      {'event': 'a' * 64, 'position': 0, 'extra': 1},
    ]) {
      expect(DeliveryItem.fromJson(bad), isNull, reason: '$bad');
    }
  });
}
