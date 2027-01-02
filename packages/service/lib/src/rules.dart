/// The rules the docking station decides by, passed in: whether an address
/// in an external system comes in at all, and whether something said
/// starts a turn. Both are calls still open, so neither is written here.
///
/// Where an event goes is not a rule. An address goes on a trajectory of
/// its own, in the mission of what it sits within, or its own mission when
/// it sits within nothing: a channel is a mission and each of its threads a
/// trajectory. A change goes where the message it changes went; a verdict
/// goes on its address's trajectory, since what it judges was shown there;
/// a join goes into the mission, on no trajectory.
///
/// A rule is asked about an event in the logbook's order, until the event is
/// decided, and what it answered is kept in the decision, never asked again on
/// a restart. The turn rule is asked twice about a message at an address whose
/// trajectory no agent runs on: whether to close that one first, then where the
/// message goes. So
/// a rule can change between restarts without changing anything it already
/// decided.
library;

import 'package:is_flight_rules/is_flight_rules.dart' show TrajectoryMakeup;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;

import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';

/// Whether an address in an external system with no mission yet starts one,
/// and the trajectory makeup it starts with. Asked about the outermost
/// address, the one a mission is: what threads sit within, such as a
/// channel, or an address that sits within nothing, such as a chat. It is
/// asked on that address's first admissible event, and once a mission has
/// started, the addresses within it join it without asking.
abstract interface class DecidesWhichAddressStartsAMission {
  /// The trajectory makeup [first]'s mission starts with, or null when it
  /// starts none. Then [first] is [AddressNotAdmittedToMission], and the
  /// address's next event is asked about again.
  ///
  /// A [TrajectoryMakeup], so only a valid one can start a mission. The
  /// docking station records it, as its `toJson` writes it, in the entry
  /// that starts the mission, and copies that into each entry that starts
  /// one of its trajectories, where trajectory_runner reads it.
  TrajectoryMakeup? takeIn(AdmissibleEvent first);
}

/// Where something said would go, as a [TurnRule] is asked about it.
sealed class WhereSaidGoes {
  const WhereSaidGoes();
}

/// On [trajectory], already started at its address.
final class SaidGoesOnTrajectory extends WhereSaidGoes {
  const SaidGoesOnTrajectory(this.trajectory);

  final TrajectoryId trajectory;
}

/// Where its address has no trajectory, so it would start one in [mission].
final class SaidWouldStartTrajectory extends WhereSaidGoes {
  const SaidWouldStartTrajectory(this.mission);

  final MissionPlacement mission;
}

/// Whether something said starts a turn: a person's turn, in a
/// trajectory's terms, which the agent then takes its own turn in answer to.
abstract interface class TurnRule {
  /// Whether [said] starts a turn, going [where]. When it doesn't, it is
  /// admitted as context, as [SaidOnTrajectory] with
  /// [MessageSaidAdmitted.startsTurn] false, on a trajectory already
  /// started; where it would have started one, it is [SaidStartsNoTurn], and
  /// nothing it would have started is started.
  bool startsTurn(MessageSaid said, WhereSaidGoes where);
}
