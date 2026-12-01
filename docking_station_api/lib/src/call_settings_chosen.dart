/// A person's choice of the sign-in, model and effort a trajectory's model
/// calls go out as, which the docking station records as a
/// `call-settings-chosen` entry. It is a fact, not a permission: the airlock
/// judges each choice against the newest rules version, and a choice no row
/// covers changes nothing.
///
/// The logbook's sender table lets only the docking station's user write
/// this kind, so the kind alone proves who wrote it, and no field names the
/// sender.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndSignIn;
import 'package:is_shapes/is_shapes.dart' show ActorId;

/// The field a settings choice names its format in, so a field can be added
/// reader first, as decisions do.
const callSettingsChoiceFormatField = 'choiceFormat';

/// The format the docking station writes, and the only one this reads.
const callSettingsChoiceFormatWritten = 1;

/// [chooser], acting in the relayed entry [event], chose [settings] at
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
      throw FormatException(
        '`$callSettingsChoiceFormatField` is a format this does not read: '
        '${json.raw(callSettingsChoiceFormatField)}',
      );
    }
    const fields = {
      callSettingsChoiceFormatField,
      'event',
      'chooser',
      'settings',
      'how',
    };
    if (json.keys.length != fields.length || !fields.every(json.has)) {
      throw FormatException(
        'not exactly ${fields.map((f) => '`$f`').join(', ')}: '
        '${json.keys.join(', ')}',
      );
    }
    final (settings, effort) = decodeCallSettings(json.raw('settings'));
    return CallSettingsChosen(
      event: _read(json, 'event', ObjectId.parse, 'an entry hash'),
      chooser: _read(json, 'chooser', ActorId.parse, 'an actor'),
      settings: settings,
      effort: effort,
      how: HowCallSettingsWereChosen.fromJson(json.raw('how')),
    );
  }

  /// The relayed entry the person acted in, by its hash. Its admission says
  /// which trajectory the choice is for.
  final ObjectId event;

  /// The account the person chose from, as the event recorded it.
  final ActorId chooser;

  final ModelAndSignIn settings;

  /// Always a level: the one the dialog showed when the person changed
  /// nothing, so a choice never leaves the effort to the model's default.
  final Effort effort;

  final HowCallSettingsWereChosen how;

  JsonObject toJson() => JsonObject.of({
    callSettingsChoiceFormatField: callSettingsChoiceFormatWritten,
    'event': event.hex,
    'chooser': chooser.value,
    'settings': encodeCallSettings(settings, effort),
    'how': how.toJson(),
  });
}

/// How a person made a settings choice: [ChosenInDialog],
/// [ChosenFromMenuInMessage], or [AcceptedProposal] of settings someone else
/// proposed. It is a record of where the choice came from; the airlock
/// judges the settings alone.
sealed class HowCallSettingsWereChosen {
  const HowCallSettingsWereChosen();

  /// A bare word for a case with no value, a one-key object for a case with
  /// one, as flight_rules spells its cases. The choice entry and the
  /// translated event a module writes for a choice both carry it.
  Object toJson();

  /// [raw] read back as [toJson] wrote it; a [FormatException] for anything
  /// else.
  static HowCallSettingsWereChosen fromJson(Object? raw) {
    if (raw == ChosenInDialog._wire) return const ChosenInDialog();
    if (raw == ChosenFromMenuInMessage._wire) {
      return const ChosenFromMenuInMessage();
    }
    final object = JsonObject.parse(raw);
    if (object != null &&
        object.keys.length == 1 &&
        object.has(AcceptedProposal._wire)) {
      return switch (object.raw(AcceptedProposal._wire)) {
        final String hex? when ObjectId.parse(hex) != null => AcceptedProposal(
          ObjectId.parse(hex)!,
        ),
        _ => throw const FormatException('`how.accepted` is not an entry hash'),
      };
    }
    throw FormatException(
      '`how` is none of "${ChosenInDialog._wire}", '
      '"${ChosenFromMenuInMessage._wire}" and '
      '{"${AcceptedProposal._wire}": <entry hash>}: $raw',
    );
  }
}

/// The person picked the settings in a settings dialog, such as Teams'.
final class ChosenInDialog extends HowCallSettingsWereChosen {
  const ChosenInDialog();

  static const _wire = 'chosenInDialog';

  @override
  Object toJson() => _wire;
}

/// The person picked the settings from menus in a message sent to them,
/// such as the model and effort selects Slack shows after its message
/// shortcut. The effort menu has a default, so the choice still names a
/// level.
final class ChosenFromMenuInMessage extends HowCallSettingsWereChosen {
  const ChosenFromMenuInMessage();

  static const _wire = 'chosenFromMenuInMessage';

  @override
  Object toJson() => _wire;
}

/// The person accepted the settings the entry [proposal] proposed. The
/// choice holds the exact settings accepted, so a yes can't bind settings
/// swapped in after it.
final class AcceptedProposal extends HowCallSettingsWereChosen {
  const AcceptedProposal(this.proposal);

  static const _wire = 'accepted';

  final ObjectId proposal;

  @override
  Object toJson() => {_wire: proposal.hex};
}

T _read<T>(
  JsonObject json,
  String field,
  T? Function(String) parse,
  String wanted,
) =>
    switch (json.raw(field)) {
      final String text => parse(text),
      _ => null,
    } ??
    (throw FormatException('`$field` is not $wanted'));

/// [settings] and [effort] as a choice's `settings` field writes them: the
/// sign-in and model, and the effort beside them. The choice entry and the
/// translated event a module writes for a choice share it.
Map<String, Object?> encodeCallSettings(
  ModelAndSignIn settings,
  Effort effort,
) => {...settings.toJson(), 'effort': effort.wire};

/// `settings` read back as [encodeCallSettings] wrote it; a
/// [FormatException] naming the part for anything else.
(ModelAndSignIn, Effort) decodeCallSettings(Object? raw) {
  final object = JsonObject.parse(raw);
  if (object == null) {
    throw const FormatException('`settings` is not a JSON object');
  }
  final effort = Effort.parse(object.raw('effort'));
  if (effort == null) {
    throw const FormatException('`settings.effort` is not an effort level');
  }
  try {
    return (ModelAndSignIn.fromJson(object.without(const {'effort'})), effort);
  } on FormatException catch (e) {
    throw FormatException('`settings`: ${e.message}');
  }
}
