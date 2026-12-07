/// Writes a version of the rules table to the logbook and exits. Run on the
/// docking station's machine, by the one user the logbook's sender table
/// lets send `rules-version` (`sets-rules-for-operator`), never the service.
///
///   dart run bin/write_rules_version.dart
///     --read-socket=PATH      the logbook's read socket
///     --write-socket=PATH     the logbook's write socket
///     --rules-table=PATH      the table, as flight_rules' RulesTable reads it
///     --resend-after=HEX|first
///                             only to settle an exit 75: resend after the
///                             version it names, as that exit printed
///
/// The table is read strictly before anything is sent. Without
/// --resend-after the version is chained to the newest one in the logbook,
/// or starts the chain. Version 1 is written before the service first
/// starts: it decides nothing until one is in.
///
/// It exits 0 with the version's entry id printed, also when the newest
/// version is this table already and nothing was written; 64 for bad
/// arguments; 78 for a table it can't read; 65 when the version was not
/// written or the logbook refused it, including a resend after which
/// another version was written; 75 when it was sent but no answer said
/// whether it is in. Settle a 75 with the --resend-after it prints, never
/// by running it without: that would publish it after any version written
/// since, undoing that version.
library;

import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_flight_rules/is_flight_rules.dart' show RulesTable;
import 'package:is_logbook_client/is_logbook_client.dart';

const _required = {'read-socket', 'write-socket', 'rules-table'};
const _options = {..._required, 'resend-after'};

/// The word --resend-after takes for "as the first version, after none".
const _first = 'first';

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
  for (final name in _required) {
    if (!given.containsKey(name)) _exit('--$name is required', 64);
  }
  final RulesVersionPlacement placement = switch (given['resend-after']) {
    null => const AfterNewest(),
    _first => const ResendAfter(null),
    final hex => ResendAfter(
      ObjectId.parse(hex) ??
          _exit('--resend-after "$hex" is not an entry id or "$_first"', 64),
    ),
  };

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
    placement: placement,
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
    case RulesVersionMayOrMayNotBeIn(:final why, :final previous):
      _exit(
        'the version may or may not be in ($why); settle it by running this '
        'again with --resend-after=${previous?.hex ?? _first}, never without',
        75,
      );
  }
}

Never _exit(String why, int code) {
  stderr.writeln('write_rules_version: $why');
  exit(code);
}
