/// Reads every relayed event a logbook holds for the translators passed in,
/// steps each through its source's translator as the docking station does,
/// and prints one line per event saying what it came to. It only reads.
///
///   translate_recorded_events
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
/// builds of the service and diff the outputs to see which events a new
/// build translates differently: an event whose key changes would not be
/// caught as a redelivery after a translator swap, and one that goes from a
/// key to `nothing-to-admit` would be dropped. Standard error ends with the
/// counts and every key outside 1 to 600 printable ASCII characters.
library;

import 'dart:io';

import 'package:is_docking_station_format/is_docking_station_format.dart'
    show TranslatesRelayedEvents;
import 'package:is_logbook_client/is_logbook_client.dart' show LogbookReader;
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;

import '../recorded_event_outcomes.dart';

const _once = {'read-socket', 'start-kind'};
const _expectSource = 'expect-source';

/// Checks the logbook [arguments] name under [translators] and returns the
/// exit code: 0 when every key is within the bound and something was
/// checked; 1 when a key is outside the bound; 2 when nothing was checked:
/// no event came after the start entry, or none from an `--expect-source`;
/// 3 when a translator is behind its relay, so this build can't check the
/// logbook past that event; 64 for bad arguments; 65 when the subscription
/// ended before it caught up. It writes to [standardOutput] and
/// [standardError], stdout and stderr unless given.
Future<int> runTranslateRecordedEventsCommand(
  List<String> arguments, {
  required List<TranslatesRelayedEvents<Object?>> translators,
  StringSink? standardOutput,
  StringSink? standardError,
}) async {
  final err = standardError ?? stderr;
  int fail(String why, int code) {
    err.writeln('translate_recorded_events: $why');
    return code;
  }

  final given = <String, String>{};
  final expected = <RelayedEventSource>{};
  final translated = {for (final translator in translators) translator.source};
  for (final argument in arguments) {
    final match = RegExp(r'^--([a-z-]+)=(.+)$').firstMatch(argument);
    final name = match?.group(1);
    final value = match?.group(2);
    if (match == null || name == null || value == null) {
      return fail('unknown argument: $argument', 64);
    }
    if (name == _expectSource) {
      final source = RelayedEventSource.parse(value);
      if (source == null || !translated.contains(source)) {
        return fail(
          '--$_expectSource=$value is not one of the translated sources: '
          '${[for (final s in translated) s.value].join(', ')}',
          64,
        );
      }
      expected.add(source);
      continue;
    }
    if (!_once.contains(name)) return fail('unknown argument: $argument', 64);
    if (given.containsKey(name)) return fail('--$name given twice', 64);
    given[name] = value;
  }
  for (final name in _once) {
    if (!given.containsKey(name)) return fail('--$name is required', 64);
  }
  final startKind = Kind.parse(given['start-kind']!);
  if (startKind == null) return fail('--start-kind is not a kind', 64);

  final reader = LogbookReader(given['read-socket']!);
  final outcomes = await recordedEventOutcomes(
    subscribe: (kinds) => reader.subscribe(kinds: kinds),
    translators: translators,
    startKind: startKind,
  );
  if (outcomes == null) {
    return fail('the subscription ended before it caught up', 65);
  }
  final out = standardOutput ?? stdout;
  for (final outcome in outcomes) {
    out.writeln(outcome.line);
  }
  err.writeln('events read: ${outcomes.length}');
  for (final source in translated) {
    final after = outcomes.where((o) => o.afterStart && o.source == source);
    err.writeln('after the start entry, ${source.value}: ${after.length}');
  }
  switch (verdictOf(outcomes, expected: expected)) {
    case OutsideTheBound(outcomes: final outside):
      err.writeln('keys outside the bound: ${outside.length}');
      for (final outcome in outside) {
        err.writeln('  ${outcome.line}');
      }
      return 1;
    case TranslatorBehind(:final outcome):
      return fail(
        'a translator is behind its relay, so nothing after it was '
        'checked: ${outcome.line}',
        3,
      );
    case NothingChecked(:final missing):
      return fail(switch (missing) {
        _ when missing.isEmpty =>
          'no event after the start entry, so nothing was checked',
        _ =>
          'no event after the start entry from '
              '${[for (final s in missing) s.value].join(', ')}, '
              'so nothing of it was checked',
      }, 2);
    case AllWithinTheBound():
      err.writeln('keys outside the bound: 0');
      return 0;
  }
}
