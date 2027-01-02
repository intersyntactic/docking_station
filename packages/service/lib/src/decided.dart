/// What the docking station has decided, rebuilt from its own decisions
/// alone, read back from the logbook in order (RULINGS: which address
/// is under which trajectory "is rebuilt by reading its own decisions
/// back, not by working them out again").
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, SourceMessageId, missionAddress;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show MissionId, TrajectoryId;

import 'package:is_docking_station_entries/is_docking_station_entries.dart';

/// Why no agent runs on an open trajectory, as the deck chief recorded it.
enum WhyNoAgentRuns {
  /// It stopped the agent at an event it couldn't read. The conversation can
  /// still be told so, until the trajectory is closed.
  stoppedAtUnreadableEntry,

  /// It never started one. Nothing can be posted on the trajectory.
  refusedAtStart,
}

/// Every decision so far, as the questions deciding the next event asks.
///
/// How it is used: the docking station subscribes to the logbook's events,
/// its own decisions and its own `call-settings-chosen` entries from the
/// logbook's start. It reads each relay's entry, [take]s
/// each decision and [takeChoice]s each choice entry. At `caught-up` it
/// writes each owed choice ([firstOwedChoice]) and decides, in order, each
/// relay's entry that has no decision. Those are only ever the last few,
/// because it records each before deciding the next. Then it decides each new event as
/// it comes. Each decision or choice is sent naming [tip] as previous, so
/// [tip] may be a choice entry. A `not-tip` refusal means another docking
/// station wrote first, and what it wrote comes on the logbook to be taken
/// like any other.
final class DecidedSoFar {
  ObjectId? _tip;
  final _taken = <ObjectId>{};
  final _decidedEvents = <ObjectId>{};
  final _events = <(AddressInExternalSystem, EventKey), ObjectId>{};
  final _trajectories = <AddressInExternalSystem, TrajectoryId>{};
  final _trajectoryMissions = <TrajectoryId, MissionId>{};
  final _missions = <AddressInExternalSystem, MissionId>{};
  final _makeups = <MissionId, JsonObject>{};
  final _messages =
      <(AddressInExternalSystem, SourceMessageId), TrajectoryId>{};
  // Choices admitted with no `call-settings-chosen` entry yet, by event, in
  // the order they were admitted.
  final _owedChoices = <ObjectId, CallSettingsChosen>{};
  // The open trajectories no agent runs on, in the order the deck chief said
  // so, each with its entry.
  final _withoutAgent =
      <TrajectoryId, ({ObjectId deckChiefEntry, WhyNoAgentRuns why})>{};

  /// The last decision or settings choice: what the next one names as
  /// previous. Null before the first.
  ObjectId? get tip => _tip;

  /// The first settings choice admitted onto a trajectory with no
  /// `call-settings-chosen` entry yet: what is written before the next event
  /// is decided. Null when none is owed.
  ///
  /// It is built from the admission alone, so a docking station that stops
  /// between the two writes owes the same entry when started again, and two
  /// that race write the same bytes.
  CallSettingsChosen? get firstOwedChoice => _owedChoices.values.firstOrNull;

  /// Whether [event] has been decided.
  bool has(ObjectId event) => _decidedEvents.contains(event);

  /// The event that [key] in [addressInExternalSystem] was decided at,
  /// whichever way it went. Null when no event with that key has been decided.
  ObjectId? decidedAt(
    AddressInExternalSystem addressInExternalSystem,
    EventKey key,
  ) => _events[(addressInExternalSystem, key)];

  /// The trajectory [addressInExternalSystem] is under. Null when it is under
  /// none yet.
  TrajectoryId? trajectoryOf(AddressInExternalSystem addressInExternalSystem) =>
      _trajectories[addressInExternalSystem];

  /// The mission [outside] is: an address others sit within, such as a
  /// channel, or one that sits within nothing, such as a chat. Null before
  /// it starts.
  MissionId? missionOf(AddressInExternalSystem outside) => _missions[outside];

  /// The trajectory makeup [mission] started with, which each trajectory it
  /// starts copies. Only for a mission that [missionOf] has given, since
  /// every entry that starts one records it.
  JsonObject makeupOf(MissionId mission) => _makeups[mission]!;

  /// The mission [trajectory] was started in. Only for a trajectory that
  /// [trajectoryOf] has given, since the entry that starts one names its
  /// mission.
  MissionId missionOfTrajectory(TrajectoryId trajectory) =>
      _trajectoryMissions[trajectory]!;

  /// The mission [trajectory] was started in, while it is open. Null for a
  /// trajectory never started, or closed since, or whose mission ended.
  MissionId? missionOfOpenTrajectory(TrajectoryId trajectory) =>
      _trajectoryMissions[trajectory];

  /// The open trajectories no agent runs on, each with the deck chief's entry
  /// saying so and why, in the order it said so. A close is owed for each.
  Map<TrajectoryId, ({ObjectId deckChiefEntry, WhyNoAgentRuns why})>
  get withoutAgent => Map.unmodifiable(_withoutAgent);

  /// Takes in [deckChiefEntry], the deck chief's entry saying no agent runs on
  /// [trajectory], for [why]. It is no link in the decisions' chain, so [tip]
  /// stays. Nothing comes of it when [trajectory] isn't open: it has been
  /// closed since, or was never started here.
  void takeNoAgentRuns(
    ObjectId deckChiefEntry,
    TrajectoryId trajectory,
    WhyNoAgentRuns why,
  ) {
    if (!_trajectoryMissions.containsKey(trajectory)) return;
    _withoutAgent.putIfAbsent(
      trajectory,
      () => (deckChiefEntry: deckChiefEntry, why: why),
    );
  }

  /// The trajectory the message [message] in [addressInExternalSystem] was
  /// admitted under: where a change to it goes. Null when it was never
  /// admitted.
  TrajectoryId? trajectoryOfMessage(
    AddressInExternalSystem addressInExternalSystem,
    SourceMessageId message,
  ) => _messages[(addressInExternalSystem, message)];

  /// Takes in [decision], recorded at [entry]. An [EventAdmittedToMission] that
  /// starts a trajectory or a mission names it by [entry].
  ///
  /// An entry already taken is ignored, so the docking station's own decision,
  /// taken when the logbook accepts it and read back later, can never move
  /// [tip] back.
  void take(ObjectId entry, AdmissionDecision decision) {
    if (!_taken.add(entry)) return;
    _tip = entry;
    if (decision case DecidedAtEvent(:final event)) _decidedEvents.add(event);
    switch (decision) {
      case EventAdmittedToMission():
        _admit(entry, decision);
      // The first event with a key keeps it, so every duplicate after names
      // that one, never the copy before it.
      case NotAdmittedKeyedEvent(
        :final addressInExternalSystem,
        :final key,
        :final event,
      ):
        _events.putIfAbsent((addressInExternalSystem, key), () => event);
      // An ended mission is over: its addresses go back to the mission
      // rule, which may start a new one there.
      case MissionEnded(:final mission):
        _forget({
          for (final MapEntry(key: trajectory, value: of)
              in _trajectoryMissions.entries)
            if (of == mission) trajectory,
        });
        _missions.removeWhere((_, of) => of == mission);
        _makeups.remove(mission);
      case TrajectoryClosedBecausePersonAsked(
        :final translatedEvent,
        :final trajectory,
        :final event,
      ):
        _events[(
              translatedEvent.addressInExternalSystem,
              translatedEvent.key,
            )] =
            event;
        _forget({trajectory});
      case TrajectoryClosedByOperator(:final trajectory) ||
          TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt(:final trajectory):
        _forget({trajectory});
      case RelayedEventUnreadable():
        break;
    }
  }

  /// Takes in [choice], a `call-settings-chosen` entry recorded at [entry],
  /// after the decision or choice before it, so it is the [tip]. The choice
  /// it records is no longer owed, even when [entry] was taken already, so
  /// an entry that comes back twice can never leave its choice owed and
  /// written again and again. Otherwise an entry already taken is ignored,
  /// as in [take].
  void takeChoice(ObjectId entry, CallSettingsChosen choice) {
    _owedChoices.remove(choice.event);
    if (!_taken.add(entry)) return;
    _tip = entry;
  }

  /// Forgets [closed], trajectories whose chains the logbook now closes, and
  /// the messages admitted under them. Their addresses then start new
  /// trajectories, in the same missions, and a change to a message admitted
  /// before is a change to one never admitted.
  void _forget(Set<TrajectoryId> closed) {
    _trajectories.removeWhere((_, trajectory) => closed.contains(trajectory));
    _messages.removeWhere((_, trajectory) => closed.contains(trajectory));
    _trajectoryMissions.removeWhere(
      (trajectory, _) => closed.contains(trajectory),
    );
    _withoutAgent.removeWhere((trajectory, _) => closed.contains(trajectory));
  }

  void _admit(ObjectId entry, EventAdmittedToMission admitted) {
    final EventAdmittedToMission(:addressInExternalSystem, :key, :message) =
        admitted;
    _events[(addressInExternalSystem, key)] = admitted.event;
    final outside = missionAddress(
      address: addressInExternalSystem,
      containingAddress: admitted.containingAddress,
    );

    final TrajectoryId? on;
    switch (admitted) {
      case EventAboutEarlierMessageOnTrajectory(
        :final trajectory,
        translatedEvent: final PersonChoseCallSettings chose,
      ):
        on = trajectory;
        _owedChoices[admitted.event] = CallSettingsChosen(
          event: admitted.event,
          chooser: chose.from,
          settings: chose.settings,
          effort: chose.effort,
          how: chose.how,
        );
      case SaidOnTrajectory(:final trajectory) ||
          EventAboutEarlierMessageOnTrajectory(:final trajectory) ||
          ShownMessageJudgedOnTrajectory(:final trajectory):
        on = trajectory;
      case SaidStartsTrajectory(:final mission, :final trajectoryMakeup):
        final started = on = TrajectoryId.parse(entry.hex)!;
        _trajectories[addressInExternalSystem] = started;
        _trajectoryMissions[started] = switch (mission) {
          InMission(:final mission) => mission,
          StartsMission() => _start(entry, outside, trajectoryMakeup),
        };
      case JoinStartsMission(:final trajectoryMakeup):
        _start(entry, outside, trajectoryMakeup);
        on = null;
      case JoinIntoMission():
        on = null;
    }
    // Only something said makes a message's trajectory. An event about an
    // earlier message names that message; a change was routed by the
    // mapping already, and a verdict or a settings choice may name one never
    // admitted, or one whose trajectory has closed.
    if ((admitted, on, message) case (
      MessageSaidAdmitted(),
      final trajectory?,
      final message?,
    )) {
      _messages[(addressInExternalSystem, message)] = trajectory;
    }
  }

  /// Starts the mission [outside] is, named by [entry], with [makeup].
  MissionId _start(
    ObjectId entry,
    AddressInExternalSystem outside,
    JsonObject makeup,
  ) {
    final mission = _missions[outside] = MissionId.parse(entry.hex)!;
    _makeups[mission] = makeup;
    return mission;
  }
}
