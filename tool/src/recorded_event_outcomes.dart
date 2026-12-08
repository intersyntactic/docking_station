/// What each relayed event a logbook holds comes to under the compiled-in
/// translators, stepped as the docking station steps them.
library;

import 'dart:convert' show jsonEncode;

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem;
import 'package:is_docking_station_api/is_docking_station_api.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey, RelayedEvent, RelayedEventSource;

/// The bound is_relayed_event_vocabulary 0.6.0 puts on an event key.
final eventKeyBound = RegExp(r'^[\x21-\x7e]{1,600}$');

/// What one event came to.
sealed class Outcome {
  const Outcome();
}

/// Its translator named it by [key].
final class KeyOutcome extends Outcome {
  const KeyOutcome(this.key);

  final String key;
}

/// Its translator found nothing to admit.
final class NothingToAdmitOutcome extends Outcome {
  const NothingToAdmitOutcome();
}

/// Its body is not what a relay records.
final class UnreadableEnvelopeOutcome extends Outcome {
  const UnreadableEnvelopeOutcome();
}

/// The event at [entry], from [source], whether it came [afterStart], and
/// its [outcome].
final class RecordedEventOutcome {
  const RecordedEventOutcome(
    this.entry,
    this.source,
    this.afterStart,
    this.outcome,
  );

  final ObjectId entry;
  final RelayedEventSource source;
  final bool afterStart;
  final Outcome outcome;

  /// One line, with a key JSON-quoted so any character in it prints visibly.
  String get line => [
    entry.hex,
    source.value,
    afterStart ? 'after-start' : 'before-start',
    switch (outcome) {
      KeyOutcome(:final key) => 'key ${jsonEncode(key)}',
      NothingToAdmitOutcome() => 'nothing-to-admit',
      UnreadableEnvelopeOutcome() => 'unreadable-envelope',
    },
  ].join(' ');
}

/// What a run of [outcomes] shows: [OutsideTheBound] with every key outside
/// [eventKeyBound]; or else [NothingChecked] when no event came after the
/// start entry, or none from one of the [expected] sources; or else
/// [AllWithinTheBound].
CheckVerdict verdictOf(
  List<RecordedEventOutcome> outcomes, {
  Set<RelayedEventSource> expected = const {},
}) {
  final outside = [
    for (final outcome in outcomes)
      if (outcome.outcome case KeyOutcome(:final key)
          when !eventKeyBound.hasMatch(key))
        outcome,
  ];
  if (outside.isNotEmpty) return OutsideTheBound(outside);
  final checked = {
    for (final outcome in outcomes)
      if (outcome.afterStart) outcome.source,
  };
  if (checked.isEmpty) return NothingChecked(expected);
  final missing = expected.difference(checked);
  if (missing.isNotEmpty) return NothingChecked(missing);
  return const AllWithinTheBound();
}

/// What the check came to.
sealed class CheckVerdict {
  const CheckVerdict();
}

/// Every key is within the bound, and some event came after the start.
final class AllWithinTheBound extends CheckVerdict {
  const AllWithinTheBound();
}

/// [outcomes] are the events whose keys are outside the bound.
final class OutsideTheBound extends CheckVerdict {
  const OutsideTheBound(this.outcomes);

  final List<RecordedEventOutcome> outcomes;
}

/// No event came after the start entry, or none from each of [missing],
/// the expected sources with nothing to check.
final class NothingChecked extends CheckVerdict {
  const NothingChecked(this.missing);

  final Set<RelayedEventSource> missing;
}

/// Every event of [translators]' sources up to the logbook's `caught-up`,
/// in order, with what it came to; null when the subscription ends first.
///
/// A translator's state is kept as the docking station keeps it: the state
/// from an event at an address and key already seen is discarded.
Future<List<RecordedEventOutcome>?> recordedEventOutcomes({
  required Stream<Subscribed> Function(Set<Kind> kinds) subscribe,
  required Iterable<TranslatesRelayedEvents<Object?>> translators,
  required Kind startKind,
}) async {
  final bySource = {
    for (final translator in translators)
      translator.source: _Stepping(translator),
  };
  final kinds = {for (final source in bySource.keys) source.kind, startKind};
  final outcomes = <RecordedEventOutcome>[];
  var afterStart = false;
  await for (final item in subscribe(kinds)) {
    switch (item) {
      case CaughtUp():
        return outcomes;
      case Entry(:final kind) when kind == startKind:
        afterStart = true;
      case Entry(:final id, :final kind, :final body):
        // Subscribed only to these sources' kinds, so every other entry is
        // one of theirs.
        final source = RelayedEventSource.ofKind(kind)!;
        final event = RelayedEvent.read(id, kind, body);
        final Outcome outcome = switch (event) {
          null => const UnreadableEnvelopeOutcome(),
          final event => switch (bySource[event.source]?.step(event)) {
            AddressedEvent(:final key) => KeyOutcome(key.value),
            NothingToAdmit() || null => const NothingToAdmitOutcome(),
          },
        };
        outcomes.add(RecordedEventOutcome(id, source, afterStart, outcome));
    }
  }
  return null;
}

/// One translator with its state, kept as run.dart's `_TranslatorWithState`
/// keeps it.
final class _Stepping {
  _Stepping(this._translator) : _state = _translator.start;

  final TranslatesRelayedEvents<Object?> _translator;
  Object? _state;
  final _seen = <(AddressInExternalSystem, EventKey)>{};

  TranslatedEvent step(RelayedEvent event) {
    final (state, translated) = _translator.step(_state, event);
    final firstTime = switch (translated) {
      AddressedEvent(:final addressInExternalSystem, :final key) => _seen.add((
        addressInExternalSystem,
        key,
      )),
      NothingToAdmit() => true,
    };
    if (firstTime) _state = state;
    return translated;
  }
}
