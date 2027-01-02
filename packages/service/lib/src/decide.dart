/// Deciding one event: whether it comes in, and where it goes.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show missionAddress;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show DecidedBy, TrajectoryId;

import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';

import 'decided.dart';
import 'rules.dart';

/// What the docking station decides about [addressed], the event its relay
/// recorded in the entry [event], given everything [decided] so far. An
/// entry the docking station can't read is no event, and is decided
/// [RelayedEventUnreadable] where it is read.
///
/// In order: an event whose key was decided already is a [DuplicateEvent]. A
/// close closes its address's trajectory. A change goes where the message it
/// changes went, and a verdict or a settings choice on its address's
/// trajectory. A join goes
/// into its mission, on no trajectory, and something said on its address's
/// trajectory, marked with whether the turn rule says it starts a turn, or
/// on a new one when it does. A mission not yet started is started only when
/// [missions] takes it in.
///
/// Every decision it makes is [DecidedBy.rules]: nothing here asks the
/// person.
AdmissionDecision decide(
  ObjectId event,
  AddressedEvent addressed,
  DecidedSoFar decided, {
  required DecidesWhichAddressStartsAMission missions,
  required TurnRule turns,
}) {
  const by = DecidedBy.rules;
  final AddressedEvent(:addressInExternalSystem, :key) = addressed;
  if (decided.decidedAt(addressInExternalSystem, key) case final first?) {
    return DuplicateEvent(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
      of: first,
    );
  }

  final AdmissibleEvent admissible;
  switch (addressed) {
    // The trajectory the close names, only while it is the one open at the
    // close's address: an old post's close names a trajectory since closed,
    // and one from elsewhere names another address's.
    case PersonAskedToCloseTrajectory(:final trajectory)
        when decided.trajectoryOf(addressInExternalSystem) == trajectory:
      return TrajectoryClosedBecausePersonAsked(
        event,
        by: by,
        translatedEvent: addressed,
        trajectory: trajectory,
        mission: decided.missionOfTrajectory(trajectory),
      );
    case PersonAskedToCloseTrajectory():
      return CloseAskedForTrajectoryNotOpenAtAddress(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
      );
    case AdmissibleEvent():
      admissible = addressed;
  }

  AddressNotAdmittedToMission notAdmitted() => AddressNotAdmittedToMission(
    event,
    by: by,
    addressInExternalSystem: addressInExternalSystem,
    key: key,
  );

  switch (admissible) {
    case MessageChanged(:final message):
      return switch (decided.trajectoryOfMessage(
        addressInExternalSystem,
        message,
      )) {
        final trajectory? => EventAboutEarlierMessageOnTrajectory(
          event,
          by: by,
          translatedEvent: admissible,
          trajectory: trajectory,
        ),
        null => ChangeToUnadmittedMessage(
          event,
          by: by,
          addressInExternalSystem: addressInExternalSystem,
          key: key,
          message: message,
        ),
      };
    case ShownMessageJudged():
      return switch (decided.trajectoryOf(addressInExternalSystem)) {
        final trajectory? => ShownMessageJudgedOnTrajectory(
          event,
          by: by,
          translatedEvent: admissible,
          trajectory: trajectory,
        ),
        null => JudgedMessageHasNoTrajectory(
          event,
          by: by,
          addressInExternalSystem: addressInExternalSystem,
          key: key,
        ),
      };
    // A settings choice goes where a verdict does: on the trajectory open
    // at its address. Its `call-settings-chosen` entry is then owed.
    case PersonChoseCallSettings():
      return switch (decided.trajectoryOf(addressInExternalSystem)) {
        final trajectory? => EventAboutEarlierMessageOnTrajectory(
          event,
          by: by,
          translatedEvent: admissible,
          trajectory: trajectory,
        ),
        null => SettingsChoiceHasNoTrajectory(
          event,
          by: by,
          addressInExternalSystem: addressInExternalSystem,
          key: key,
        ),
      };
    case ActorsJoinedAddress():
      return switch (_mission(admissible, decided, missions)) {
        (InMission(:final mission), _) => JoinIntoMission(
          event,
          by: by,
          translatedEvent: admissible,
          mission: mission,
        ),
        (StartsMission(), final makeup) => JoinStartsMission(
          event,
          by: by,
          translatedEvent: admissible,
          trajectoryMakeup: makeup,
        ),
        null => notAdmitted(),
      };
    case MessageSaid():
      if (decided.trajectoryOf(addressInExternalSystem)
          case final trajectory?) {
        return SaidOnTrajectory(
          event,
          by: by,
          translatedEvent: admissible,
          trajectory: trajectory,
          startsTurn: turns.startsTurn(
            admissible,
            SaidGoesOnTrajectory(trajectory),
          ),
        );
      }
      if (_mission(admissible, decided, missions)
          case (final mission, final makeup)?) {
        // Something said that starts no turn goes on a trajectory already
        // started, as context; it never starts one, since a trajectory
        // brings up an agent loop with nothing to answer.
        return turns.startsTurn(admissible, SaidWouldStartTrajectory(mission))
            ? SaidStartsTrajectory(
                event,
                by: by,
                translatedEvent: admissible,
                mission: mission,
                trajectoryMakeup: makeup,
              )
            : SaidStartsNoTurn(
                event,
                by: by,
                addressInExternalSystem: addressInExternalSystem,
                key: key,
              );
      }
      return notAdmitted();
  }
}

/// The trajectory to close before [addressed] is decided: the one open at its
/// address, when no agent runs on it and [addressed] is a message that would
/// start a new one in its place. Null otherwise. A message that would start
/// none changes nothing, since once its trajectory is closed it would be
/// dropped.
TrajectoryId? trajectoryToCloseBefore(
  AddressedEvent addressed,
  DecidedSoFar decided, {
  required TurnRule turns,
}) {
  if (addressed is! MessageSaid) return null;
  final MessageSaid(:addressInExternalSystem, :key) = addressed;
  final trajectory = decided.trajectoryOf(addressInExternalSystem);
  if (trajectory == null ||
      !decided.withoutAgent.containsKey(trajectory) ||
      decided.decidedAt(addressInExternalSystem, key) != null) {
    return null;
  }
  final mission = InMission(decided.missionOfTrajectory(trajectory));
  return turns.startsTurn(addressed, SaidWouldStartTrajectory(mission))
      ? trajectory
      : null;
}

/// The mission [first]'s address goes in, with its trajectory makeup: the
/// mission of what it sits within (or of itself, when it sits within
/// nothing) when that has started; a new one when [rule] starts one; null
/// when it doesn't.
(MissionPlacement, JsonObject)? _mission(
  AdmissibleEvent first,
  DecidedSoFar decided,
  DecidesWhichAddressStartsAMission rule,
) => switch (decided.missionOf(
  missionAddress(
    address: first.addressInExternalSystem,
    containingAddress: first.containingAddress,
  ),
)) {
  final mission? => (InMission(mission), decided.makeupOf(mission)),
  null => switch (rule.takeIn(first)) {
    final makeup? => (const StartsMission(), makeup.toJson()),
    null => null,
  },
};
