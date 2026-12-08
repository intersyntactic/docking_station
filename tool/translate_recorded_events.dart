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
/// It exits 0 when every key is within that bound and at least one event
/// came after the start entry; 1 when a key is outside the bound; 2 when no
/// event came after the start entry (no start entry, or a logbook whose
/// events are of kinds these translators don't read), since then nothing
/// was checked; 64 for bad arguments; 65 when the subscription ended before
/// it caught up.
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
  stderr
    ..writeln('events read: ${outcomes.length}')
    ..writeln(
      'after the start entry: '
      '${outcomes.where((o) => o.afterStart).length}',
    );
  switch (verdictOf(outcomes)) {
    case OutsideTheBound(outcomes: final outside):
      stderr.writeln('keys outside the bound: ${outside.length}');
      for (final outcome in outside) {
        stderr.writeln('  ${outcome.line}');
      }
      exit(1);
    case NothingChecked():
      _exit('no event after the start entry, so nothing was checked', 2);
    case AllWithinTheBound():
      stderr.writeln('keys outside the bound: 0');
      exit(0);
  }
}

Never _exit(String why, int code) {
  stderr.writeln('translate_recorded_events: $why');
  exit(code);
}
