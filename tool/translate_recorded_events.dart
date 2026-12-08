/// Reads every relayed event a logbook holds for the service's compiled-in
/// translators, steps each through its source's translator as the docking
/// station does, and prints one line per event saying what it came to. It
/// only reads.
///
///   dart run tool/translate_recorded_events.dart
///     --read-socket=PATH      the logbook's read socket
///     --start-kind=KIND       the kind of the docking station's start entry
///
/// Each line is `<entry hex> <before-start|after-start> <outcome>`, where
/// the outcome is `key <event key>`, `nothing-to-admit`, or
/// `unreadable-envelope`. Run it under two builds of the service and diff
/// the outputs to see which events a new build translates differently: an
/// event whose key changes would not be caught as a redelivery after a
/// translator swap, and one that goes from a key to `nothing-to-admit`
/// would be dropped. Standard error ends with the counts and every key
/// outside 1 to 600 printable ASCII characters.
///
/// It exits 0 when every key is within that bound; 1 when one is not; 64
/// for bad arguments; 65 when the subscription ended before it caught up.
library;

import 'dart:io';

import 'package:is_docking_station_service/is_docking_station_service.dart'
    show compiledInTranslators;
import 'package:is_logbook_client/is_logbook_client.dart' show LogbookReader;
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;

import 'src/recorded_event_outcomes.dart';

const _options = {'read-socket', 'start-kind'};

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
  final startKind =
      Kind.parse(given['start-kind']!) ??
      _exit('--start-kind is not a kind', 64);

  final reader = LogbookReader(given['read-socket']!);
  final outcomes = await recordedEventOutcomes(
    subscribe: (kinds) => reader.subscribe(kinds: kinds),
    translators: compiledInTranslators,
    startKind: startKind,
  );
  if (outcomes == null) {
    _exit('the subscription ended before it caught up', 65);
  }
  for (final outcome in outcomes) {
    stdout.writeln(outcome.line);
  }
  final outOfBound = [
    for (final outcome in outcomes)
      if (outcome.outcome case KeyOutcome(:final key)
          when !eventKeyBound.hasMatch(key))
        outcome,
  ];
  stderr
    ..writeln('events read: ${outcomes.length}')
    ..writeln(
      'after the start entry: '
      '${outcomes.where((o) => o.afterStart).length}',
    )
    ..writeln('keys outside the bound: ${outOfBound.length}');
  for (final outcome in outOfBound) {
    stderr.writeln('  ${outcome.line}');
  }
  exit(outOfBound.isEmpty ? 0 : 1);
}

Never _exit(String why, int code) {
  stderr.writeln('translate_recorded_events: $why');
  exit(code);
}
