/// Closes one trajectory as an operator, from outside its conversation. Run
/// on the docking station's machine, by the one user the logbook's sender
/// table lets send `trajectory-closed` for an operator.
///
///   close_trajectory
///     --read-socket=PATH      the logbook's read socket
///     --write-socket=PATH     the logbook's write socket
///     --start-kind=KIND       the kind of the docking station's start entry
///     --trajectory=HEX        the trajectory to close
///     --operator=NAME         who is closing it, as a user name is written
///     --reason=TEXT           why, in a few words
///
/// It reads the docking station's decisions, takes the trajectory's mission
/// from them, and sends one [TrajectoryClosedByOperator] on the docking
/// station's chain. The running docking station need not stop.
library;

import 'dart:io';

import 'package:is_docking_station_entries/is_docking_station_entries.dart'
    show OperatorName, TrajectoryClosedByOperator;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;

import '../close_by_operator.dart';

const _options = {
  'read-socket',
  'write-socket',
  'start-kind',
  'trajectory',
  'operator',
  'reason',
};

/// Closes the trajectory [arguments] name and returns the exit code: 0 with
/// the close's entry id printed; 1 when no trajectory by that id is open;
/// 64 for bad arguments; 65 when the close was not sent or the logbook
/// refused it; 75 when it was sent but no answer said whether it is in,
/// which running it again settles. It writes to [standardOutput] and
/// [standardError], stdout and stderr unless given.
Future<int> runCloseTrajectoryCommand(
  List<String> arguments, {
  StringSink? standardOutput,
  StringSink? standardError,
}) async {
  int fail(String why, int code) {
    (standardError ?? stderr).writeln('close_trajectory: $why');
    return code;
  }

  final given = <String, String>{};
  for (final argument in arguments) {
    final match = RegExp(
      r'^--([a-z-]+)=(.+)$',
      dotAll: true,
    ).firstMatch(argument);
    final name = match?.group(1);
    if (match == null || name == null || !_options.contains(name)) {
      return fail('unknown argument: $argument', 64);
    }
    if (given.containsKey(name)) return fail('--$name given twice', 64);
    given[name] = match.group(2)!;
  }
  for (final name in _options) {
    if (!given.containsKey(name)) return fail('--$name is required', 64);
  }
  final startKind = Kind.parse(given['start-kind']!);
  if (startKind == null) {
    return fail('--start-kind "${given['start-kind']}" is not a kind', 64);
  }
  final trajectory = TrajectoryId.parse(given['trajectory']!);
  if (trajectory == null) {
    return fail('--trajectory "${given['trajectory']}" is not an id', 64);
  }
  final operator = OperatorName.parse(given['operator']!);
  if (operator == null) {
    return fail('--operator "${given['operator']}" is not a user name', 64);
  }
  final reason = given['reason']!;
  if (reason.trim().isEmpty) return fail('--reason is blank', 64);

  final reader = LogbookReader(given['read-socket']!);
  final writer = LogbookWriter(given['write-socket']!);
  final outcome = await closeTrajectoryByOperator(
    subscribe: (kinds) => reader.subscribe(kinds: kinds),
    send: writer.write,
    startKind: startKind,
    trajectory: trajectory,
    operator: operator,
    reason: reason,
  );
  switch (outcome) {
    case OperatorClosedTrajectory(:final entry, :final decision):
      (standardOutput ?? stdout).writeln(
        'closed ${decision.trajectory.hex} in mission '
        '${decision.mission.hex}, at ${entry.hex}',
      );
      return 0;
    case NoOpenTrajectory():
      return fail('no trajectory ${trajectory.hex} is open', 1);
    case NoStartEntry():
      return fail('the logbook has no start entry of kind $startKind', 1);
    case OperatorCloseNotSent(:final why):
      return fail('not closed: $why', 65);
    case OperatorCloseMayOrMayNotBeIn(:final why):
      return fail('the close may or may not be in ($why); run this again', 75);
  }
}
