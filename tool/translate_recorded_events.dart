/// Reads every relayed event a logbook holds for the service's compiled-in
/// translators, steps each through its source's translator as the docking
/// station does, and prints one line per event saying what it came to. It
/// only reads.
///
///   dart run tool/translate_recorded_events.dart
///     --read-socket=PATH      the logbook's read socket
///     --start-kind=KIND       the kind of the docking station's start entry
///     --expect-source=NAME    a source with at least one event after the
///                             start entry, such as `teams`; repeatable
///
/// Each line is the entry's hex, its source, `before-start` or
/// `after-start`, and the outcome: `key` and the event key,
/// `nothing-to-admit`, `unreadable-envelope`, `translator-unreadable`, or
/// `translator-behind` with the versions the translator reads and the event
/// is on, where it stops as the docking station does. Run it under two
/// builds of the service and diff the outputs to see which events a new build translates differently:
/// an event whose key changes would not be caught as a redelivery after a
/// translator swap, and one that goes from a key to `nothing-to-admit`
/// would be dropped. Standard error ends with the counts and every key
/// outside 1 to 600 printable ASCII characters.
///
/// It exits 0 when every key is within that bound and something was
/// checked; 1 when a key is outside the bound; 2 when nothing was checked:
/// no event came after the start entry, or none from an `--expect-source`;
/// 3 when a translator is behind its relay, so this build can't check the
/// logbook past that event; 64 for bad arguments; 65 when the subscription ended before it caught
/// up.
library;

import 'dart:io';

import 'package:is_docking_station_service/is_docking_station_service.dart'
    show compiledInTranslators;
import 'package:is_logbook_client/is_logbook_client.dart' show LogbookReader;
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;

import 'src/recorded_event_outcomes.dart';

const _once = {'read-socket', 'start-kind'};
const _expectSource = 'expect-source';

Future<void> main(List<String> arguments) async {
  final given = <String, String>{};
  final expected = <RelayedEventSource>{};
  final translated = {
    for (final translator in compiledInTranslators) translator.source,
  };
  for (final argument in arguments) {
    final match = RegExp(r'^--([a-z-]+)=(.+)$').firstMatch(argument);
    final name = match?.group(1);
    final value = match?.group(2);
    if (match == null || value == null) {
      _exit('unknown argument: $argument', 64);
    }
    if (name == _expectSource) {
      final source = RelayedEventSource.parse(value);
      if (source == null || !translated.contains(source)) {
        _exit(
          '--$_expectSource=$value is not one of the translated sources: '
          '${[for (final s in translated) s.value].join(', ')}',
          64,
        );
      }
      expected.add(source);
      continue;
    }
    if (!_once.contains(name)) _exit('unknown argument: $argument', 64);
    if (given.containsKey(name)) _exit('--$name given twice', 64);
    given[name!] = value;
  }
  for (final name in _once) {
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
  stderr.writeln('events read: ${outcomes.length}');
  for (final source in translated) {
    final after = outcomes.where((o) => o.afterStart && o.source == source);
    stderr.writeln('after the start entry, ${source.value}: ${after.length}');
  }
  switch (verdictOf(outcomes, expected: expected)) {
    case OutsideTheBound(outcomes: final outside):
      stderr.writeln('keys outside the bound: ${outside.length}');
      for (final outcome in outside) {
        stderr.writeln('  ${outcome.line}');
      }
      exit(1);
    case TranslatorBehind(:final outcome):
      _exit(
        'a translator is behind its relay, so nothing after it was '
        'checked: ${outcome.line}',
        3,
      );
    case NothingChecked(:final missing):
      _exit(switch (missing) {
        _ when missing.isEmpty =>
          'no event after the start entry, so nothing was checked',
        _ =>
          'no event after the start entry from '
              '${[for (final s in missing) s.value].join(', ')}, '
              'so nothing of it was checked',
      }, 2);
    case AllWithinTheBound():
      stderr.writeln('keys outside the bound: 0');
      exit(0);
  }
}

Never _exit(String why, int code) {
  stderr.writeln('translate_recorded_events: $why');
  exit(code);
}
