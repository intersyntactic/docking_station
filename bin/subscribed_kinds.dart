/// Prints the logbook kinds each of the service's commands subscribes to,
/// one line per command: `<command> <kind> <kind> ...`, kinds sorted.
///
///   dart run bin/subscribed_kinds.dart --start-kind=KIND
///
/// The kinds come from the same functions the commands subscribe with, so
/// a logbook grant checked against this output covers what they ask for.
/// The logbook refuses a subscription naming any kind it doesn't grant.
library;

import 'dart:io';

import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;

void main(List<String> arguments) {
  final match = arguments.length == 1
      ? RegExp(r'^--start-kind=(.+)$').firstMatch(arguments.single)
      : null;
  final startKind = match == null ? null : Kind.parse(match.group(1)!);
  if (startKind == null) {
    stderr.writeln('usage: subscribed_kinds --start-kind=KIND');
    exit(64);
  }
  final byCommand = <String, Set<Kind>>{
    'docking_station': kindsTheDockingStationReads(
      sources: [
        for (final translator in compiledInTranslators) translator.source,
      ],
      startKind: startKind,
    ),
    'close_trajectory': kindsAnOperatorCloseReads(startKind),
    'write_rules_version': kindsARulesVersionWriteReads,
  };
  for (final MapEntry(key: command, value: kinds) in byCommand.entries) {
    final names = [for (final kind in kinds) kind.name]..sort();
    stdout.writeln([command, ...names].join(' '));
  }
}
