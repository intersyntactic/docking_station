/// Running the docking station: reading the logbook, deciding each event,
/// and sending each decision to it.
library;

import 'dart:convert' show jsonEncode, utf8;
import 'dart:io' show stderr;
import 'dart:typed_data' show Uint8List;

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
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show Kind, SenderWritableKind;
// The translations alone: the package's other readers parse a delivery's
// evidence, what an outsider sent, which the docking station never reads.
import 'package:is_relayed_event_vocabulary/relayed_translation.dart';

import 'decide.dart';
import 'decided.dart';
import 'rules.dart';

/// Why [runDockingStation] stopped, when starting it again would stop it the
/// same way: the logbook holds, or refuses, something no restart changes,
/// such as a second start entry or a decision it can't read.
final class LogbookNoRestartChanges implements Exception {
  const LogbookNoRestartChanges(this.why);

  final String why;

  @override
  String toString() => 'LogbookNoRestartChanges: $why';
}

/// Why [runDockingStation] stopped at the delivery [entry]: its head is in
/// [format], newer than [newestThisReads], the newest this build reads. The
/// head may be good, so nothing from it or after it is decided; a build
/// that reads [format] decides it, and what follows, from the logbook.
final class RelayedHeadNewerThanThisReads implements Exception {
  const RelayedHeadNewerThanThisReads({
    required this.entry,
    required this.format,
    required this.newestThisReads,
  });

  final ObjectId entry;
  final int format;
  final int newestThisReads;

  @override
  String toString() =>
      'RelayedHeadNewerThanThisReads: the delivery ${entry.hex} has head '
      'format $format; this build reads up to $newestThisReads';
}

/// The kinds [runDockingStation] subscribes to, reading the relayed
/// deliveries of [sources] with a start entry of [startKind]. The logbook
/// refuses a subscription naming any kind it doesn't let this reader see, so
/// its grant must cover every one; [printSubscribedKinds] prints them.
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
/// relayed deliveries of [sources], each the entries of that source's kind,
/// its decisions, the rules versions and its start entry, the one entry of
/// [startKind]. A delivery's relay recorded its translations in it, one for
/// each event the delivery held; the docking station reads only those,
/// never the evidence beside them. Each translation is a delivery item,
/// named by the entry and its position, and each decision is taken into a
/// [DecidedSoFar]. Once the subscription has caught up and at least one rules
/// version is in, each item after the start entry with no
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
/// would each write one. A delivery before it is never decided. A delivery
/// whose head is broken under a format this reads is decided as one
/// [RelayedEventUnreadable] at position 0, and noted. One whose head is in
/// a newer format stops it with a [RelayedHeadNewerThanThisReads], before
/// anything from it is decided. With no start entry
/// yet, nothing is decided until one comes. A second start entry, or a decision before the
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
    SenderWritableKind kind,
    List<int> body, {
    ObjectId? previous,
  })
  send,
  required Kind startKind,
  required Set<RelayedEventSource> sources,
  required DecidesWhichAddressStartsAMission missions,
  required TurnRule turns,
  void Function(String line) note = writeLineToStderr,
}) async {
  // Only its sources' deliveries: the sender table lets one relay write each
  // kind, so no other kind can carry an event it should take. A source added
  // later has its deliveries decided from the start entry on, since none of
  // them were subscribed to before.
  final eventKinds = {for (final source in sources) source.kind};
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
  // Each delivery item after the start entry read but not yet decided, with
  // its translation, in the logbook's order, and for a delivery whose head
  // couldn't be read, why, to note once it is decided.
  final waiting = <DeliveryItem, (Translation, String?)>{};

  // Sends [body] after the decisions' tip, [what] naming it in a stop.
  // Null when another docking station has written first: what it wrote
  // comes on the logbook.
  Future<ObjectId?> sendAfterTip(
    SenderWritableKind kind,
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

  // Writes each owed settings choice, then decides each waiting item, in
  // order, writing the choice an admission owes before the next item.
  // Returns early when another docking station has written first.
  Future<void> decideWaiting(ObjectId start) async {
    while (true) {
      if (decided.firstOwedChoice case final choice?) {
        final entry = await sendAfterTip(
          DockingStationEntryKind.callSettingsChosen,
          utf8.encode(jsonEncode(choice.toJson())),
          start,
          'the settings choice at ${choice.event}',
        );
        if (entry == null) return;
        decided.takeChoice(entry, choice);
        continue;
      }
      if (waiting.isEmpty) return;
      final MapEntry(key: event, value: (translation, unreadableWhy)) =
          waiting.entries.first;
      final decision = decide(
        event,
        translation,
        decided,
        missions: missions,
        turns: turns,
      );
      final (kind, body) = encodeDecision(decision);
      final entry = await sendAfterTip(
        kind,
        body,
        start,
        'the decision on $event',
      );
      if (entry == null) return;
      decided.take(entry, decision);
      waiting.remove(event);
      // Noted once, as decided: a relay on the head format this reads never
      // writes such a head. A relay on an older one does, so relays move to
      // a new head format before the station that reads only it starts.
      if (unreadableWhy != null) {
        note('ERROR: $event: $unreadableWhy; decided relayed-event-unreadable');
      }
    }
  }

  var caughtUp = false;
  // Whether any rules version is in the logbook. Its content is the
  // flight director's to read; until one is written, every trajectory would
  // start with no rules to act under, so nothing is decided.
  var rulesWritten = false;
  var saidWaitingForRules = false;
  final kinds = kindsTheDockingStationReads(
    sources: sources,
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
        // A delivery before the start entry is never decided.
        if (start == null) break;
        for (final (position, (translation, why)) in _translations(
          id,
          kind,
          item.body,
        ).indexed) {
          waiting[DeliveryItem(id, position)] = (translation, why);
        }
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

/// The translations the relay recorded in the delivery [entry] of [kind],
/// in order, each with null; or, when its head is broken under a format
/// this reads, a single [Unreadable] with why, to be noted once it is
/// decided. A head in a newer format throws [RelayedHeadNewerThanThisReads]:
/// it may be good, so nothing is decided from it. The evidence after the
/// head is never read.
List<(Translation, String?)> _translations(
  ObjectId entry,
  Kind kind,
  Uint8List body,
) => switch (RelayedTranslation.read(entry, kind, body)) {
  null => throw StateError('$kind was subscribed to but is no delivery kind'),
  EntryRead(value: final read) => [
    for (final translation in read.translations.items) (translation, null),
  ],
  // Its message holds none of the sender's text.
  EntryRefused(:final refusal) => [
    (const Unreadable(), 'its head could not be read: ${refusal.message}'),
  ],
  EntryHeadNewerThanThisReads(:final format, :final newestThisReads) =>
    throw RelayedHeadNewerThanThisReads(
      entry: entry,
      format: format,
      newestThisReads: newestThisReads,
    ),
};

/// Writes [line] to standard error, where the service manager's journal
/// keeps it.
void writeLineToStderr(String line) => stderr.writeln('docking station: $line');
