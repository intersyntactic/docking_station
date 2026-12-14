/// One translation in a relay's delivery entry: the entry, by its hash, and
/// the translation's position in the entry's list.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;

/// The translation at [position] in the delivery entry [entry]. A relay
/// records one entry per delivery with a list of translations, one for each
/// event the delivery held, so an event the docking station decides is
/// named by both. A delivery of one event is at position 0.
///
/// Written beside a decision's other fields as `"event"` (the entry's hash)
/// and `"position"` (a whole number), and as an object of those two where
/// it stands alone.
final class DeliveryItem {
  const DeliveryItem._(this.entry, this.position);

  /// The translation at [position] in [entry]; an [ArgumentError] for a
  /// negative [position].
  factory DeliveryItem(ObjectId entry, int position) {
    if (position < 0) {
      throw ArgumentError.value(position, 'position', 'is negative');
    }
    return DeliveryItem._(entry, position);
  }

  /// The first translation in [entry], the only one in a delivery of one
  /// event.
  factory DeliveryItem.first(ObjectId entry) => DeliveryItem._(entry, 0);

  /// The item [json]'s `event` and `position` fields name; null unless
  /// `event` is an entry hash and `position` a non-negative whole number.
  /// Other fields of [json] are its caller's to check.
  static DeliveryItem? readFields(JsonObject json) {
    final entry = switch (json.raw(eventField)) {
      final String hex => ObjectId.parse(hex),
      _ => null,
    };
    final position = json.raw(positionField);
    if (entry == null || position is! int || position < 0) return null;
    return DeliveryItem._(entry, position);
  }

  /// The item [raw] writes as an object of its own, as [toJson] writes it;
  /// null for anything else, an extra field included.
  static DeliveryItem? fromJson(Object? raw) {
    final json = JsonObject.parse(raw);
    if (json == null || json.keys.length != 2) return null;
    return readFields(json);
  }

  /// The field naming the entry.
  static const eventField = 'event';

  /// The field naming the position.
  static const positionField = 'position';

  /// The delivery entry, by its hash.
  final ObjectId entry;

  /// Where in the entry's list of translations, from 0.
  final int position;

  /// The two fields, as a decision writes them beside its own.
  Map<String, Object> toFields() => {
    eventField: entry.hex,
    positionField: position,
  };

  /// The item as an object of its own.
  Map<String, Object> toJson() => toFields();

  @override
  bool operator ==(Object other) =>
      other is DeliveryItem &&
      other.entry == entry &&
      other.position == position;

  @override
  int get hashCode => Object.hash(entry, position);

  @override
  String toString() => '${entry.hex}#$position';
}
