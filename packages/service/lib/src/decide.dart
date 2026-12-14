/// Deciding one event: whether it comes in, and where it goes.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show missionAddress;
import 'package:is_shapes/is_shapes.dart' show DecidedBy;

import 'package:is_docking_station_format/is_docking_station_format.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';

import 'decided.dart';
import 'rules.dart';

/// What the docking station decides about the event recorded at [event],
/// translated by its module's translator as [translated], given everything
/// [decided] so far. [translated] is null when the event can't be read:
/// its envelope is not what a relay records, or its translator answered
/// that no version of it reads the body.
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
  TranslatedEvent? translated,
  DecidedSoFar decided, {
  required DecidesWhichAddressStartsAMission missions,
  required TurnRule turns,
}) {
  const by = DecidedBy.rules;
  final AddressedEvent addressed;
  switch (translated) {
    case null:
      return RelayedEventUnreadable(event, by: by);
    case NothingToAdmit():
      return TranslatorFoundNothing(event, by: by);
    case AddressedEvent():
      addressed = translated;
  }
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
    // close's address: an old reply's close names a trajectory since closed,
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
        final trajectory? => EventAboutEarlierMessageOnTrajectory(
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
