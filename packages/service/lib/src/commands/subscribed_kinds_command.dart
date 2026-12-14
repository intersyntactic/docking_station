/// Prints the logbook kinds each of the service's commands subscribes to,
/// one line per command: `<command> <kind> <kind> ...`, kinds sorted.
///
///   subscribed_kinds --start-kind=KIND
///
/// The kinds come from the same functions the commands subscribe with, so
/// a logbook grant checked against this output covers what they ask for.
/// The logbook refuses a subscription naming any kind it doesn't grant.
library;

import 'dart:io';

import 'package:is_docking_station_format/is_docking_station_format.dart'
    show TranslatesRelayedEvents;
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;

import '../close_by_operator.dart' show kindsAnOperatorCloseReads;
import '../run.dart' show kindsTheDockingStationReads;
import '../write_rules_version.dart' show kindsARulesVersionWriteReads;

/// Prints, to [standardOutput], the kinds each command subscribes to, the
/// docking station's for [translators]' sources, under [arguments], and
/// returns 0; or 64 for bad arguments, with the usage on [standardError].
/// Both are stdout and stderr unless given.
int printSubscribedKinds(
  List<String> arguments, {
  required List<TranslatesRelayedEvents<Object?>> translators,
  StringSink? standardOutput,
  StringSink? standardError,
}) {
  final match = arguments.length == 1
      ? RegExp(r'^--start-kind=(.+)$').firstMatch(arguments.single)
      : null;
  final startKind = match == null ? null : Kind.parse(match.group(1)!);
  if (startKind == null) {
    (standardError ?? stderr).writeln(
      'usage: subscribed_kinds --start-kind=KIND',
    );
    return 64;
  }
  final byCommand = <String, Set<Kind>>{
    'docking_station': kindsTheDockingStationReads(
      sources: [for (final translator in translators) translator.source],
      startKind: startKind,
    ),
    'close_trajectory': kindsAnOperatorCloseReads(startKind),
    'write_rules_version': kindsARulesVersionWriteReads,
  };
  final out = standardOutput ?? stdout;
  for (final MapEntry(key: command, value: kinds) in byCommand.entries) {
    final names = [for (final kind in kinds) kind.name]..sort();
    out.writeln([command, ...names].join(' '));
  }
  return 0;
}
