/// Writes a version of the rules table to the logbook and exits. Run on the
/// docking station's machine, by the one user the logbook's sender table
/// lets send `rules-version` (`sets-rules-for-operator`), never the service.
///
///   dart run bin/write_rules_version.dart
///     --read-socket=PATH      the logbook's read socket
///     --write-socket=PATH     the logbook's write socket
///     --rules-table=PATH      the table, as flight_rules' RulesTable reads it
///
/// The table is read strictly before anything is sent. The version is
/// chained to the newest one in the logbook, or starts the chain. Version 1
/// is written before the service first starts: it decides nothing until
/// one is in.
///
/// It exits 0 with the version's entry id printed, also when the newest
/// version is this table already and nothing was written; 64 for bad
/// arguments; 78 for a table it can't read; 65 when the version was not
/// written or the logbook refused it; 75 when it was sent but no answer
/// said whether it is in, which running it again settles.
library;

import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:docking_station_service/docking_station_service.dart';
import 'package:is_flight_rules/is_flight_rules.dart' show RulesTable;
import 'package:is_logbook_client/is_logbook_client.dart';

const _options = {'read-socket', 'write-socket', 'rules-table'};

Future<void> main(List<String> arguments) async {
  final given = <String, String>{};
  for (final argument in arguments) {
    final match = RegExp(r'^--([a-z-]+)=(.+)$').firstMatch(argument);
    final name = match?.group(1);
    if (match == null || !_options.contains(name)) {
      _exit('unknown argument: $argument', 64);
    }
    if (given.containsKey(name)) _exit('--$name given twice', 64);
    given[name!] = match.group(2)!;
  }
  for (final name in _options) {
    if (!given.containsKey(name)) _exit('--$name is required', 64);
  }

  final path = given['rules-table']!;
  final String text;
  try {
    text = await File(path).readAsString();
  } on FileSystemException catch (e) {
    _exit('the rules table could not be read: ${e.message}', 78);
  }
  final RulesTable table;
  try {
    table = RulesTable.fromJson(JsonObject.decode(text));
  } on FormatException catch (e) {
    _exit('the rules table is not one this reads: ${e.message}', 78);
  }

  final reader = LogbookReader(given['read-socket']!);
  final writer = LogbookWriter(given['write-socket']!);
  final outcome = await writeRulesVersion(
    subscribe: (kinds) => reader.subscribe(kinds: kinds),
    send: writer.write,
    table: table,
  );
  switch (outcome) {
    case RulesVersionWritten(:final entry, :final previous):
      stdout.writeln(
        'rules version ${entry.hex}, after '
        '${previous?.hex ?? 'none: the first'}',
      );
      exit(0);
    case RulesVersionUnchanged(:final entry):
      stdout.writeln(
        'rules version ${entry.hex} is this table already; nothing written',
      );
      exit(0);
    case RulesVersionNotWritten(:final why):
      _exit('not written: $why', 65);
    case RulesVersionMayOrMayNotBeIn(:final why):
      _exit('the version may or may not be in ($why); run this again', 75);
  }
}

Never _exit(String why, int code) {
  stderr.writeln('write_rules_version: $why');
  exit(code);
}
