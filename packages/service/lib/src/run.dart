/// Running the docking station: reading the logbook, deciding each event,
/// and sending each decision to it.
library;

import 'dart:async' show Completer, StreamIterator, Timer;
import 'dart:convert' show jsonEncode, utf8;
import 'dart:io' show stderr;
import 'dart:typed_data' show Uint8List;

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_deck_chief_entries/is_deck_chief_entries.dart'
    show RefusedAtStart, TrajectoryStoppedAtUnreadableEntry;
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
// A relay's entry holds one translated event and never what an outsider
// sent.
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show DecidedBy, TrajectoryId;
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

/// Why [runDockingStation] stopped at the relay's entry [entry]: it is in
/// [format], newer than [newestThisReads], the newest this build reads. The
/// entry may be good, so nothing from it or after it is decided; a build
/// that reads [format] decides it, and what follows, from the logbook.
final class RelayedTranslationNewerThanThisReads implements Exception {
  const RelayedTranslationNewerThanThisReads({
    required this.entry,
    required this.format,
    required this.newestThisReads,
  });

  final ObjectId entry;
  final int format;
  final int newestThisReads;

  @override
  String toString() =>
      'RelayedTranslationNewerThanThisReads: the entry ${entry.hex} is in '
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
  ..._deckChiefKinds,
  startKind,
};

/// The deck chief's entries saying no agent runs on a trajectory.
final _deckChiefKinds = {
  TrajectoryStoppedAtUnreadableEntry.kind,
  RefusedAtStart.kind,
};

/// Runs the docking station until [subscribe]'s stream ends, which it never
/// should: the caller treats a return as the logbook going away.
///
/// It reads the logbook from its start, subscribing with [subscribe] to the
/// relayed events of [sources], each the entries of that source's kind,
/// its decisions, the rules versions and its start entry, the one entry of
/// [startKind]. A relay records one entry for each event it translated, so
/// an event is named by its entry, and each decision is taken into a
/// [DecidedSoFar]. Once the subscription has caught up and at least one rules
/// version is in, each relay's entry after the start entry with no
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
/// It also reads the deck chief's entries saying no agent runs on a trajectory,
/// and closes each such trajectory still open. One refused at start is closed
/// at once. One stopped is closed after [waitBeforeClosingStopped], timed with
/// [startTimer], so that its conversation can be told first, or as soon as a
/// message comes that would start a new one in its place. Started again, it
/// waits the whole time again. An entry of the deck chief's it can't read is
/// noted, and its trajectory stays open until a person or an operator closes
/// it.
///
/// [note] is given one line for each rules version read, naming its entry
/// id, and one when caught up with none, so a gate that stays shut is
/// visible.
///
/// The start entry is written once, at setup, by whoever sets the docking
/// station up, never by the docking station: two of them starting at once
/// would each write one. A relay's entry before it is never decided. One
/// broken under a format this reads is decided [RelayedEventUnreadable], and
/// noted. One in a newer format stops it with a
/// [RelayedTranslationNewerThanThisReads], before it is decided. With no start entry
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
  required Duration waitBeforeClosingStopped,
  Timer Function(Duration wait, void Function() then) startTimer = Timer.new,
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
      _deckChiefKinds.contains(startKind) ||
      startKind == rulesVersionKind ||
      startKind == choiceKind) {
    throw ArgumentError.value(
      startKind,
      'startKind',
      'is the kind of an event, a decision, a rules version, a settings '
          'choice or an entry of the deck chief\'s',
    );
  }
  final decided = DecidedSoFar();
  // The start entry, once it has come.
  ObjectId? start;
  // Each relay's entry after the start entry read but not yet decided, as
  // read, in the logbook's order.
  final waiting = <ObjectId, _EntryReadOrRefused>{};

  // The wait of each stopped trajectory still open, and those whose wait is
  // over. [waitOver] completes when one ends, and is then replaced.
  final waits = <TrajectoryId, Timer>{};
  final waited = <TrajectoryId>{};
  var waitOver = Completer<void>();

  // Starts the wait of each stopped trajectory that has none, and ends that
  // of each one closed since.
  void keepWaits() {
    final withoutAgent = decided.withoutAgent;
    waits.removeWhere((trajectory, timer) {
      if (withoutAgent.containsKey(trajectory)) return false;
      timer.cancel();
      return true;
    });
    waited.removeWhere((trajectory) => !withoutAgent.containsKey(trajectory));
    for (final MapEntry(key: trajectory, value: (deckChiefEntry: _, :why))
        in withoutAgent.entries) {
      switch (why) {
        case WhyNoAgentRuns.refusedAtStart:
          break;
        case WhyNoAgentRuns.stoppedAtUnreadableEntry:
          waits.putIfAbsent(
            trajectory,
            () => startTimer(waitBeforeClosingStopped, () {
              waited.add(trajectory);
              if (!waitOver.isCompleted) waitOver.complete();
            }),
          );
      }
    }
  }

  // The first trajectory no agent runs on whose close is due now.
  TrajectoryId? closeDue() => decided.withoutAgent.entries
      .where(
        (e) => switch (e.value.why) {
          WhyNoAgentRuns.refusedAtStart => true,
          WhyNoAgentRuns.stoppedAtUnreadableEntry => waited.contains(e.key),
        },
      )
      .firstOrNull
      ?.key;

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

  // Closes [trajectory], which no agent runs on. False when another docking
  // station has written first.
  Future<bool> closeWithoutAgent(
    TrajectoryId trajectory,
    ObjectId start,
  ) async {
    final (:deckChiefEntry, :why) = decided.withoutAgent[trajectory]!;
    final close = TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt(
      trajectory: trajectory,
      mission: decided.missionOfTrajectory(trajectory),
      deckChiefEntry: deckChiefEntry,
    );
    final (kind, body) = encodeDecision(close);
    final entry = await sendAfterTip(
      kind,
      body,
      start,
      'the close of ${trajectory.hex}',
    );
    if (entry == null) return false;
    decided.take(entry, close);
    note(
      '${trajectory.hex}: closed, since the deck chief '
      '${switch (why) {
        WhyNoAgentRuns.stoppedAtUnreadableEntry => 'stopped it',
        WhyNoAgentRuns.refusedAtStart => 'refused it at start',
      }}: ${deckChiefEntry.hex}',
    );
    return true;
  }

  // Writes each owed settings choice and each close that is due, then decides
  // each waiting item, in order, writing the choice an admission owes, and
  // the close a message needs first, before the next item.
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
      if (closeDue() case final trajectory?) {
        if (!await closeWithoutAgent(trajectory, start)) return;
        continue;
      }
      if (waiting.isEmpty) return;
      final MapEntry(key: event, value: read) = waiting.entries.first;
      final closesFirst = switch (read) {
        _Read(:final translation) => trajectoryToCloseBefore(
          translation.event,
          decided,
          turns: turns,
        ),
        _Refused() => null,
      };
      if (closesFirst != null) {
        if (!await closeWithoutAgent(closesFirst, start)) return;
        continue;
      }
      final decision = switch (read) {
        _Read(:final translation) => decide(
          event,
          translation.event,
          decided,
          missions: missions,
          turns: turns,
        ),
        _Refused() => RelayedEventUnreadable(event, by: DecidedBy.rules),
      };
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
      // Noted once, as decided: a relay on the format this reads never
      // writes such an entry. A relay on an older one does, so relays move to
      // a new format before the station that reads only it starts.
      if (read case _Refused(:final why)) {
        note(
          'ERROR: ${event.hex}: it could not be read: $why; '
          'decided relayed-event-unreadable',
        );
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
  // Takes in the deck chief's [entry], saying no agent runs on [trajectory],
  // which is null when the entry can't be read.
  void takeNoAgentRuns(
    ObjectId entry,
    TrajectoryId? trajectory,
    WhyNoAgentRuns why,
  ) {
    if (trajectory == null) {
      note(
        'ERROR: ${entry.hex}: the deck chief\'s entry could not be read, so '
        'the trajectory it names is not closed',
      );
      return;
    }
    decided.takeNoAgentRuns(entry, trajectory, why);
  }

  // Takes [item] in, deciding nothing.
  void take(Subscribed item) {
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
        // A relay's entry before the start entry is never decided.
        if (start == null) break;
        waiting[id] = _readRelayed(id, kind, item.body);
      case Entry(:final id, :final kind) when kind == startKind:
        if (start case final first?) {
          throw LogbookNoRestartChanges(
            'a second start entry ${id.hex}, after ${first.hex}',
          );
        }
        start = id;
      case Entry(:final id, :final kind)
          when kind == TrajectoryStoppedAtUnreadableEntry.kind:
        takeNoAgentRuns(
          id,
          TrajectoryStoppedAtUnreadableEntry.parse(item.body)?.trajectory,
          WhyNoAgentRuns.stoppedAtUnreadableEntry,
        );
      case Entry(:final id, :final kind) when kind == RefusedAtStart.kind:
        takeNoAgentRuns(
          id,
          RefusedAtStart.parse(item.body)?.trajectory,
          WhyNoAgentRuns.refusedAtStart,
        );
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
  }

  final items = StreamIterator(subscribe(kinds));
  Future<bool>? next;
  try {
    while (true) {
      final coming = next ??= items.moveNext();
      // Raced only while a wait is on, so a long backlog adds no listener to
      // [waitOver] for each entry.
      final itemCame =
          waits.isEmpty ||
          await Future.any([
            coming.then((_) => true),
            waitOver.future.then((_) => false),
          ]);
      if (itemCame) {
        if (!await coming) return;
        next = null;
        take(items.current);
      } else {
        waitOver = Completer();
      }
      final from = start;
      if (!caughtUp || from == null) continue;
      keepWaits();
      if (rulesWritten) {
        await decideWaiting(from);
        keepWaits();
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
  } finally {
    for (final timer in waits.values) {
      timer.cancel();
    }
    await items.cancel();
  }
}

/// A relay's entry as read: its one translated event, or why it can't be.
sealed class _EntryReadOrRefused {
  const _EntryReadOrRefused();
}

final class _Read extends _EntryReadOrRefused {
  const _Read(this.translation);
  final RelayedTranslation translation;
}

final class _Refused extends _EntryReadOrRefused {
  const _Refused(this.why);

  /// The refusal's message, which holds none of the sender's text.
  final String why;
}

/// The relay's [entry] of [kind] as read. An entry in a newer format throws
/// [RelayedTranslationNewerThanThisReads]: it may be good, so nothing is
/// decided from it.
_EntryReadOrRefused _readRelayed(ObjectId entry, Kind kind, Uint8List body) =>
    switch (RelayedTranslation.read(entry, kind, body)) {
      null => throw StateError(
        '$kind was subscribed to but is no relayed kind',
      ),
      EntryRead(:final value) => _Read(value),
      EntryRefused(:final refusal) => _Refused(refusal.message),
      EntryFormatNewerThanThisReads(:final format, :final newestThisReads) =>
        throw RelayedTranslationNewerThanThisReads(
          entry: entry,
          format: format,
          newestThisReads: newestThisReads,
        ),
    };

/// Writes [line] to standard error, where the service manager's journal
/// keeps it.
void writeLineToStderr(String line) => stderr.writeln('docking station: $line');
