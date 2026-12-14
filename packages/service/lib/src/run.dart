/// Running the docking station: reading the logbook, deciding each event,
/// and sending each decision to it.
library;

import 'dart:convert' show jsonEncode, utf8;
import 'dart:io' show stderr;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_logbook_client/is_logbook_client.dart'
    show
        AlreadyRecorded,
        CaughtUp,
        Entry,
        NotTip,
        Subscribed,
        Unanswered,
        WriteFailed,
        WriteRefused,
        WriteResult,
        Written;
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEvent, RelayedEventSource;

import 'decide.dart';
import 'decided.dart';

import 'package:is_docking_station_format/is_docking_station_format.dart';

import 'rules.dart';
import 'translator_with_state.dart';

/// Why [runDockingStation] stopped, when starting it again would stop it the
/// same way: the logbook holds, or refuses, something no restart changes,
/// such as a second start entry or a decision it can't read.
final class LogbookNoRestartChanges implements Exception {
  const LogbookNoRestartChanges(this.why);

  final String why;

  @override
  String toString() => 'LogbookNoRestartChanges: $why';
}

/// Why [runDockingStation] stopped at [event], from [source]: it is on
/// version [eventVersion] of its source's wire, and the translator built in
/// reads up to [readsVersion]. Only a build with a newer translator gets
/// past it, so a restart of this one would stop here again.
final class TranslatorBehindRelayStop implements Exception {
  const TranslatorBehindRelayStop({
    required this.event,
    required this.source,
    required this.readsVersion,
    required this.eventVersion,
  });

  final ObjectId event;
  final RelayedEventSource source;
  final int readsVersion;
  final int eventVersion;

  @override
  String toString() =>
      'the ${source.value} translator reads up to version $readsVersion, '
      'and the event ${event.hex} is on version $eventVersion';
}

/// An event read but not yet decided: translated, or unreadable, [why]
/// saying whose reading failed.
sealed class _Waiting {
  const _Waiting();
}

final class _Translated extends _Waiting {
  const _Translated(this.event);

  final TranslatedEvent event;
}

final class _Unreadable extends _Waiting {
  const _Unreadable(this.why);

  final String why;
}

/// The kinds [runDockingStation] subscribes to, with translators for
/// [sources] and a start entry of [startKind]. The logbook refuses a
/// subscription naming any kind it doesn't let this reader see, so its grant
/// must cover every one; [printSubscribedKinds] prints them.
Set<Kind> kindsTheDockingStationReads({
  required Iterable<RelayedEventSource> sources,
  required Kind startKind,
}) => {
  for (final source in sources) source.kind,
  ...DockingStationEntryKind.decisions,
  DockingStationEntryKind.callSettingsChosen,
  DockingStationEntryKind.rulesVersion,
  startKind,
};

/// Runs the docking station until [subscribe]'s stream ends, which it never
/// should: the caller treats a return as the logbook going away.
///
/// It reads the logbook from its start, subscribing with [subscribe] to the
/// events of its [translators]' sources, each the entries of that source's
/// kind, its decisions, the rules versions and its start entry, the one entry
/// of [startKind]. Each event is translated by the one of [translators] for
/// its source, in the logbook's order, and each decision is taken into a
/// [DecidedSoFar]. Once the subscription has caught up and at least one rules
/// version is in, each event after the start entry with no
/// decision is decided under [missions] and [turns], in order, and sent with
/// [send], naming the decision before it as previous, or the start entry for
/// the first; so is each event after that, as it comes. A settings choice
/// admitted onto a trajectory owes a `call-settings-chosen` entry, which is
/// sent next in the same chain, before any other event is decided, and its
/// subscription takes those entries back in, so a choice whose entry never
/// got in is sent when it starts again, and one already in is not.
/// [subscribe] and [send] are a `LogbookReader`'s and a `LogbookWriter`'s,
/// or stand-ins.
///
/// [note] is given one line for each rules version read, naming its entry
/// id, and one when caught up with none, so a gate that stays shut is
/// visible.
///
/// The start entry is written once, at setup, by whoever sets the docking
/// station up, never by the docking station: two of them starting at once
/// would each write one. An event before it is translated, so a translator
/// learns from its history, but never decided. With no start entry yet, nothing is
/// decided until one comes. A second start entry, or a decision before the
/// first, stops it: there is one start entry, and nothing resets what was
/// decided.
///
/// When the logbook answers [AlreadyRecorded], these exact bytes are in, so
/// this decision is, after the same tip, whoever sent them: it is taken as
/// if [Written]. When it answers [NotTip], the decisions' chain has moved on:
/// another docking station decided first, and its decision comes on the
/// logbook to be taken like any other. A failed add, or no answer, stops it
/// with a [StateError]: the decision may or may not be in, and deciding on
/// regardless could admit an event twice; started again, it reads back
/// whatever got in. A refusal for some other reason, such as a sender table
/// that doesn't allow the kind, stops it with a [LogbookNoRestartChanges], as
/// do a second start entry, a decision before the first, and an entry it
/// can't read: starting again would meet each the same way.
Future<void> runDockingStation({
  required Stream<Subscribed> Function(Set<Kind> kinds) subscribe,
  required Future<WriteResult> Function(
    Kind kind,
    List<int> body, {
    ObjectId? previous,
  })
  send,
  required Kind startKind,
  required Iterable<TranslatesRelayedEvents<Object?>> translators,
  required DecidesWhichAddressStartsAMission missions,
  required TurnRule turns,
  void Function(String line) note = writeLineToStderr,
}) async {
  final bySource = <RelayedEventSource, TranslatorWithState<Object?>>{};
  for (final translator in translators) {
    if (bySource.containsKey(translator.source)) {
      throw ArgumentError.value(
        translator.source,
        'translators',
        'two translators for one source',
      );
    }
    bySource[translator.source] = TranslatorWithState(translator);
  }
  // Only its translators' sources' events: the sender table lets one relay
  // write each kind, so no other kind can carry an event it should take.
  // A translator added later is given its source's events from the start
  // entry on, since none of them were subscribed to before.
  final eventKinds = {for (final source in bySource.keys) source.kind};
  final rulesVersionKind = DockingStationEntryKind.rulesVersion;
  final choiceKind = DockingStationEntryKind.callSettingsChosen;
  if (RelayedEventSource.ofKind(startKind) != null ||
      DockingStationEntryKind.decisions.contains(startKind) ||
      startKind == rulesVersionKind ||
      startKind == choiceKind) {
    throw ArgumentError.value(
      startKind,
      'startKind',
      'is the kind of an event, a decision, a rules version or a settings '
          'choice',
    );
  }
  final decided = DecidedSoFar();
  // The start entry, once it has come.
  ObjectId? start;
  // Each event after the start entry read but not yet decided, with its
  // translation, in the logbook's order.
  final waiting = <ObjectId, _Waiting>{};

  // Sends [body] after the decisions' tip, [what] naming it in a stop.
  // Null when another docking station has written first: what it wrote
  // comes on the logbook.
  Future<ObjectId?> sendAfterTip(
    Kind kind,
    List<int> body,
    ObjectId start,
    String what,
  ) async => switch (await send(kind, body, previous: decided.tip ?? start)) {
    Written(:final entry) || AlreadyRecorded(:final entry) => entry,
    NotTip() => null,
    WriteRefused(:final why) => throw LogbookNoRestartChanges(
      '$what was refused: $why',
    ),
    WriteFailed(:final why) || Unanswered(:final why) => throw StateError(
      '$what may or may not be in: $why',
    ),
  };

  // Writes each owed settings choice, then decides each waiting event, in
  // order, writing the choice an admission owes before the next event.
  // Returns early when another docking station has written first.
  Future<void> decideWaiting(ObjectId start) async {
    while (true) {
      if (decided.firstOwedChoice case final choice?) {
        final entry = await sendAfterTip(
          DockingStationEntryKind.callSettingsChosen,
          utf8.encode(jsonEncode(choice.toJson())),
          start,
          'the settings choice at ${choice.event.hex}',
        );
        if (entry == null) return;
        decided.takeChoice(entry, choice);
        continue;
      }
      if (waiting.isEmpty) return;
      final MapEntry(key: event, value: read) = waiting.entries.first;
      final decision = decide(
        event,
        switch (read) {
          _Translated(:final event) => event,
          _Unreadable() => null,
        },
        decided,
        missions: missions,
        turns: turns,
      );
      final (kind, body) = encodeDecision(decision);
      final entry = await sendAfterTip(
        kind,
        body,
        start,
        'the decision on ${event.hex}',
      );
      if (entry == null) return;
      decided.take(entry, decision);
      waiting.remove(event);
      // Logged once, as decided: no relay of its source writes such bytes.
      if (read case _Unreadable(:final why)) {
        note('ERROR: ${event.hex}: $why; decided relayed-event-unreadable');
      }
    }
  }

  var caughtUp = false;
  // Whether any rules version is in the logbook. Its content is the
  // airlock's to read; until one is written, every trajectory would start
  // with no rules to act under, so nothing is decided.
  var rulesWritten = false;
  var saidWaitingForRules = false;
  final kinds = kindsTheDockingStationReads(
    sources: bySource.keys,
    startKind: startKind,
  );
  await for (final item in subscribe(kinds)) {
    switch (item) {
      case Entry(:final id, :final kind) when kind == rulesVersionKind:
        rulesWritten = true;
        note('rules version ${id.hex} read');
      case Entry(:final id, :final kind) when kind == choiceKind:
        if (start == null) {
          throw LogbookNoRestartChanges(
            'the settings choice ${id.hex} is before any start',
          );
        }
        final CallSettingsChosen choice;
        try {
          choice = CallSettingsChosen.fromJson(
            JsonObject.decode(utf8.decode(item.body)),
          );
        } on FormatException {
          throw LogbookNoRestartChanges(
            'cannot read the settings choice ${id.hex}',
          );
        }
        decided.takeChoice(id, choice);
      case Entry(:final id, :final kind) when eventKinds.contains(kind):
        // Translated whether or not it is decided, so a translator learns
        // from the events before the start entry too.
        // A stop at a translator behind the relay comes before any state is
        // kept for its event, so the next build steps it from the same
        // state.
        final _Waiting read;
        if (RelayedEvent.read(id, kind, item.body) case final event?) {
          final translator =
              bySource[event.source] ??
              (throw StateError(
                'no translator for ${event.source.value}, '
                'whose kind $kind was subscribed to',
              ));
          read = switch (translator.step(event)) {
            EventTranslated(:final event) => _Translated(event),
            EventUnreadable() => _Unreadable(
              'the ${event.source.value} translator answered unreadable',
            ),
            TranslatorBehindRelay(:final readsVersion, :final eventVersion) =>
              throw TranslatorBehindRelayStop(
                event: id,
                source: event.source,
                readsVersion: readsVersion,
                eventVersion: eventVersion,
              ),
          };
        } else {
          read = _Unreadable(
            'the relayed event of kind $kind could not be read',
          );
        }
        if (start != null) waiting[id] = read;
      case Entry(:final id, :final kind) when kind == startKind:
        if (start != null) {
          throw LogbookNoRestartChanges(
            'a second start entry ${id.hex}, after ${start.hex}',
          );
        }
        start = id;
      case Entry(:final id, :final kind):
        if (start == null) {
          throw LogbookNoRestartChanges(
            'the decision ${id.hex} is before any start',
          );
        }
        final decision =
            decodeDecision(kind, item.body) ??
            (throw LogbookNoRestartChanges(
              'cannot read the decision ${id.hex}',
            ));
        decided.take(id, decision);
        if (decision case DecidedAtEvent(:final event)) waiting.remove(event);
      case CaughtUp():
        caughtUp = true;
    }
    if (caughtUp && start != null) {
      if (rulesWritten) {
        await decideWaiting(start);
      } else if (!saidWaitingForRules) {
        // Once, so a service that can't read or hasn't been given a rules
        // version says why it decides nothing.
        saidWaitingForRules = true;
        note(
          'caught up, but no rules-version entry is in the logbook: '
          'deciding nothing until one is written',
        );
      }
    }
  }
}

/// Writes [line] to standard error, where the service manager's journal
/// keeps it.
void writeLineToStderr(String line) => stderr.writeln('docking station: $line');
