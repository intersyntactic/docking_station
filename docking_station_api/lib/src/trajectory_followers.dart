/// Reading the docking station's decision entries for what a follower of
/// trajectories acts on: a trajectory starting and its rules, an event going
/// on one, a mission ending, a trajectory closing. For the airlock, which
/// enforces each trajectory's rules and learns them from the logbook, and
/// the loop launcher, which hands each trajectory's events to its loop.
///
/// An entry's `translatedEvent` is what strangers sent, made into a node.
/// No follower needs it, so only its `case` is read and it is never
/// decoded: nothing here imports the packages that decode it, and a test
/// holds that. Every other field is read as strictly as `decodeDecision`
/// reads it, except an `event-not-admitted-to-mission` entry's, which no
/// follower acts on.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_shapes/is_shapes.dart'
    show DecidedBy, MissionId, TrajectoryId;

// The reply endpoint alone: the package's main library also decodes what
// people said, which the airlock must never load.
import 'package:is_conversation_vocabulary/reply_endpoint.dart'
    show ReplyEndpoint, decodeReplyEndpoint;

import 'decision_format.dart';
import 'operator_name.dart';
import 'translated_event_case.dart';

/// What a decision entry says to a follower of trajectories. Every entry
/// reads as exactly one case, so a follower can pass it every entry and
/// switch on the result. A reader that enforces rules must stop on
/// [UnreadableForTrajectoryFollowers]: a trajectory it skipped is one whose
/// rules it never learnt.
sealed class DecisionReadForTrajectoryFollowers<R> {
  const DecisionReadForTrajectoryFollowers();
}

/// The entry admits [event] and starts [trajectory] with it, in [mission],
/// under [rules], with its replies going to [replyEndpoint].
final class TrajectoryStarts<R> extends DecisionReadForTrajectoryFollowers<R> {
  const TrajectoryStarts({
    required this.event,
    required this.by,
    required this.trajectory,
    required this.mission,
    required this.rules,
    required this.replyEndpoint,
  });

  /// The event admitted, by its entry's hash.
  final ObjectId event;
  final DecidedBy by;
  final TrajectoryId trajectory;
  final MissionId mission;
  final R rules;

  /// Where replies to the event that started it go; null when its module
  /// named none.
  final ReplyEndpoint? replyEndpoint;
}

/// The entry admits [event] onto [trajectory], one already started.
final class EventGoesOnTrajectory<R>
    extends DecisionReadForTrajectoryFollowers<R> {
  const EventGoesOnTrajectory({
    required this.event,
    required this.by,
    required this.trajectory,
  });

  final ObjectId event;
  final DecidedBy by;
  final TrajectoryId trajectory;
}

/// The entry admits [event] into [mission] and starts no trajectory: a
/// join.
final class EventJoinsMission<R> extends DecisionReadForTrajectoryFollowers<R> {
  const EventJoinsMission({
    required this.event,
    required this.by,
    required this.mission,
  });

  final ObjectId event;
  final DecidedBy by;
  final MissionId mission;
}

/// An `event-not-admitted-to-mission` entry: nothing came of its event.
/// Only its format, `event` and `by` are checked.
final class EventNotAdmittedRead<R>
    extends DecisionReadForTrajectoryFollowers<R> {
  const EventNotAdmittedRead();
}

/// The entry ends [mission], and with it every trajectory in it.
final class MissionEndedRead<R> extends DecisionReadForTrajectoryFollowers<R> {
  const MissionEndedRead({required this.mission});

  final MissionId mission;
}

/// The entry closes [trajectory], in [mission], whether a person asked or
/// an operator closed it. `decodeDecision` reads which, and why.
final class TrajectoryClosedRead<R>
    extends DecisionReadForTrajectoryFollowers<R> {
  const TrajectoryClosedRead({required this.trajectory, required this.mission});

  final TrajectoryId trajectory;
  final MissionId mission;
}

/// The entry's kind is none the docking station writes.
final class NotADecision<R> extends DecisionReadForTrajectoryFollowers<R> {
  const NotADecision();
}

/// The entry has a kind the docking station writes, but is not one
/// `encodeDecision` writes, for the reason [why].
final class UnreadableForTrajectoryFollowers<R>
    extends DecisionReadForTrajectoryFollowers<R> {
  const UnreadableForTrajectoryFollowers(this.why);

  final String why;

  @override
  String toString() => 'UnreadableForTrajectoryFollowers: $why';
}

/// The kinds of entry the docking station writes, as their headers name
/// them. `DecisionEntryKind` holds the same four, but its library loads what
/// decodes what people said; a test holds that the two agree.
enum DecisionKindForTrajectoryFollowers {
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
/// `<kind>\n<previous>\n` header included, which its ids are hashes of),
/// read for what a follower of trajectories acts on. [rules] reads the
/// rules from their JSON, null when they aren't rules.
DecisionReadForTrajectoryFollowers<R> readForTrajectoryFollowers<R>(
  Uint8List entry, {
  required R? Function(Object? json) rules,
}) {
  UnreadableForTrajectoryFollowers<R> unreadable(String why) =>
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
  } on FormatException catch (e) {
    return unreadable('not a JSON object: ${e.message}');
  }
  final json = withoutKnownDecisionFormat(written);
  if (json == null) {
    return unreadable(
      '`$decisionFormatField` is a format this does not read: '
      '${written.raw(decisionFormatField)}',
    );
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
  final event = switch (json.raw('event')) {
    final String hex => ObjectId.parse(hex),
    _ => null,
  };
  if (event == null) return unreadable('`event` is not an entry hash');

  return switch (kind) {
    DecisionKindForTrajectoryFollowers.eventAdmittedToMission => _admitted(
      entry,
      event,
      by,
      json,
      rules,
    ),
    DecisionKindForTrajectoryFollowers.eventNotAdmittedToMission =>
      EventNotAdmittedRead(),
    DecisionKindForTrajectoryFollowers.missionEnded => switch (_id(
      json,
      'mission',
      MissionId.parse,
    )) {
      final mission? when json.keys.length == 3 => MissionEndedRead(
        mission: mission,
      ),
      _ => unreadable('not a mission ended: `event`, `by`, `mission`'),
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

TrajectoryClosedRead<R>? _closedBecausePersonAsked<R>(JsonObject json) {
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);
  final mission = _id(json, 'mission', MissionId.parse);
  final eventCase = _eventCase(json);
  if (trajectory == null ||
      mission == null ||
      eventCase == null ||
      TranslatedEventCase.parse(eventCase) !=
          TranslatedEventCase.personAskedToCloseTrajectory ||
      json.keys.length != 5) {
    return null;
  }
  return TrajectoryClosedRead(trajectory: trajectory, mission: mission);
}

TrajectoryClosedRead<R>? _closedByOperator<R>(DecidedBy by, JsonObject json) {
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

DecisionReadForTrajectoryFollowers<R> _admitted<R>(
  Uint8List entry,
  ObjectId event,
  DecidedBy by,
  JsonObject json,
  R? Function(Object? json) rules,
) {
  UnreadableForTrajectoryFollowers<R> unreadable(String why) =>
      UnreadableForTrajectoryFollowers(why);

  final fields = {'event', 'by', 'translatedEvent'};
  final eventCase = _eventCase(json);
  if (eventCase == null) {
    return unreadable('`translatedEvent` names no case');
  }

  // Where it goes: under a trajectory, or into a mission, starting a trajectory
  // or not.
  TrajectoryId? onTrajectory;
  MissionId? inMission;
  var startsMission = false;
  var startsTrajectory = false;
  if (json.has('trajectory')) {
    onTrajectory = _id(json, 'trajectory', TrajectoryId.parse);
    if (onTrajectory == null) return unreadable('`trajectory` is not an id');
    fields.add('trajectory');
  } else {
    if (json.has('mission') == json.has('startsMission')) {
      return unreadable('not exactly one of `mission` and `startsMission`');
    }
    if (json.has('mission')) {
      inMission = _id(json, 'mission', MissionId.parse);
      if (inMission == null) return unreadable('`mission` is not an id');
      fields.add('mission');
    } else {
      if (json.raw('startsMission') != true) {
        return unreadable('`startsMission` is not true');
      }
      startsMission = true;
      fields.add('startsMission');
    }
    if (json.has('startsTrajectory')) {
      if (json.raw('startsTrajectory') != true) {
        return unreadable('`startsTrajectory` is not true');
      }
      startsTrajectory = true;
      fields.add('startsTrajectory');
    }
  }

  // Rules exactly when it starts a mission or a trajectory, as
  // EventAdmittedToMission.
  final R? read;
  if (json.has('rules')) {
    read = rules(json.raw('rules'));
    if (read == null) return unreadable('`rules` are not rules');
    fields.add('rules');
  } else {
    read = null;
  }
  if ((read != null) != (startsTrajectory || startsMission)) {
    return unreadable('`rules` not given exactly when something starts');
  }

  // Where replies go: only beside rules, and read without decoding the
  // translated event it is copied from.
  ReplyEndpoint? replyEndpoint;
  if (json.has('replyEndpoint')) {
    if (read == null) {
      return unreadable('`replyEndpoint` on an entry that starts nothing');
    }
    try {
      replyEndpoint = decodeReplyEndpoint(
        json.raw('replyEndpoint'),
        'replyEndpoint',
      );
    } on FormatException catch (e) {
      return unreadable(e.message);
    }
    fields.add('replyEndpoint');
  }

  // Whether it starts a turn, exactly for something said, and never
  // false on a trajectory's start.
  // A case this version doesn't know is still no reason to stop: only its
  // being something said changes what the entry must hold.
  final said =
      TranslatedEventCase.parse(eventCase) == TranslatedEventCase.messageSaid;
  if (json.has('startsTurn') != said) {
    return unreadable('`startsTurn` not given exactly for something said');
  }
  if (said) {
    final startsTurn = json.raw('startsTurn');
    if (startsTurn is! bool) return unreadable('`startsTurn` is not a bool');
    if (startsTrajectory && !startsTurn) {
      return unreadable('a path started by something that starts no turn');
    }
    fields.add('startsTurn');
  }

  if (json.keys.length != fields.length) {
    return unreadable(
      'fields beyond ${fields.join(', ')}: '
      '${json.keys.where((k) => !fields.contains(k)).join(', ')}',
    );
  }
  if (onTrajectory != null) {
    return EventGoesOnTrajectory(
      event: event,
      by: by,
      trajectory: onTrajectory,
    );
  }
  final mission = inMission ?? MissionId.of(entry);
  if (!startsTrajectory) {
    return EventJoinsMission(event: event, by: by, mission: mission);
  }
  // Never null here: rules are given exactly when something starts.
  if (read == null) return unreadable('a trajectory start with no `rules`');
  return TrajectoryStarts(
    event: event,
    by: by,
    trajectory: TrajectoryId.of(entry),
    mission: mission,
    rules: read,
    replyEndpoint: replyEndpoint,
  );
}
