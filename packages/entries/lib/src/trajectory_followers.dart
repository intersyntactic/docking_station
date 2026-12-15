/// Reading the docking station's entries for what a follower of
/// trajectories acts on: a version of the rules table, a trajectory starting
/// and its makeup, an event going on one, a mission ending, a trajectory
/// closing, a person choosing a trajectory's call settings. For the airlock,
/// which enforces the rules and each trajectory's makeup and learns both
/// from the logbook, and the trajectory runner, which hands each trajectory's
/// events to its loop.
///
/// The operator writes rules version 1 before the docking station admits
/// anything, and the docking station admits nothing until one is written, so
/// in logbook order every trajectory's start comes after some
/// [RulesVersionRead]. A follower that meets a [TrajectoryStarts] before any
/// rules version is reading a logbook not written that way, and treats the
/// start as unreadable.
///
/// An entry's `translatedEvent` is what strangers sent, made into a node.
/// No follower needs what they said, so only its `case`, its two addresses
/// and its conversation endpoint are read and the rest is never decoded: nothing
/// here imports the packages that decode it, and a test holds that. Every
/// other field is read as strictly as `decodeDecision` reads it, except an
/// `event-not-admitted-to-mission` entry's, which no follower acts on.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_shapes/is_shapes.dart'
    show DecidedBy, EntryId, MissionId, TrajectoryId;

// The case of a translated event, the refusal types and a settings
// choice's parts alone: the package's main library also decodes the
// translated event.
import 'package:is_relayed_event_vocabulary/refusal.dart';
import 'package:is_relayed_event_vocabulary/translated_event_case.dart';

// The conversation endpoint alone: the package's main library also decodes what
// people said, which the airlock must never load.
import 'package:is_conversation_vocabulary/reply_endpoint.dart'
    show AddressInExternalSystem, ReplyEndpoint, decodeReplyEndpoint;

import 'call_settings_chosen.dart';
import 'delivery_item.dart';
import 'decision_format.dart';
import 'operator_name.dart';
import 'refusal.dart';

/// What an entry the docking station writes says to a follower of
/// trajectories, with a trajectory's makeup read as [M] and a rules table as
/// [T]. Every entry reads as exactly one case, so a follower can pass it
/// every entry and switch on the result. A reader that enforces rules must
/// stop on [UnreadableForTrajectoryFollowers]: a trajectory it skipped is
/// one whose makeup it never learnt, and a rules version it skipped is a
/// withdrawal it never saw.
sealed class DecisionReadForTrajectoryFollowers<M, T> {
  const DecisionReadForTrajectoryFollowers();
}

/// A version of the rules table, [table], named [version]: the hash of the
/// entry that wrote it, which a decision under it records, so flight_rules'
/// `RulesVersion(version, table)` takes it as it is. It holds for every
/// action proposed after it in logbook order, until the next version.
final class RulesVersionRead<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const RulesVersionRead({required this.version, required this.table});

  final EntryId version;
  final T table;
}

/// The entry admits [event] and starts [trajectory] with it, in [mission],
/// made up of [trajectoryMakeup], with its posts going to [conversationEndpoint].
final class TrajectoryStarts<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const TrajectoryStarts({
    required this.event,
    required this.by,
    required this.trajectory,
    required this.mission,
    required this.address,
    required this.containingAddress,
    required this.trajectoryMakeup,
    required this.conversationEndpoint,
  });

  /// The event admitted: its delivery entry and its position there.
  final DeliveryItem event;
  final DecidedBy by;
  final TrajectoryId trajectory;
  final MissionId mission;

  /// Where the event that started it was said, in its external system.
  final AddressInExternalSystem address;

  /// The address [address] sits inside, such as a thread's channel; null
  /// when it sits inside none. `missionAddress` of the two is the address
  /// the rules table's `where` is matched against.
  final AddressInExternalSystem? containingAddress;

  final M trajectoryMakeup;

  /// Where replies to the event that started it go; null when its module
  /// named none.
  final ReplyEndpoint? conversationEndpoint;
}

/// The entry admits [event] onto [trajectory], one already started.
final class EventGoesOnTrajectory<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const EventGoesOnTrajectory({
    required this.event,
    required this.by,
    required this.trajectory,
  });

  final DeliveryItem event;
  final DecidedBy by;
  final TrajectoryId trajectory;
}

/// The entry admits [event] into [mission] and starts no trajectory: a
/// join.
final class EventJoinsMission<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const EventJoinsMission({
    required this.event,
    required this.by,
    required this.mission,
  });

  final DeliveryItem event;
  final DecidedBy by;
  final MissionId mission;
}

/// An `event-not-admitted-to-mission` entry: nothing came of its event.
/// Only its format, `event`, `position` and `by` are checked.
final class EventNotAdmittedRead<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const EventNotAdmittedRead();
}

/// The entry ends [mission], and with it every trajectory in it.
final class MissionEndedRead<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const MissionEndedRead({required this.mission});

  final MissionId mission;
}

/// The entry closes [trajectory], in [mission], whether a person asked or
/// an operator closed it. `decodeDecision` reads which, and why.
final class TrajectoryClosedRead<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const TrajectoryClosedRead({required this.trajectory, required this.mission});

  final TrajectoryId trajectory;
  final MissionId mission;
}

/// A `call-settings-chosen` entry, named [entry] (its own hash, which the
/// airlock's decision on it records): [choice], for the airlock to judge
/// against the newest rules version. Read strictly, as
/// [CallSettingsChosen.fromJson] reads it.
final class CallSettingsChosenRead<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const CallSettingsChosenRead({required this.entry, required this.choice});

  final EntryId entry;
  final CallSettingsChosen choice;
}

/// The entry's kind is none the docking station writes.
final class NotADecision<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const NotADecision();
}

/// The entry has a kind the docking station writes, but is not one
/// `encodeDecision` writes, for the reason [why].
final class UnreadableForTrajectoryFollowers<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const UnreadableForTrajectoryFollowers(this.why);

  final String why;

  @override
  String toString() => 'UnreadableForTrajectoryFollowers: $why';
}

/// The kinds of entry the docking station writes, as their headers name
/// them. `DockingStationEntryKind` holds the same six, but its library loads
/// what decodes what people said; a test holds that the two agree.
enum DecisionKindForTrajectoryFollowers {
  rulesVersion('rules-version'),
  callSettingsChosen('call-settings-chosen'),
  eventAdmittedToMission('event-admitted-to-mission'),
  eventNotAdmittedToMission('event-not-admitted-to-mission'),
  missionEnded('mission-ended'),
  trajectoryClosed('trajectory-closed');

  const DecisionKindForTrajectoryFollowers(this.wire);

  final String wire;

  static final _byWire = {for (final k in values) k.wire: k};

  /// The kind [wire] names; null for one the docking station doesn't write.
  static DecisionKindForTrajectoryFollowers? parse(String wire) =>
      _byWire[wire];
}

/// The logbook entry [entry] (its bytes as the logbook holds them, the
/// `<kind>\n<previous>\n` header included), read for what a follower of
/// trajectories acts on. [logbookId] is the id the logbook gave it, which a
/// rules version, a settings choice, and the trajectory or mission an
/// admitted event starts are named by: only the logbook makes an entry's id,
/// so nothing here hashes bytes into one. [trajectoryMakeup]
/// reads a trajectory's makeup and [rulesTable] a rules version's table,
/// each throwing a [FormatException] for JSON that isn't one, as
/// flight_rules' `TrajectoryMakeup.fromJson` and `RulesTable.fromJson` do.
DecisionReadForTrajectoryFollowers<M, T> readForTrajectoryFollowers<M, T>(
  Uint8List entry, {
  required ObjectId logbookId,
  required M Function(JsonObject json) trajectoryMakeup,
  required T Function(JsonObject json) rulesTable,
}) {
  // An ObjectId always holds a well-formed hash, so its hex always parses.
  final entryId = EntryId.parse(logbookId.hex)!;
  UnreadableForTrajectoryFollowers<M, T> unreadable(String why) =>
      UnreadableForTrajectoryFollowers(why);

  final first = entry.indexOf(0x0a);
  final second = first < 0 ? -1 : entry.indexOf(0x0a, first + 1);
  if (second < 0) return unreadable('no `<kind>\\n<previous>\\n` header');
  final kind = DecisionKindForTrajectoryFollowers.parse(
    ascii.decode(Uint8List.sublistView(entry, 0, first), allowInvalid: true),
  );
  if (kind == null) return NotADecision();

  final JsonObject written;
  try {
    written = JsonObject.decode(
      utf8.decode(Uint8List.sublistView(entry, second + 1)),
    );
  } on FormatException {
    return unreadable('not a JSON object');
  }
  // A rules version's body is the table itself, in the table's own format.
  if (kind == DecisionKindForTrajectoryFollowers.rulesVersion) {
    try {
      return RulesVersionRead(version: entryId, table: rulesTable(written));
    } on FormatException {
      return unreadable('not a rules table');
    }
  }
  // A settings choice names its own format, apart from the decisions'.
  if (kind == DecisionKindForTrajectoryFollowers.callSettingsChosen) {
    try {
      return CallSettingsChosenRead(
        entry: entryId,
        choice: CallSettingsChosen.fromJson(written),
      );
    } on RefusalHoldingNoSentText catch (e) {
      return unreadable('not a settings choice: ${e.message}');
    } on FormatException {
      return unreadable('not a settings choice');
    }
  }
  final json = withoutKnownDecisionFormat(written);
  if (json == null) {
    return unreadable('`$decisionFormatField` is not a format this reads');
  }
  final by = switch (json.raw('by')) {
    final String name => DecidedBy.values.asNameMap()[name],
    _ => null,
  };
  if (by == null) return unreadable('`by` is not who decided');

  // A close by an operator is the one decision at no event.
  if (kind == DecisionKindForTrajectoryFollowers.trajectoryClosed &&
      !json.has('event')) {
    return _closedByOperator(by, json) ??
        unreadable('not a close by an operator');
  }
  final event = DeliveryItem.readFields(json);
  if (event == null) {
    return unreadable('`event` and `position` are not a delivery item');
  }

  return switch (kind) {
    // Returned above, before the fields only a decision has.
    DecisionKindForTrajectoryFollowers.rulesVersion => unreadable(
      'a rules version read as a decision',
    ),
    DecisionKindForTrajectoryFollowers.callSettingsChosen => unreadable(
      'a settings choice read as a decision',
    ),
    DecisionKindForTrajectoryFollowers.eventAdmittedToMission => _admitted(
      entryId,
      event,
      by,
      json,
      trajectoryMakeup,
    ),
    DecisionKindForTrajectoryFollowers.eventNotAdmittedToMission =>
      EventNotAdmittedRead(),
    DecisionKindForTrajectoryFollowers.missionEnded => switch (_id(
      json,
      'mission',
      MissionId.parse,
    )) {
      final mission? when json.keys.length == 4 => MissionEndedRead(
        mission: mission,
      ),
      _ => unreadable(
        'not a mission ended: `event`, `position`, `by`, `mission`',
      ),
    },
    DecisionKindForTrajectoryFollowers.trajectoryClosed =>
      _closedBecausePersonAsked(json) ??
          unreadable('not a close a person asked for'),
  };
}

/// [json]'s [field], read by [parse]; null when it isn't one.
T? _id<T>(JsonObject json, String field, T? Function(String) parse) =>
    switch (json.raw(field)) {
      final String text => parse(text),
      _ => null,
    };

/// The case [json]'s `translatedEvent` names, without decoding it; null
/// when it names none.
String? _eventCase(JsonObject json) =>
    switch (JsonObject.parse(json.raw('translatedEvent'))?.raw('case')) {
      final String eventCase => eventCase,
      _ => null,
    };

TrajectoryClosedRead<M, T>? _closedBecausePersonAsked<M, T>(JsonObject json) {
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);
  final mission = _id(json, 'mission', MissionId.parse);
  final eventCase = _eventCase(json);
  if (trajectory == null ||
      mission == null ||
      eventCase == null ||
      TranslatedEventCase.parse(eventCase) !=
          TranslatedEventCase.personAskedToCloseTrajectory ||
      json.keys.length != 6) {
    return null;
  }
  return TrajectoryClosedRead(trajectory: trajectory, mission: mission);
}

TrajectoryClosedRead<M, T>? _closedByOperator<M, T>(
  DecidedBy by,
  JsonObject json,
) {
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);
  final mission = _id(json, 'mission', MissionId.parse);
  final operator = _id(json, 'operator', OperatorName.parse);
  final reason = json.raw('reason');
  if (by != DecidedBy.person ||
      trajectory == null ||
      mission == null ||
      operator == null ||
      reason is! String ||
      reason.trim().isEmpty ||
      json.keys.length != 5) {
    return null;
  }
  return TrajectoryClosedRead(trajectory: trajectory, mission: mission);
}

DecisionReadForTrajectoryFollowers<M, T> _admitted<M, T>(
  EntryId entry,
  DeliveryItem event,
  DecidedBy by,
  JsonObject json,
  M Function(JsonObject json) trajectoryMakeup,
) {
  UnreadableForTrajectoryFollowers<M, T> unreadable(String why) =>
      UnreadableForTrajectoryFollowers(why);

  // The case's own fields are these, beside `event`, `position`, `by` and
  // `translatedEvent`, as decodeDecision reads each case.
  UnreadableForTrajectoryFollowers<M, T>? unlessExactly(Set<String> fields) {
    if (json.keys.length == 4 + fields.length && fields.every(json.has)) {
      return null;
    }
    // no-sent-text: [fields] is this file's field names, never a value read.
    return unreadable(
      'not exactly `event`, `by`, `translatedEvent`, '
      '${fields.map((f) => '`$f`').join(', ')}',
    );
  }

  // Which event it is decides where it may go, so a case this version
  // doesn't read is a reason to stop, as decodeDecision refuses it.
  final eventCase = switch (_eventCase(json)) {
    final wire? => TranslatedEventCase.parse(wire),
    null => null,
  };
  if (eventCase == null) {
    return unreadable('`translatedEvent` names no case this reads');
  }
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);

  switch (eventCase) {
    // Something said, on a trajectory already started.
    case TranslatedEventCase.messageSaid when json.has('trajectory'):
      if (trajectory == null) return unreadable('`trajectory` is not an id');
      if (json.raw('startsTurn') is! bool) {
        return unreadable('`startsTurn` is not a bool');
      }
      return unlessExactly({'trajectory', 'startsTurn'}) ??
          EventGoesOnTrajectory(event: event, by: by, trajectory: trajectory);

    // Something said, starting a trajectory: the one way one starts.
    case TranslatedEventCase.messageSaid:
      if (json.raw('startsTrajectory') != true) {
        return unreadable(
          'something said that neither goes on a trajectory nor starts one',
        );
      }
      if (json.raw('startsTurn') != true) {
        return unreadable(
          'a trajectory started by something that starts no '
          'turn',
        );
      }
      final (mission, missionField) = switch ((
        json.has('mission'),
        json.raw('startsMission'),
      )) {
        (true, null) => (_id(json, 'mission', MissionId.parse), 'mission'),
        (false, true) => (MissionId.startedBy(entry), 'startsMission'),
        _ => (null, ''),
      };
      if (mission == null) {
        return unreadable(
          'not exactly one of a `mission` id and `startsMission` true',
        );
      }
      if (unlessExactly({
            'startsTrajectory',
            missionField,
            'trajectoryMakeup',
            'startsTurn',
          })
          case final notExactly?) {
        return notExactly;
      }
      final M makeup;
      final ReplyEndpoint? conversationEndpoint;
      try {
        makeup = _makeup(json, trajectoryMakeup);
        conversationEndpoint = _conversationEndpoint(json);
      } on RefusalHoldingNoSentText catch (e) {
        return unreadable(e.message);
      }
      final (address, containingAddress) = _addresses(json) ?? (null, null);
      if (address == null) {
        return unreadable('`translatedEvent`\'s addresses are not addresses');
      }
      return TrajectoryStarts(
        event: event,
        by: by,
        trajectory: TrajectoryId.startedBy(entry),
        mission: mission,
        address: address,
        containingAddress: containingAddress,
        trajectoryMakeup: makeup,
        conversationEndpoint: conversationEndpoint,
      );

    // A change, a verdict or a settings choice, on the trajectory already
    // there. A settings choice reads as any event on it: its loop is told
    // the airlock's answer from the airlock's own entry.
    case TranslatedEventCase.messageChanged ||
        TranslatedEventCase.shownMessageJudged ||
        TranslatedEventCase.personChoseCallSettings:
      if (json.has('startsTrajectory')) {
        return unreadable(
          'a change, a verdict or a settings choice never starts a trajectory',
        );
      }
      if (trajectory == null) {
        return unreadable(
          'a change, a verdict or a settings choice not on a trajectory id',
        );
      }
      return unlessExactly({'trajectory'}) ??
          EventGoesOnTrajectory(event: event, by: by, trajectory: trajectory);

    // A join, into a mission or starting one, and never a trajectory.
    case TranslatedEventCase.actorsJoinedAddress:
      if (json.has('startsTrajectory') || json.has('trajectory')) {
        return unreadable('a join never starts or goes on a trajectory');
      }
      if (json.has('mission')) {
        final mission = _id(json, 'mission', MissionId.parse);
        if (mission == null) return unreadable('`mission` is not an id');
        return unlessExactly({'mission'}) ??
            EventJoinsMission(event: event, by: by, mission: mission);
      }
      if (json.raw('startsMission') != true) {
        return unreadable(
          'a join that neither goes into a mission nor '
          'starts one',
        );
      }
      if (unlessExactly({'startsMission', 'trajectoryMakeup'})
          case final notExactly?) {
        return notExactly;
      }
      // Read though nothing here returns them, as on anything that starts,
      // so a follower refuses what decodeDecision refuses in the fields it
      // reads. The joiners are never read, as the library doc says.
      try {
        _makeup(json, trajectoryMakeup);
        _conversationEndpoint(json);
      } on RefusalHoldingNoSentText catch (e) {
        return unreadable(e.message);
      }
      return EventJoinsMission(
        event: event,
        by: by,
        mission: MissionId.startedBy(entry),
      );

    case TranslatedEventCase.personAskedToCloseTrajectory:
      return unreadable(
        'a close is a `trajectory-closed` entry, never an '
        'admission',
      );
  }
}

/// [json]'s `trajectoryMakeup`, read by [parse]. Throws a
/// [RefusalHoldingNoSentText] when it is missing or isn't a makeup, and
/// nothing else.
M _makeup<M>(JsonObject json, M Function(JsonObject json) parse) =>
    replacingForeignRefusal(DockingStationPart.trajectoryMakeupParsed, () {
      final object =
          JsonObject.parse(json.raw('trajectoryMakeup')) ??
          (throw refused(DockingStationPart.trajectoryMakeup));
      return parse(object);
    });

/// The conversation endpoint [json]'s `translatedEvent` holds, decoded alone; null
/// when the module named none. Throws a [RefusalHoldingNoSentText] for one
/// that isn't an endpoint, or a translated event that isn't an object, and
/// nothing else.
ReplyEndpoint? _conversationEndpoint(JsonObject json) =>
    replacingForeignRefusal(
      DockingStationPart.translatedEventConversationEndpoint,
      () {
        final event =
            JsonObject.parse(json.raw('translatedEvent')) ??
            (throw refused(DockingStationPart.translatedEvent));
        if (!event.has('conversationEndpoint')) return null;
        return decodeReplyEndpoint(event.value('conversationEndpoint'));
      },
    );

/// The two addresses [json]'s `translatedEvent` holds as plain strings,
/// read without decoding anything else in it; null when either is there but
/// isn't an address, or the first is missing. Every case writes them at its
/// top level: `addressInExternalSystem`, and `containingAddress` only when
/// it has one.
(AddressInExternalSystem, AddressInExternalSystem?)? _addresses(
  JsonObject json,
) {
  final event = JsonObject.parse(json.raw('translatedEvent'));
  if (event == null) return null;
  final address = _id(
    event,
    'addressInExternalSystem',
    AddressInExternalSystem.parse,
  );
  if (address == null) return null;
  if (!event.has('containingAddress')) return (address, null);
  final containing = _id(
    event,
    'containingAddress',
    AddressInExternalSystem.parse,
  );
  return containing == null ? null : (address, containing);
}
