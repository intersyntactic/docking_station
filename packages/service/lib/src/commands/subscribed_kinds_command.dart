/// Prints the logbook kinds each of the service's commands subscribes to,
/// one line per command: `<command> <kind> <kind> ...`, kinds sorted.
///
///   subscribed_kinds --start-kind=KIND --config=/etc/.../config.json
///
/// The kinds come from the same functions the commands subscribe with, and
/// the docking station's sources from the same config file it reads, so a
/// logbook grant checked against this output covers what they ask for. The
/// logbook refuses a subscription naming any kind it doesn't grant.
library;

import 'dart:io';

import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;

import '../../is_docking_station_service.dart' show relayedEventSourcesIn;
import '../close_by_operator.dart' show kindsAnOperatorCloseReads;
import '../refusal_of_operator_file.dart' show RefusalOfOperatorFile;
import '../run.dart' show kindsTheDockingStationReads;
import '../write_rules_version.dart' show kindsARulesVersionWriteReads;

const _usage = 'usage: subscribed_kinds --start-kind=KIND --config=PATH';

/// Prints, to [standardOutput], the kinds each command subscribes to under
/// [arguments], the docking station's for the sources its config file
/// names, and returns 0; or 64 for bad arguments, with the usage, or 78 for
/// a config file it can't read, each saying why on [standardError]. Both
/// are stdout and stderr unless given.
Future<int> printSubscribedKinds(
  List<String> arguments, {
  StringSink? standardOutput,
  StringSink? standardError,
}) async {
  final err = standardError ?? stderr;
  final given = <String, String>{};
  for (final argument in arguments) {
    final match = RegExp(r'^--(start-kind|config)=(.+)$').firstMatch(argument);
    if (match == null || given.containsKey(match.group(1))) {
      err.writeln(_usage);
      return 64;
    }
    given[match.group(1)!] = match.group(2)!;
  }
  final startKind = switch (given['start-kind']) {
    final text? => Kind.parse(text),
    null => null,
  };
  final configPath = given['config'];
  if (startKind == null || configPath == null) {
    err.writeln(_usage);
    return 64;
  }
  final String config;
  try {
    config = await File(configPath).readAsString();
  } on FileSystemException catch (e) {
    err.writeln('abort: the config could not be read: ${e.message}');
    return 78;
  }
  final Set<Kind> stationKinds;
  try {
    stationKinds = kindsTheDockingStationReads(
      sources: relayedEventSourcesIn(config),
      startKind: startKind,
    );
  } on RefusalOfOperatorFile catch (e) {
    err.writeln('abort: the config is not one this reads: ${e.why}');
    return 78;
  }
  final byCommand = <String, Set<Kind>>{
    'docking_station': stationKinds,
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
