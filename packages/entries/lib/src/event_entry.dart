/// The entry a decision names as its cause: the relay's entry holding the
/// event it is at, or the deck chief's entry a close answers.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;

/// The field naming the event's entry, by its hash.
const eventField = 'event';

/// The entry [json]'s [eventField] names; null unless it is an entry hash.
ObjectId? eventEntryIn(JsonObject json) => _entryIn(json, eventField);

/// The field naming the deck chief's entry, by its hash, in a close because
/// the deck chief stopped or refused the trajectory. Only that close has it.
const deckChiefEntryField = 'deckChiefEntry';

/// The entry [json]'s [deckChiefEntryField] names; null unless it is an entry
/// hash.
ObjectId? deckChiefEntryIn(JsonObject json) =>
    _entryIn(json, deckChiefEntryField);

ObjectId? _entryIn(JsonObject json, String field) => switch (json.raw(field)) {
  final String hex => ObjectId.parse(hex),
  _ => null,
};
