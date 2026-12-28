/// A person's choice of the account, model and effort a trajectory's model
/// calls go out as, which the docking station records as a
/// `call-settings-chosen` entry. It is a fact, not a permission: the flight
/// director judges each choice against the newest rules version, and a choice
/// no row covers changes nothing.
///
/// The logbook's sender table lets only the docking station's user write
/// this kind, so the kind alone proves who wrote it, and no field names the
/// sender.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount;
import 'package:is_relayed_event_vocabulary/call_settings.dart'
    show HowCallSettingsWereChosen, decodeCallSettings, encodeCallSettings;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show ActorId;
import 'package:is_refusal_vocabulary/is_refusal_vocabulary.dart'
    show Refusal, parsedOrRefused;

import 'package:is_content_id/is_content_id.dart' show ObjectId;

import 'event_entry.dart';
import 'refusal.dart';

/// The field a settings choice names its format in, so a field can be added
/// reader first, as decisions do.
const callSettingsChoiceFormatField = 'choiceFormat';

/// The format the docking station writes, and the only one this reads: 3,
/// naming the event by the relay's entry that holds it, `event`, as a
/// relay records one entry for each event.
const callSettingsChoiceFormatWritten = 3;

/// [chooser], acting in the relayed event [event], chose [settings] at
/// [effort] for the model calls on the trajectory [event] was admitted onto,
/// in the way [how] says. The newest allowed choice on a trajectory governs
/// its calls.
///
/// The trajectory is not written here: a follower takes it from the
/// docking station's admission of [event], so a choice cannot name a
/// trajectory other than the one its event went on. A follower that has
/// read no admission of [event] onto an open trajectory acts on nothing.
final class CallSettingsChosen {
  const CallSettingsChosen({
    required this.event,
    required this.chooser,
    required this.settings,
    required this.effort,
    required this.how,
  });

  /// [json] read back, strictly: a format this doesn't read, a key it doesn't
  /// know, or a part that isn't what it names throws a [FormatException]
  /// naming the part.
  factory CallSettingsChosen.fromJson(JsonObject json) {
    if (json.raw(callSettingsChoiceFormatField) !=
        callSettingsChoiceFormatWritten) {
      throw Refusal.of(DockingStationPart.choiceFormat);
    }
    const fields = {
      callSettingsChoiceFormatField,
      eventField,
      'chooser',
      'settings',
      'how',
    };
    if (json.keys.length != fields.length || !fields.every(json.has)) {
      throw Refusal.of(DockingStationPart.choiceFields);
    }
    final (settings, effort) = decodeCallSettings(json.raw('settings'));
    return CallSettingsChosen(
      event:
          eventEntryIn(json) ??
          (throw Refusal.of(DockingStationPart.choiceEvent)),
      chooser: parsedOrRefused(
        json,
        DockingStationPart.choiceChooser,
        ActorId.parse,
      ),
      settings: settings,
      effort: effort,
      how: HowCallSettingsWereChosen.fromJson(json.raw('how')),
    );
  }

  /// The relayed event the person acted in: the relay's entry that holds
  /// it. Its admission says which trajectory the choice is for.
  final ObjectId event;

  /// The account the person chose from, as the event recorded it.
  final ActorId chooser;

  final ModelAndAccount settings;

  /// Always a level: the one the dialog showed when the person changed
  /// nothing, so a choice never leaves the effort to the model's default.
  final Effort effort;

  final HowCallSettingsWereChosen how;

  JsonObject toJson() => JsonObject.of({
    callSettingsChoiceFormatField: callSettingsChoiceFormatWritten,
    eventField: event.hex,
    'chooser': chooser.value,
    'settings': encodeCallSettings(settings, effort),
    'how': how.toJson(),
  });
}
