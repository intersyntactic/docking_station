/// The event a decision is at, named by the hash of the relay's entry that
/// holds it. A relay records one entry for each event it translated.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;

/// The field naming the event's entry, by its hash.
const eventField = 'event';

/// The entry [json]'s [eventField] names; null unless it is an entry hash.
ObjectId? eventEntryIn(JsonObject json) => switch (json.raw(eventField)) {
  final String hex => ObjectId.parse(hex),
  _ => null,
};
