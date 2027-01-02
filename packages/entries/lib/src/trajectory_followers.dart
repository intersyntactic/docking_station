/// Reading the docking station's entries for what a follower of
/// trajectories acts on: a version of the rules table, a trajectory starting
/// and its makeup, an event going on one, a mission ending, a trajectory
/// closing, a person choosing a trajectory's call settings. For the flight
/// director, which enforces the rules and each trajectory's makeup and learns
/// both from the logbook, and the trajectory runner, which hands each
/// trajectory's events to its loop.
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
/// and its post endpoint are read and the rest is never decoded: nothing
/// here imports the packages that decode it, and a test holds that. Every
/// other field is read as strictly as `decodeDecision` reads it, except an
/// `event-not-admitted-to-mission` entry's, which no follower acts on, and
/// a join's makeup, which starts no trajectory.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy, EntryId, MissionId, TrajectoryId;

import 'package:is_refusal_vocabulary/is_refusal_vocabulary.dart';
// The case of a translated event alone: the package's main library also
// decodes the translated event.
import 'package:is_relayed_event_vocabulary/translated_event_case.dart';

// The post endpoint alone: the package's main library also decodes what
// people said, which the flight director must never load.
import 'package:is_conversation_vocabulary/post_endpoint.dart'
    show
        AddressInExternalSystem,
        ApprovalCardSecretSha256,
        PostEndpoint,
        ServerAssignedMessageId,
        decodePostEndpoint;

import 'call_settings_chosen.dart';
import 'event_entry.dart';
import 'decision_format.dart';
import 'operator_name.dart';
import 'refusal.dart';

/// What an entry the docking station writes says to a follower of
/// trajectories, with a trajectory's makeup read as [M] and a rules table as
/// [T]. Every entry reads as exactly one case, so a follower can pass it
/// every entry and switch on the result. No follower may pass over an
/// [UnreadableForTrajectoryFollowers] as if it weren't there; each of its
/// cases says what the follower does instead.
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
/// made up of [trajectoryMakeup], with its posts going to [postEndpoint].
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
    required this.postEndpoint,
  });

  /// The event admitted: the relay's entry that holds it.
  final ObjectId event;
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

  /// Where the trajectory's posts go; null when its module
  /// named none.
  final PostEndpoint? postEndpoint;
}

/// The entry admits [event] onto [trajectory], one already started.
final class EventGoesOnTrajectory<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const EventGoesOnTrajectory({
    required this.event,
    required this.by,
    required this.trajectory,
  });

  final ObjectId event;
  final DecidedBy by;
  final TrajectoryId trajectory;
}

/// The entry admits [event], a person's verdict, onto [trajectory]: [from]
/// judged the post the agent showed them whose server-given id is [to], as
/// [verdict], pressing a button whose secret has the sha256
/// [approvalCardSecretSha256]. Each button of a card has its own secret, so
/// a follower compares the hash with that of the button [verdict] names:
/// matching either one would let a refusal's secret approve. The hash alone is
/// not enough: a follower also checks that [to] is that card's post on
/// [trajectory], and that [from] may answer it.
final class VerdictGoesOnTrajectory<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const VerdictGoesOnTrajectory({
    required this.event,
    required this.by,
    required this.trajectory,
    required this.from,
    required this.to,
    required this.approvalCardSecretSha256,
    required this.verdict,
  });

  final ObjectId event;
  final DecidedBy by;
  final TrajectoryId trajectory;
  final ActorId from;
  final ServerAssignedMessageId to;
  final ApprovalCardSecretSha256 approvalCardSecretSha256;
  final ShownMessageVerdictKind verdict;
}

/// Which verdict a person gave on a post they were shown: one for each
/// button an approval card has.
enum ShownMessageVerdictKind {
  approved('ApprovedVerdict'),
  heldOff('HeldOffVerdict');

  const ShownMessageVerdictKind(this.shape);

  /// The verdict's `shape`, as is_conversation_vocabulary writes it.
  final String shape;

  static final _byShape = {for (final kind in values) kind.shape: kind};

  /// The kind [shape] names; null for any other string.
  static ShownMessageVerdictKind? parse(String shape) => _byShape[shape];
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

  final ObjectId event;
  final DecidedBy by;
  final MissionId mission;
}

/// An `event-not-admitted-to-mission` entry: nothing came of its event.
/// Only its format, `event` and `by` are checked.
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

/// The entry closes [trajectory], in [mission], whether a person asked, an
/// operator closed it, or the deck chief had stopped or refused it.
/// `decodeDecision` reads which, and why.
final class TrajectoryClosedRead<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const TrajectoryClosedRead({required this.trajectory, required this.mission});

  final TrajectoryId trajectory;
  final MissionId mission;
}

/// A `call-settings-chosen` entry, named [entry] (its own hash, which the
/// flight director's decision on it records): [choice], for the flight director
/// to judge against the newest rules version. Read strictly, as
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

/// The entry has a kind the docking station writes, or no header to name
/// one, but is not an entry the docking station writes, for the reason [why].
sealed class UnreadableForTrajectoryFollowers<M, T>
    extends DecisionReadForTrajectoryFollowers<M, T> {
  const UnreadableForTrajectoryFollowers(this.why);

  final Refusal why;

  @override
  String toString() => 'UnreadableForTrajectoryFollowers: ${why.message}';
}

/// The entry starts [trajectory], in [mission], but its makeup, its post
/// endpoint or its addresses can't be read. A follower refuses [trajectory]
/// alone: what it may do was never learnt, and no other trajectory depends
/// on this entry. [mission]'s end ends it, as it does any other.
final class UnreadableTrajectoryStart<M, T>
    extends UnreadableForTrajectoryFollowers<M, T> {
  const UnreadableTrajectoryStart(
    super.why, {
    required this.trajectory,
    required this.mission,
  });

  final TrajectoryId trajectory;
  final MissionId mission;
}

/// The entry is a version of the rules table that can't be read. It may
/// withdraw what the version before it allowed, so a follower grants nothing
/// and starts nothing under the older one, until a version it can read.
final class UnreadableRulesVersion<M, T>
    extends UnreadableForTrajectoryFollowers<M, T> {
  const UnreadableRulesVersion(super.why);
}

/// The entry admits something onto [trajectory], already started, but can't be
/// read. A follower stops [trajectory] alone: it would otherwise run on
/// without knowing what it missed. The docking station isn't told, and may
/// admit more onto it, so a follower remembers each trajectory it stopped or
/// refused, or that closed, and passes over later ones about it. At one about
/// a trajectory it never met, it stops itself, as at an
/// [OtherEntryUnreadable].
final class UnreadableEventOnTrajectory<M, T>
    extends UnreadableForTrajectoryFollowers<M, T> {
  const UnreadableEventOnTrajectory(super.why, {required this.trajectory});

  final TrajectoryId trajectory;
}

/// The entry closes [trajectory], but who closed it, why or its mission can't
/// be read. A follower takes it as the close, also of a trajectory it stopped
/// or refused. At one about a trajectory it never met, it stops itself, as at
/// an [OtherEntryUnreadable].
final class UnreadableTrajectoryClose<M, T>
    extends UnreadableForTrajectoryFollowers<M, T> {
  const UnreadableTrajectoryClose(super.why, {required this.trajectory});

  final TrajectoryId trajectory;
}

/// The entry ends [mission], but something else in it can't be read. A
/// follower takes it as the end of every trajectory it holds in [mission],
/// which may be none: a mission can start with a join, or outlive its
/// trajectories.
final class UnreadableMissionEnd<M, T>
    extends UnreadableForTrajectoryFollowers<M, T> {
  const UnreadableMissionEnd(super.why, {required this.mission});

  final MissionId mission;
}

/// Any other entry that can't be read. It may be a close, a mission's end or
/// an event on a trajectory already started, whose trajectory or mission
/// can't be read either, so a follower that keeps account of what is open
/// stops.
final class OtherEntryUnreadable<M, T>
    extends UnreadableForTrajectoryFollowers<M, T> {
  const OtherEntryUnreadable(super.why, {required this.kind});

  /// The entry's kind; null when it has no header to name one.
  final DecisionKindForTrajectoryFollowers? kind;
}

/// Why [readForTrajectoryFollowers] found an entry unreadable, where no one
/// field is to blame.
enum TrajectoryFollowersSentence implements RefusableSentence {
  noHeader('no `<kind>\\n<previous>\\n` header'),
  notAJsonObject('not a JSON object'),
  notARulesTable('not a rules table'),
  notASettingsChoice('not a settings choice'),
  decisionFormatNotRead('`$decisionFormatField` is not a format this reads'),
  byNotWhoDecided('`by` is not who decided'),
  notACloseByAnOperator('not a close by an operator'),
  notACloseOfWhatTheDeckChiefStopped(
    'not a close of what the deck chief stopped or refused',
  ),
  eventNotAnEntry('`event` is not an entry hash'),
  rulesVersionReadAsDecision('a rules version read as a decision'),
  settingsChoiceReadAsDecision('a settings choice read as a decision'),
  notAMissionEnded('not a mission ended: `event`, `by`, `mission`'),
  notACloseAPersonAskedFor('not a close a person asked for'),
  noCaseThisReads('`translatedEvent` names no case this reads'),
  trajectoryNotAnId('`trajectory` is not an id'),
  startsTurnNotABool('`startsTurn` is not a bool'),
  saidButNeitherGoesOnNorStarts(
    'something said that neither goes on a trajectory nor starts one',
  ),
  startedByWhatStartsNoTurn(
    'a trajectory started by something that starts no turn',
  ),
  notExactlyOneMission(
    'not exactly one of a `mission` id and `startsMission` true',
  ),
  addressesNotAddresses('`translatedEvent`\'s addresses are not addresses'),
  changeOrVerdictStartsTrajectory(
    'a change, a verdict or a settings choice never starts a trajectory',
  ),
  changeOrVerdictOnNoTrajectory(
    'a change, a verdict or a settings choice not on a trajectory id',
  ),
  joinStartsOrGoesOnTrajectory('a join never starts or goes on a trajectory'),
  missionNotAnId('`mission` is not an id'),
  joinNeitherIntoNorStartsMission(
    'a join that neither goes into a mission nor starts one',
  ),
  closeAsAdmission(
    'a close is a `trajectory-closed` entry, never an admission',
  ),
  verdictNotRead(
    'a verdict whose `from`, `to`, `approvalCardSecretSha256` or `verdict` '
    'is not one this reads',
  );

  const TrajectoryFollowersSentence(this.sentence);

  @override
  final String sentence;
}

/// The fields an admission of each shape has, beside `event`, `by` and
/// `translatedEvent`, as `decodeDecision` reads each case. Its
/// sentence, when an entry has others, is built from these constants alone.
enum AdmissionFields implements RefusableSentence {
  onTrajectory({'trajectory', 'startsTurn'}),
  startsTrajectoryInMission({
    'startsTrajectory',
    'mission',
    'trajectoryMakeup',
    'startsTurn',
  }),
  startsTrajectoryAndMission({
    'startsTrajectory',
    'startsMission',
    'trajectoryMakeup',
    'startsTurn',
  }),
  changeOrVerdictOnTrajectory({'trajectory'}),
  joinIntoMission({'mission'}),
  joinStartsMission({'startsMission', 'trajectoryMakeup'});

  const AdmissionFields(this.fields);

  final Set<String> fields;

  @override
  String get sentence =>
      'not exactly `event`, `by`, `translatedEvent`, '
      '${fields.map((f) => '`$f`').join(', ')}';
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

  final first = entry.indexOf(0x0a);
  final second = first < 0 ? -1 : entry.indexOf(0x0a, first + 1);
  if (second < 0) {
    return OtherEntryUnreadable(
      const Refusal.because(TrajectoryFollowersSentence.noHeader),
      kind: null,
    );
  }
  final kind = DecisionKindForTrajectoryFollowers.parse(
    ascii.decode(Uint8List.sublistView(entry, 0, first), allowInvalid: true),
  );
  if (kind == null) return NotADecision();
  UnreadableForTrajectoryFollowers<M, T> unreadable(
    TrajectoryFollowersSentence why,
  ) => kind == DecisionKindForTrajectoryFollowers.rulesVersion
      ? UnreadableRulesVersion(Refusal.because(why))
      : OtherEntryUnreadable(Refusal.because(why), kind: kind);

  final JsonObject written;
  try {
    written = JsonObject.decode(
      utf8.decode(Uint8List.sublistView(entry, second + 1)),
    );
  } on FormatException {
    return unreadable(TrajectoryFollowersSentence.notAJsonObject);
  }
  // A rules version's body is the table itself, in the table's own format.
  if (kind == DecisionKindForTrajectoryFollowers.rulesVersion) {
    try {
      return RulesVersionRead(version: entryId, table: rulesTable(written));
    } on FormatException {
      return unreadable(TrajectoryFollowersSentence.notARulesTable);
    }
  }
  // A settings choice names its own format, apart from the decisions'.
  if (kind == DecisionKindForTrajectoryFollowers.callSettingsChosen) {
    try {
      return CallSettingsChosenRead(
        entry: entryId,
        choice: CallSettingsChosen.fromJson(written),
      );
    } on Refusal catch (e) {
      return OtherEntryUnreadable(
        Refusal.within(e, TrajectoryFollowersSentence.notASettingsChoice),
        kind: kind,
      );
    } on FormatException {
      return unreadable(TrajectoryFollowersSentence.notASettingsChoice);
    }
  }
  UnreadableForTrajectoryFollowers<M, T> unreadableDecision(
    TrajectoryFollowersSentence why,
  ) => _unreadableDecision(Refusal.because(why), kind, written);

  final json = withoutKnownDecisionFormat(written);
  if (json == null) {
    return unreadableDecision(
      TrajectoryFollowersSentence.decisionFormatNotRead,
    );
  }
  final by = switch (json.raw('by')) {
    final String name => DecidedBy.values.asNameMap()[name],
    _ => null,
  };
  if (by == null) {
    return unreadableDecision(TrajectoryFollowersSentence.byNotWhoDecided);
  }

  // A close at no event is an operator's, or answers the deck chief's entry.
  if (kind == DecisionKindForTrajectoryFollowers.trajectoryClosed &&
      !json.has('event')) {
    if (json.has(deckChiefEntryField)) {
      return _closedBecauseDeckChiefStoppedOrRefusedIt(by, json) ??
          unreadableDecision(
            TrajectoryFollowersSentence.notACloseOfWhatTheDeckChiefStopped,
          );
    }
    return _closedByOperator(by, json) ??
        unreadableDecision(TrajectoryFollowersSentence.notACloseByAnOperator);
  }
  final event = eventEntryIn(json);
  if (event == null) {
    return unreadableDecision(TrajectoryFollowersSentence.eventNotAnEntry);
  }

  return switch (kind) {
    // Returned above, before the fields only a decision has.
    DecisionKindForTrajectoryFollowers.rulesVersion => unreadableDecision(
      TrajectoryFollowersSentence.rulesVersionReadAsDecision,
    ),
    DecisionKindForTrajectoryFollowers.callSettingsChosen => unreadableDecision(
      TrajectoryFollowersSentence.settingsChoiceReadAsDecision,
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
      final mission? when json.keys.length == 3 => MissionEndedRead(
        mission: mission,
      ),
      _ => unreadableDecision(TrajectoryFollowersSentence.notAMissionEnded),
    },
    DecisionKindForTrajectoryFollowers.trajectoryClosed =>
      _closedBecausePersonAsked(json) ??
          unreadableDecision(
            TrajectoryFollowersSentence.notACloseAPersonAskedFor,
          ),
  };
}

/// The decision [json], of [kind], unreadable for [why], as the one trajectory
/// or mission it names when it names one. Its format may be one this doesn't
/// read: taking a `trajectory` or `mission` there at its word stops that one
/// and grants nothing.
UnreadableForTrajectoryFollowers<M, T> _unreadableDecision<M, T>(
  Refusal why,
  DecisionKindForTrajectoryFollowers kind,
  JsonObject json,
) {
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);
  final mission = _id(json, 'mission', MissionId.parse);
  return switch (kind) {
    // One that also has a field of a start or a join may start a trajectory
    // no follower would learn of, so it isn't put down to [trajectory] alone.
    DecisionKindForTrajectoryFollowers.eventAdmittedToMission
        when trajectory != null && !_startOrJoinFields.any(json.has) =>
      UnreadableEventOnTrajectory(why, trajectory: trajectory),
    DecisionKindForTrajectoryFollowers.trajectoryClosed
        when trajectory != null =>
      UnreadableTrajectoryClose(why, trajectory: trajectory),
    DecisionKindForTrajectoryFollowers.missionEnded when mission != null =>
      UnreadableMissionEnd(why, mission: mission),
    DecisionKindForTrajectoryFollowers.eventAdmittedToMission ||
    DecisionKindForTrajectoryFollowers.trajectoryClosed ||
    DecisionKindForTrajectoryFollowers.missionEnded ||
    DecisionKindForTrajectoryFollowers.eventNotAdmittedToMission ||
    DecisionKindForTrajectoryFollowers.rulesVersion ||
    DecisionKindForTrajectoryFollowers.callSettingsChosen =>
      OtherEntryUnreadable(why, kind: kind),
  };
}

/// The fields only a start or a join has, never an admission onto a trajectory
/// already started.
const _startOrJoinFields = {
  'startsTrajectory',
  'startsMission',
  'mission',
  'trajectoryMakeup',
};

/// The verdict [json]'s `translatedEvent` holds, as its `from`, `to`,
/// `approvalCardSecretSha256` and the `shape` of its `verdict`; null when any
/// is not one this reads. The verdict holds exactly the fields its shape has,
/// as `decodeDecision` reads it.
VerdictGoesOnTrajectory<M, T>? _verdict<M, T>(
  JsonObject json,
  ObjectId event,
  DecidedBy by,
  TrajectoryId trajectory,
) {
  final translated = JsonObject.parse(json.raw('translatedEvent'));
  if (translated == null) return null;
  final from = _id(translated, 'from', ActorId.parse);
  final to = _id(translated, 'to', ServerAssignedMessageId.parse);
  final secretSha256 = _id(
    translated,
    'approvalCardSecretSha256',
    ApprovalCardSecretSha256.parse,
  );
  final verdictJson = JsonObject.parse(translated.raw('verdict'));
  final verdict = switch (verdictJson?.raw('shape')) {
    final String shape => ShownMessageVerdictKind.parse(shape),
    _ => null,
  };
  if (from == null ||
      to == null ||
      secretSha256 == null ||
      verdict == null ||
      verdictJson?.keys.length != 1) {
    return null;
  }
  return VerdictGoesOnTrajectory(
    event: event,
    by: by,
    trajectory: trajectory,
    from: from,
    to: to,
    approvalCardSecretSha256: secretSha256,
    verdict: verdict,
  );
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
      json.keys.length != 5) {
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

TrajectoryClosedRead<M, T>? _closedBecauseDeckChiefStoppedOrRefusedIt<M, T>(
  DecidedBy by,
  JsonObject json,
) {
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);
  final mission = _id(json, 'mission', MissionId.parse);
  if (by != DecidedBy.rules ||
      trajectory == null ||
      mission == null ||
      deckChiefEntryIn(json) == null ||
      json.keys.length != 4) {
    return null;
  }
  return TrajectoryClosedRead(trajectory: trajectory, mission: mission);
}

DecisionReadForTrajectoryFollowers<M, T> _admitted<M, T>(
  EntryId entry,
  ObjectId event,
  DecidedBy by,
  JsonObject json,
  M Function(JsonObject json) trajectoryMakeup,
) {
  UnreadableForTrajectoryFollowers<M, T> refusedFor(Refusal why) =>
      _unreadableDecision(
        why,
        DecisionKindForTrajectoryFollowers.eventAdmittedToMission,
        json,
      );
  UnreadableForTrajectoryFollowers<M, T> unreadable(
    TrajectoryFollowersSentence why,
  ) => refusedFor(Refusal.because(why));

  UnreadableForTrajectoryFollowers<M, T>? unlessExactly(AdmissionFields shape) {
    final fields = shape.fields;
    if (json.keys.length == 3 + fields.length && fields.every(json.has)) {
      return null;
    }
    return refusedFor(Refusal.because(shape));
  }

  // Which event it is decides where it may go, so a case this version
  // doesn't read is a reason to stop, as decodeDecision refuses it.
  final eventCase = switch (_eventCase(json)) {
    final wire? => TranslatedEventCase.parse(wire),
    null => null,
  };
  if (eventCase == null) {
    return unreadable(TrajectoryFollowersSentence.noCaseThisReads);
  }
  final trajectory = _id(json, 'trajectory', TrajectoryId.parse);

  switch (eventCase) {
    // Something said, on a trajectory already started.
    case TranslatedEventCase.messageSaid when json.has('trajectory'):
      if (trajectory == null) {
        return unreadable(TrajectoryFollowersSentence.trajectoryNotAnId);
      }
      if (json.raw('startsTurn') is! bool) {
        return unreadable(TrajectoryFollowersSentence.startsTurnNotABool);
      }
      return unlessExactly(AdmissionFields.onTrajectory) ??
          EventGoesOnTrajectory(event: event, by: by, trajectory: trajectory);

    // Something said, starting a trajectory: the one way one starts.
    case TranslatedEventCase.messageSaid:
      if (json.raw('startsTrajectory') != true) {
        return unreadable(
          TrajectoryFollowersSentence.saidButNeitherGoesOnNorStarts,
        );
      }
      if (json.raw('startsTurn') != true) {
        return unreadable(
          TrajectoryFollowersSentence.startedByWhatStartsNoTurn,
        );
      }
      final (mission, shape) = switch ((
        json.has('mission'),
        json.raw('startsMission'),
      )) {
        (true, null) => (
          _id(json, 'mission', MissionId.parse),
          AdmissionFields.startsTrajectoryInMission,
        ),
        (false, true) => (
          MissionId.startedBy(entry),
          AdmissionFields.startsTrajectoryAndMission,
        ),
        _ => (null, null),
      };
      if (mission == null || shape == null) {
        return unreadable(TrajectoryFollowersSentence.notExactlyOneMission);
      }
      if (unlessExactly(shape) case final notExactly?) {
        return notExactly;
      }
      // Its shape is exactly a start's, so from here on what can't be read is
      // that trajectory's alone.
      final trajectoryStarted = TrajectoryId.startedBy(entry);
      final M makeup;
      final PostEndpoint? postEndpoint;
      try {
        makeup = _makeup(json, trajectoryMakeup);
        postEndpoint = _postEndpoint(json);
      } on Refusal catch (e) {
        return UnreadableTrajectoryStart(
          e,
          trajectory: trajectoryStarted,
          mission: mission,
        );
      }
      final (address, containingAddress) = _addresses(json) ?? (null, null);
      if (address == null) {
        return UnreadableTrajectoryStart(
          const Refusal.because(
            TrajectoryFollowersSentence.addressesNotAddresses,
          ),
          trajectory: trajectoryStarted,
          mission: mission,
        );
      }
      return TrajectoryStarts(
        event: event,
        by: by,
        trajectory: trajectoryStarted,
        mission: mission,
        address: address,
        containingAddress: containingAddress,
        trajectoryMakeup: makeup,
        postEndpoint: postEndpoint,
      );

    // A change, a verdict or a settings choice, on the trajectory already
    // there. A settings choice reads as any event on it: its loop is told
    // the flight director's answer from the flight director's own entry.
    case TranslatedEventCase.messageChanged ||
        TranslatedEventCase.shownMessageJudged ||
        TranslatedEventCase.personChoseCallSettings:
      if (json.has('startsTrajectory')) {
        return unreadable(
          TrajectoryFollowersSentence.changeOrVerdictStartsTrajectory,
        );
      }
      if (trajectory == null) {
        return unreadable(
          TrajectoryFollowersSentence.changeOrVerdictOnNoTrajectory,
        );
      }
      if (unlessExactly(AdmissionFields.changeOrVerdictOnTrajectory)
          case final notExactly?) {
        return notExactly;
      }
      if (eventCase != TranslatedEventCase.shownMessageJudged) {
        return EventGoesOnTrajectory(
          event: event,
          by: by,
          trajectory: trajectory,
        );
      }
      return _verdict(json, event, by, trajectory) ??
          unreadable(TrajectoryFollowersSentence.verdictNotRead);

    // A join, into a mission or starting one, and never a trajectory.
    case TranslatedEventCase.actorsJoinedAddress:
      if (json.has('startsTrajectory') || json.has('trajectory')) {
        return unreadable(
          TrajectoryFollowersSentence.joinStartsOrGoesOnTrajectory,
        );
      }
      if (json.has('mission')) {
        final mission = _id(json, 'mission', MissionId.parse);
        if (mission == null) {
          return unreadable(TrajectoryFollowersSentence.missionNotAnId);
        }
        return unlessExactly(AdmissionFields.joinIntoMission) ??
            EventJoinsMission(event: event, by: by, mission: mission);
      }
      if (json.raw('startsMission') != true) {
        return unreadable(
          TrajectoryFollowersSentence.joinNeitherIntoNorStartsMission,
        );
      }
      if (unlessExactly(AdmissionFields.joinStartsMission)
          case final notExactly?) {
        return notExactly;
      }
      // Read though nothing here returns it, so a follower refuses what
      // decodeDecision refuses in it. The makeup is left unread, though
      // decodeDecision reads it: no trajectory starts from a join, so one
      // that can't be read must stop none. The joiners are never read, as
      // the library doc says.
      try {
        _postEndpoint(json);
      } on Refusal catch (e) {
        return refusedFor(e);
      }
      return EventJoinsMission(
        event: event,
        by: by,
        mission: MissionId.startedBy(entry),
      );

    case TranslatedEventCase.personAskedToCloseTrajectory:
      return unreadable(TrajectoryFollowersSentence.closeAsAdmission);
  }
}

/// [json]'s `trajectoryMakeup`, read by [parse]. Throws a
/// [Refusal] when it is missing or isn't a makeup, and
/// nothing else.
M _makeup<M>(JsonObject json, M Function(JsonObject json) parse) =>
    replacingForeignRefusal(
      const Refusal.of(DockingStationPart.trajectoryMakeupParsed),
      () {
        final object =
            JsonObject.parse(json.raw('trajectoryMakeup')) ??
            (throw Refusal.of(DockingStationPart.trajectoryMakeup));
        return parse(object);
      },
    );

/// The post endpoint [json]'s `translatedEvent` holds, decoded alone; null
/// when the module named none. Throws a [Refusal] for one
/// that isn't an endpoint, or a translated event that isn't an object, and
/// nothing else.
PostEndpoint? _postEndpoint(JsonObject json) => replacingForeignRefusal(
  const Refusal.of(DockingStationPart.translatedEventPostEndpoint),
  () {
    final event =
        JsonObject.parse(json.raw('translatedEvent')) ??
        (throw Refusal.of(DockingStationPart.translatedEvent));
    if (!event.has('postEndpoint')) return null;
    return decodePostEndpoint(event.value('postEndpoint'));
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
