/// An operator closing a trajectory from outside its conversation: one
/// [TrajectoryClosedByOperator], sent on the docking station's chain of
/// decisions.
library;

import 'dart:convert' show utf8;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_logbook_client/is_logbook_client.dart'
    show
        AlreadyRecorded,
        Entry,
        NotTip,
        Subscribed,
        Unanswered,
        WriteFailed,
        WriteRefused,
        WriteResult,
        Written;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show Kind, SenderWritableKind;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;

import 'decided.dart';
import 'read_until_caught_up.dart';

/// How [closeTrajectoryByOperator] ended.
sealed class OperatorCloseOutcome {
  const OperatorCloseOutcome();
}

/// The close is in the logbook, at [entry].
final class OperatorClosedTrajectory extends OperatorCloseOutcome {
  const OperatorClosedTrajectory(this.entry, this.decision);

  final ObjectId entry;
  final TrajectoryClosedByOperator decision;
}

/// The docking station's decisions hold no open trajectory by that id: it
/// was never started, or is closed already, or its mission ended.
final class NoOpenTrajectory extends OperatorCloseOutcome {
  const NoOpenTrajectory();
}

/// The logbook has no start entry yet, so the docking station has decided
/// nothing and no trajectory is open.
final class NoStartEntry extends OperatorCloseOutcome {
  const NoStartEntry();
}

/// Nothing was sent, or what was sent is not in: the logbook refused it, an
/// entry on the chain could not be read, or the chain kept moving. [why]
/// says which.
final class OperatorCloseNotSent extends OperatorCloseOutcome {
  const OperatorCloseNotSent(this.why);

  final String why;
}

/// The close was sent but no answer said whether it is in. Running the
/// command again reads it back: a trajectory it closed is no longer open.
final class OperatorCloseMayOrMayNotBeIn extends OperatorCloseOutcome {
  const OperatorCloseMayOrMayNotBeIn(this.why);

  final String why;
}

/// The kinds [closeTrajectoryByOperator] subscribes to, with a start entry of
/// [startKind]: the docking station's decisions, its settings choices and its
/// start entry. The choices are read because the chain's tip may be one.
Set<Kind> kindsAnOperatorCloseReads(Kind startKind) => {
  ...DockingStationEntryKind.decisions,
  DockingStationEntryKind.callSettingsChosen,
  startKind,
};

/// Closes [trajectory] as [operator], for [reason].
///
/// It reads the docking station's decisions and settings choices from the
/// logbook's start with [subscribe] until caught up, into a [DecidedSoFar],
/// and takes the trajectory's mission from them, so nothing is closed that
/// the docking station does not hold open. It then sends the close with
/// [send], naming the last decision or choice as previous, or the start
/// entry, the one entry of [startKind], when there is none. So the close is one more link in the
/// docking station's own chain, and the running docking station reads it
/// back like any decision and forgets the trajectory.
///
/// The running docking station may decide an event between the read and the
/// send. The logbook then answers [NotTip], and the close reads the chain
/// again and tries again, up to [attempts] times; the docking station meets
/// the same answer when the close goes first, and reads the close back. So
/// neither has to stop for the other.
Future<OperatorCloseOutcome> closeTrajectoryByOperator({
  required Stream<Subscribed> Function(Set<Kind> kinds) subscribe,
  required Future<WriteResult> Function(
    SenderWritableKind kind,
    List<int> body, {
    ObjectId? previous,
  })
  send,
  required Kind startKind,
  required TrajectoryId trajectory,
  required OperatorName operator,
  required String reason,
  int attempts = 5,
}) async {
  for (var attempt = 0; attempt < attempts; attempt++) {
    final decided = DecidedSoFar();
    // The start entry, and the first decision or choice that couldn't be
    // read, said as what it was: once there is one, nothing after it is
    // taken.
    const ({ObjectId? start, String? unreadable}) nothingRead = (
      start: null,
      unreadable: null,
    );
    final read = await foldUntilCaughtUp(
      subscribe(kindsAnOperatorCloseReads(startKind)),
      nothingRead,
      (state, entry) {
        if (state.unreadable != null) return state;
        final Entry(:id, :kind, :body) = entry;
        if (kind == startKind) {
          return (start: state.start ?? id, unreadable: null);
        }
        if (kind == DockingStationEntryKind.callSettingsChosen) {
          final CallSettingsChosen choice;
          try {
            choice = CallSettingsChosen.fromJson(
              JsonObject.decode(utf8.decode(body)),
            );
          } on FormatException {
            return (
              start: state.start,
              unreadable: 'the settings choice ${id.hex}',
            );
          }
          decided.takeChoice(id, choice);
          return state;
        }
        final decision = decodeDecision(kind, body);
        if (decision == null) {
          return (start: state.start, unreadable: 'the decision ${id.hex}');
        }
        decided.take(id, decision);
        return state;
      },
    );
    if (read == null) {
      return const OperatorCloseNotSent(
        'the logbook\'s subscription ended before it caught up',
      );
    }
    if (read.unreadable case final what?) {
      return OperatorCloseNotSent('cannot read $what');
    }
    final previous = decided.tip ?? read.start;
    if (previous == null) return const NoStartEntry();
    final mission = decided.missionOfOpenTrajectory(trajectory);
    if (mission == null) return const NoOpenTrajectory();

    final decision = TrajectoryClosedByOperator(
      trajectory: trajectory,
      mission: mission,
      operator: operator,
      reason: reason,
    );
    final (kind, body) = encodeDecision(decision);
    switch (await send(kind, body, previous: previous)) {
      case Written(:final entry) || AlreadyRecorded(:final entry):
        return OperatorClosedTrajectory(entry, decision);
      case NotTip():
        continue;
      case WriteRefused(:final why):
        return OperatorCloseNotSent('the logbook refused it: $why');
      case WriteFailed(:final why) || Unanswered(:final why):
        return OperatorCloseMayOrMayNotBeIn(why);
    }
  }
  return OperatorCloseNotSent(
    'the decisions\' chain moved on $attempts times before the close got in',
  );
}
