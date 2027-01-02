/// What the docking station decides about each event, each sent to the logbook
/// as an entry of its own (RULINGS, "The docking station admits events under
/// trajectories").
///
/// Every event is decided exactly once: [EventAdmittedToMission], admitted to
/// a mission, on a trajectory or not, or [EventNotAdmittedToMission], saying
/// why. A decline is recorded as well as an admission, so on a restart the
/// docking station reads back what it decided rather than deciding again. An
/// event with no decision is one it had not reached, never one it turned away,
/// so a translator or a rule changed since cannot admit an old event it once
/// kept out.
///
/// The decisions are one chain in the logbook, each naming the one before it
/// as previous. The logbook refuses an entry whose previous is not its
/// chain's tip, so two docking stations that each believe they hold the
/// chain cannot both decide one event: the second is refused, reads the
/// first one's decision back, and goes on. "None is admitted twice" is the
/// logbook's guarantee, not a set one process keeps. It holds for the first
/// decision too, since its previous is the start entry rather than none: the
/// logbook starts a new chain for any entry with no previous, so two docking
/// stations making a first decision with none would start two.
///
/// Each decision holds what it was decided on (the address, the
/// event's key, the message), so the docking station's state is rebuilt from
/// its decisions alone, whatever a module's translator would make of an old
/// event now.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, PostEndpoint, SourceMessageId;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy, MissionId, TrajectoryId;

import 'package:is_content_id/is_content_id.dart' show ObjectId;

import 'operator_name.dart';

/// The kinds of entry the docking station's programs send: a decision per
/// event, each rules version, and each call settings choice. The service's
/// user may write the four decision kinds and [callSettingsChosen], an
/// operator command's user [trajectoryClosed] too, and only the rules
/// operator's user [rulesVersion]. The flight director trusts [rulesVersion] as
/// the live rules and [callSettingsChosen] as the docking station's word, so
/// the logbook's sender table must give each to its one user alone.
abstract final class DockingStationEntryKind {
  /// An [EventAdmittedToMission]'s kind.
  static final eventAdmittedToMission = Kind.parse(
    'event-admitted-to-mission',
  )!;

  /// A [EventNotAdmittedToMission]'s kind.
  static final eventNotAdmittedToMission = Kind.parse(
    'event-not-admitted-to-mission',
  )!;

  /// A [MissionEnded]'s kind: the logbook's own, since the logbook reads it
  /// to close the mission's chains.
  static final missionEnded = Kind.missionEnded;

  /// A [TrajectoryClosed]'s kind: the logbook's own, since the logbook reads
  /// it to close the trajectory's chains.
  static final trajectoryClosed = Kind.trajectoryClosed;

  /// A version of the rules table: its body is the table as flight_rules'
  /// `RulesTable.toJson` writes it, and the version is the entry's own hash.
  /// An operator command writes it, as a user of its own, never the
  /// service: version 1 before any admission, and the service admits nothing
  /// until one is written. It is not a decision, so [decisions] leaves it out.
  static final rulesVersion = Kind.parse('rules-version')!;

  /// A `CallSettingsChosen`'s kind: a person's choice of the settings a
  /// trajectory's model calls go out as. Only the service's user may write
  /// it, since the flight director trusts the kind as the docking station's
  /// word. It is not a decision, so [decisions] leaves it out.
  static final callSettingsChosen = Kind.parse('call-settings-chosen')!;

  /// Every decision kind above, as the docking station subscribes to its own
  /// decisions.
  static final decisions = {
    eventAdmittedToMission,
    eventNotAdmittedToMission,
    missionEnded,
    trajectoryClosed,
  };
}

/// Which mission: [InMission], one already started, or [StartsMission], a new
/// one the admission starts. A mission the docking station starts is named like
/// a trajectory it starts, by the `event-admitted-to-mission` entry's hash, as
/// a [MissionId]. One entry can start both, as a chat's first message does, and
/// then both have its hash, as two kinds of name.
sealed class MissionPlacement {
  const MissionPlacement();
}

/// In [mission], already started.
final class InMission extends MissionPlacement {
  const InMission(this.mission);

  final MissionId mission;
}

/// In a new mission, which the admission starts.
final class StartsMission extends MissionPlacement {
  const StartsMission();
}

/// What the docking station decided, and [by] whom, so the logbook tells "the
/// rules let it through" from "the person said yes", as the flight director's
/// does.
///
/// Every entry says who, as `"by": <who>`, where `<who>` is `rules` or
/// `person`. Every decision but [TrajectoryClosedByOperator] and
/// [TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt] is decided at an
/// event, and is a [DecidedAtEvent].
sealed class AdmissionDecision {
  const AdmissionDecision({required this.by});

  /// Who decided it.
  final DecidedBy by;
}

/// A decision about the event at [event].
sealed class DecidedAtEvent implements AdmissionDecision {
  /// The event decided: the relay's entry that holds it.
  ObjectId get event;
}

/// [event], translated as [translatedEvent], admitted to a mission. The case
/// says where it goes, and each case holds only the events that may go
/// there: something said goes on a trajectory or starts one
/// ([MessageSaidAdmitted]), a change or a verdict goes on the trajectory
/// already there ([EventAboutEarlierMessageOnTrajectory]), and a join goes
/// into a mission, starting it or not ([JoinAdmitted]). So only something
/// said that starts a turn starts a trajectory, which brings up an agent
/// loop.
///
/// The entry, of kind `event-admitted-to-mission`:
///
///     {"event": <hex>, "by": <who>,
///      "translatedEvent": <translated event>,
///      ...the case's own fields}
///
/// `<translated event>` is the whole of it, as [encodeTranslatedEvent]
/// writes it, so whatever hands the event to its trajectory's crux reads the
/// node from the decision, and never reads a module's bytes. Where posts
/// go is written once, as the translated event's own `postEndpoint`, so no
/// second copy can disagree with it. A mission, where a case names one, is
/// `"mission": <id>` for [InMission], or `"startsMission": true` for
/// [StartsMission].
///
/// The two cases that start a mission or a trajectory carry its
/// `trajectoryMakeup`: the programs and tools a trajectory is made up of,
/// fixed at its start (flight_rules' `TrajectoryMakeup`), copied into each
/// trajectory it starts. trajectory_runner reads a trajectory's makeup from the
/// entry that started it, and the flight director enforces it; the docking
/// station passes it through unread. What may leave the machine is not here: it
/// is the newest `rules-version` entry's, which changes while trajectories run.
///
/// The event's [containingAddress] is kept so which mission an address in an
/// external system is can be rebuilt from decisions alone; its [from], for
/// rules about who starts turns, such as a cap on turns bots start.
sealed class EventAdmittedToMission extends AdmissionDecision
    implements DecidedAtEvent {
  const EventAdmittedToMission(this.event, {required super.by});

  @override
  final ObjectId event;

  AdmissibleEvent get translatedEvent;

  /// Where posts go, on an admission that starts a mission or a
  /// trajectory: [translatedEvent]'s endpoint, which a follower of
  /// trajectories reads from the translated event's own `postEndpoint`
  /// without decoding the rest. Null on any other admission, and when the
  /// module named none.
  PostEndpoint? get postEndpoint => switch (this) {
    SaidStartsTrajectory() ||
    JoinStartsMission() => translatedEvent.postEndpoint,
    SaidOnTrajectory() ||
    EventAboutEarlierMessageOnTrajectory() ||
    ShownMessageJudgedOnTrajectory() ||
    JoinIntoMission() => null,
  };

  AddressInExternalSystem get addressInExternalSystem =>
      translatedEvent.addressInExternalSystem;
  AddressInExternalSystem? get containingAddress =>
      translatedEvent.containingAddress;
  EventKey get key => translatedEvent.key;
  ActorId? get from => translatedEvent.from;

  /// The message it says or changes; null for a join, and for a verdict,
  /// which names the post judged by the id its server gave it.
  SourceMessageId? get message => switch (translatedEvent) {
    MessageSaid(:final message) => message,
    EventAboutEarlierMessage(:final earlierMessage) => earlierMessage,
    ShownMessageJudged() || ActorsJoinedAddress() => null,
  };
}

/// Something said, admitted: on a trajectory already started
/// ([SaidOnTrajectory]), or starting one ([SaidStartsTrajectory]). A chat's
/// first message is both the start and the first thing said, so one match
/// on this reads both.
///
/// Both write `"startsTurn": <bool>`: whether the agent answers it, as the
/// docking station's turn rule said.
sealed class MessageSaidAdmitted extends EventAdmittedToMission {
  const MessageSaidAdmitted(super.event, {required super.by});

  @override
  MessageSaid get translatedEvent;

  /// Whether the agent answers it.
  bool get startsTurn;
}

/// Said on [trajectory], already started. Something said that starts no
/// turn is still admitted, so the agent has it as context.
///
///     ..., "trajectory": <id>, "startsTurn": <bool>
final class SaidOnTrajectory extends MessageSaidAdmitted {
  const SaidOnTrajectory(
    super.event, {
    required super.by,
    required this.translatedEvent,
    required this.trajectory,
    required this.startsTurn,
  });

  @override
  final MessageSaid translatedEvent;
  final TrajectoryId trajectory;
  @override
  final bool startsTurn;
}

/// Said where its address has no trajectory, starting a new one in
/// [mission], made up of [trajectoryMakeup]. It always starts a turn:
/// something said that starts none there is [SaidStartsNoTurn], not
/// admitted.
///
/// The trajectory is named by the admission: its id is the hash of this
/// entry. A [TrajectoryId] is given by whoever starts the trajectory, and
/// here that is the docking station, so the entry that started it is its one
/// name, the way a turn's id is the hash of its entry.
///
///     ..., "startsTrajectory": true, <the mission>,
///     "trajectoryMakeup": <makeup>, "startsTurn": true
final class SaidStartsTrajectory extends MessageSaidAdmitted {
  const SaidStartsTrajectory(
    super.event, {
    required super.by,
    required this.translatedEvent,
    required this.mission,
    required this.trajectoryMakeup,
  });

  @override
  final MessageSaid translatedEvent;
  final MissionPlacement mission;
  final JsonObject trajectoryMakeup;

  @override
  bool get startsTurn => true;
}

/// A change to a message said earlier, or a settings choice, on
/// [trajectory], the one already at its address. It never starts one.
///
///     ..., "trajectory": <id>
final class EventAboutEarlierMessageOnTrajectory
    extends EventAdmittedToMission {
  const EventAboutEarlierMessageOnTrajectory(
    super.event, {
    required super.by,
    required this.translatedEvent,
    required this.trajectory,
  });

  @override
  final EventAboutEarlierMessage translatedEvent;
  final TrajectoryId trajectory;
}

/// A person's verdict on a post the agent showed them, on [trajectory], the
/// one open at its address. It never starts one.
///
///     ..., "trajectory": <id>
final class ShownMessageJudgedOnTrajectory extends EventAdmittedToMission {
  const ShownMessageJudgedOnTrajectory(
    super.event, {
    required super.by,
    required this.translatedEvent,
    required this.trajectory,
  });

  @override
  final ShownMessageJudged translatedEvent;
  final TrajectoryId trajectory;
}

/// A join, admitted into a mission, which says who is in it. It is under
/// none of the mission's trajectories and starts none: into one already
/// started ([JoinIntoMission]), or starting it ([JoinStartsMission]).
sealed class JoinAdmitted extends EventAdmittedToMission {
  const JoinAdmitted(super.event, {required super.by});

  @override
  ActorsJoinedAddress get translatedEvent;
}

/// A join into [mission], already started.
///
///     ..., "mission": <id>
final class JoinIntoMission extends JoinAdmitted {
  const JoinIntoMission(
    super.event, {
    required super.by,
    required this.translatedEvent,
    required this.mission,
  });

  @override
  final ActorsJoinedAddress translatedEvent;
  final MissionId mission;
}

/// A join that starts a new mission, named by this entry's hash, under
/// [trajectoryMakeup], the makeup its rules gave the mission.
///
///     ..., "startsMission": true, "trajectoryMakeup": <makeup>
final class JoinStartsMission extends JoinAdmitted {
  const JoinStartsMission(
    super.event, {
    required super.by,
    required this.translatedEvent,
    required this.trajectoryMakeup,
  });

  @override
  final ActorsJoinedAddress translatedEvent;
  final JsonObject trajectoryMakeup;
}

/// [mission] ended, at [event]: its loops stop, its programs close and its
/// users are freed (trajectory_runner), and the logbook takes nothing more on
/// its trajectories' chains (is_logbook). The person's next message in it opens
/// it again, on a new trajectory (RULINGS).
///
/// The docking station ends missions; the agent has no tool that does. What
/// event ends one is not decided yet, so nothing decides one yet; it is read
/// back like any other decision.
///
/// The entry, of kind `mission-ended`:
///
///     {"event": <hex>, "by": <who>, "mission": <id>}
final class MissionEnded extends AdmissionDecision implements DecidedAtEvent {
  const MissionEnded(this.event, {required super.by, required this.mission});

  @override
  final ObjectId event;
  final MissionId mission;
}

/// [trajectory], in [mission], closed: its loop stops and its users are freed
/// (trajectory_runner), and the logbook takes nothing more on its chains
/// (is_logbook). The next message at its address starts a new trajectory, in
/// the same mission. The case says who closed it.
///
/// The entry, of kind `trajectory-closed`, is one of the cases' below. The
/// logbook reads its `trajectory` to close the chains, whichever case it is.
sealed class TrajectoryClosed extends AdmissionDecision {
  const TrajectoryClosed({
    required super.by,
    required this.trajectory,
    required this.mission,
  });

  final TrajectoryId trajectory;
  final MissionId mission;
}

/// Closed at [event], because a person at its address asked
/// ([translatedEvent]).
///
/// Anyone at the address may close it, so it is decided [DecidedBy.rules],
/// and [translatedEvent] says who asked.
///
///     {"event": <hex>, "by": <who>,
///      "translatedEvent": <translated event>,
///      "trajectory": <id>, "mission": <id>}
final class TrajectoryClosedBecausePersonAsked extends TrajectoryClosed
    implements DecidedAtEvent {
  const TrajectoryClosedBecausePersonAsked(
    this.event, {
    required super.by,
    required this.translatedEvent,
    required super.trajectory,
    required super.mission,
  });

  @override
  final ObjectId event;
  final PersonAskedToCloseTrajectory translatedEvent;
}

/// Closed by [operator], a person running the docking station's close
/// command on its machine, from outside the trajectory's conversation, for
/// [reason]. No event caused it, so it names none, and it is decided
/// [DecidedBy.person].
///
///     {"by": "person", "trajectory": <id>, "mission": <id>,
///      "operator": <name>, "reason": <text>}
final class TrajectoryClosedByOperator extends TrajectoryClosed {
  /// Throws an [ArgumentError] when [reason] is blank.
  TrajectoryClosedByOperator({
    required super.trajectory,
    required super.mission,
    required this.operator,
    required this.reason,
  }) : super(by: DecidedBy.person) {
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'is blank');
    }
  }

  final OperatorName operator;

  /// Why, in the operator's words.
  final String reason;
}

/// Closed because the deck chief stopped it at an event it couldn't read, or
/// refused it at its start: no agent runs on it, so nothing said on it would
/// be answered. [deckChiefEntry] is the deck chief's entry saying so, whose
/// kind says which. No event caused it, so it names none, and it is decided
/// [DecidedBy.rules].
///
///     {"by": "rules", "trajectory": <id>, "mission": <id>,
///      "deckChiefEntry": <hex>}
final class TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt
    extends TrajectoryClosed {
  const TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt({
    required super.trajectory,
    required super.mission,
    required this.deckChiefEntry,
  }) : super(by: DecidedBy.rules);

  final ObjectId deckChiefEntry;
}

/// [event] not admitted to any mission: nothing comes of it, and nothing
/// will, whatever
/// changes later. The case says why.
///
/// The entry, of kind `event-not-admitted-to-mission`:
///
///     {"event": <hex>, "by": <who>, "why": <case>,
///      ...the case's own fields}
///
/// `<case>` is `relayed-event-unreadable`,
/// `duplicate-event`, `address-not-admitted-to-mission`,
/// `said-starts-no-turn`, `judged-message-has-no-trajectory`,
/// `settings-choice-has-no-trajectory`,
/// `close-asked-for-trajectory-not-open-at-address` or
/// `change-to-unadmitted-message`.
sealed class EventNotAdmittedToMission extends AdmissionDecision
    implements DecidedAtEvent {
  const EventNotAdmittedToMission(this.event, {required super.by});

  @override
  final ObjectId event;
}

/// The relay's entry can't be read: it isn't what a relay records. Nothing
/// of the entry, nor why, is kept.
final class RelayedEventUnreadable extends EventNotAdmittedToMission {
  const RelayedEventUnreadable(super.event, {required super.by});
}

/// An event a translator named by its key, not admitted. A key is decided once,
/// whichever way it went, so a second event with the same key is a
/// [DuplicateEvent], even when the first was not admitted.
sealed class NotAdmittedKeyedEvent extends EventNotAdmittedToMission {
  const NotAdmittedKeyedEvent(
    super.event, {
    required super.by,
    required this.addressInExternalSystem,
    required this.key,
  });

  final AddressInExternalSystem addressInExternalSystem;
  final EventKey key;
}

/// [key] in [addressInExternalSystem] was decided already, at the event [of]:
/// its relay recorded one thing twice, as two events with one key.
/// `"of": <hex>`.
final class DuplicateEvent extends NotAdmittedKeyedEvent {
  const DuplicateEvent(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
    required this.of,
  });

  final ObjectId of;
}

/// [addressInExternalSystem]'s mission hasn't started, and the docking
/// station's rule for which address starts a mission doesn't start one for
/// it. The next event from it is asked about again.
final class AddressNotAdmittedToMission extends NotAdmittedKeyedEvent {
  const AddressNotAdmittedToMission(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
  });
}

/// Something said that the turn rule says starts no turn, in an address
/// with no trajectory yet. Where it has one, it is admitted, with
/// [SaidOnTrajectory.startsTurn] false.
final class SaidStartsNoTurn extends NotAdmittedKeyedEvent {
  const SaidStartsNoTurn(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
  });
}

/// A verdict in [addressInExternalSystem], which is under no trajectory, so no
/// turn of the agent's there could have shown what was judged.
final class JudgedMessageHasNoTrajectory extends NotAdmittedKeyedEvent {
  const JudgedMessageHasNoTrajectory(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
  });
}

/// A settings choice in [addressInExternalSystem], which is under no
/// trajectory, so there are no model calls for it to govern. The person's
/// module can tell them to start a conversation first.
final class SettingsChoiceHasNoTrajectory extends NotAdmittedKeyedEvent {
  const SettingsChoiceHasNoTrajectory(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
  });
}

/// A close asked in [addressInExternalSystem] for a trajectory that is not
/// the one open there: it is closed already, or it is another address's,
/// or none is open there.
final class CloseAskedForTrajectoryNotOpenAtAddress
    extends NotAdmittedKeyedEvent {
  const CloseAskedForTrajectoryNotOpenAtAddress(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
  });
}

/// A change to [message], which was never admitted, or was admitted in a
/// mission since ended or a trajectory since closed, so there is no turn
/// for it to change.
/// `"message": <source>`.
final class ChangeToUnadmittedMessage extends NotAdmittedKeyedEvent {
  const ChangeToUnadmittedMessage(
    super.event, {
    required super.by,
    required super.addressInExternalSystem,
    required super.key,
    required this.message,
  });

  final SourceMessageId message;
}
