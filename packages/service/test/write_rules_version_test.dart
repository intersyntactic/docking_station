// What the operator's rules command sends a logbook: each version chained to
// the one before, nothing when the table is unchanged, and again when
// another version got in first.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/is_docking_station_entries.dart'
    show DockingStationEntryKind;
import 'package:is_flight_rules/is_flight_rules.dart' show RulesTable;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:test/test.dart';

/// A table starting every call on [model], with no people and no rows.
RulesTable _table(String model) => RulesTable.fromJson(
  JsonObject.decode(
    jsonEncode({
      'format': 'v6',
      'startingModel': {'account': 'team', 'model': model},
      'people': <String, Object?>{},
      'postShapes': <String, Object?>{},
      'rules': <Object?>[],
      'askWhetherToGoOn': 'That took {rounds} rounds. Shall I go on?',
      'refusalNotices': <Object?>[],
      'noticeLimits': <Object?>[],
      'replyLengths': <Object?>[],
    }),
  ),
);

/// The rules versions in a logbook kept in memory, one chain whose tip a
/// version must name as previous, or name none while there is none.
final class _Versions {
  final entries = <Entry>[];

  /// Each previous a version was sent naming.
  final sentAfter = <ObjectId?>[];

  /// Run once, as the next version is sent, before it is checked.
  void Function()? beforeNextSend;

  Entry add(List<int> body, ObjectId? previous) {
    final kind = DockingStationEntryKind.rulesVersion;
    final bytes = Uint8List.fromList([
      ...utf8.encode('${kind.name}\n${previous?.hex ?? '-'}\n'),
      ...body,
    ]);
    final entry = Entry(
      id: ObjectId.of(bytes),
      kind: kind,
      previous: previous,
      trajectory: null,
      recorded: bytes,
    );
    entries.add(entry);
    return entry;
  }

  /// When set, a subscription ends before caught-up, as one does when the
  /// logbook goes away mid-read.
  bool endsBeforeCaughtUp = false;

  Stream<Subscribed> subscribe(Set<Kind> kinds) => Stream.fromIterable([
    for (final entry in entries)
      if (kinds.contains(entry.kind)) entry,
    if (!endsBeforeCaughtUp) CaughtUp(entries.lastOrNull?.id),
  ]);

  Future<WriteResult> send(
    Kind kind,
    List<int> body, {
    ObjectId? previous,
  }) async {
    sentAfter.add(previous);
    final before = beforeNextSend;
    beforeNextSend = null;
    before?.call();
    // As the logbook does: bytes already in are answered before the tip is
    // checked, since their header names the previous they were sent after.
    final id = ObjectId.of(
      Uint8List.fromList([
        ...utf8.encode('${kind.name}\n${previous?.hex ?? '-'}\n'),
        ...body,
      ]),
    );
    if (entries.any((e) => e.id == id)) return AlreadyRecorded(id);
    final tip = entries.lastOrNull?.id;
    if (previous != tip) return NotTip(tip!);
    final entry = add(body, previous);
    if (loseNextAnswer) {
      loseNextAnswer = false;
      return const Unanswered('the answer was lost');
    }
    return Written(entry.id);
  }

  /// When set, the next version sent gets in but its answer is lost.
  bool loseNextAnswer = false;
}

Future<RulesVersionOutcome> _write(
  _Versions logbook,
  String model, {
  RulesVersionPlacement placement = const AfterNewest(),
}) => writeRulesVersion(
  subscribe: logbook.subscribe,
  send: logbook.send,
  table: _table(model),
  placement: placement,
);

void main() {
  test('the first version starts the chain, and each after names the one '
      'before', () async {
    final logbook = _Versions();
    final first = await _write(logbook, 'a');
    final second = await _write(logbook, 'b');

    expect(
      first,
      isA<RulesVersionWritten>().having((w) => w.previous, 'previous', isNull),
    );
    expect(
      second,
      isA<RulesVersionWritten>().having(
        (w) => w.previous,
        'previous',
        logbook.entries.first.id,
      ),
    );
    expect(logbook.entries, hasLength(2));
    // The body is the table as the table writes itself.
    expect(
      utf8.decode(logbook.entries.last.body),
      jsonEncode(_table('b').toJson()),
    );
  });

  test('writes nothing when the newest version is the same table', () async {
    final logbook = _Versions();
    await _write(logbook, 'a');
    expect(
      await _write(logbook, 'a'),
      isA<RulesVersionUnchanged>().having(
        (u) => u.entry,
        'entry',
        logbook.entries.single.id,
      ),
    );
    expect(logbook.sentAfter, hasLength(1));
  });

  test('a read cut short before caught-up writes nothing and says so, even '
      'when the last version seen is this table', () async {
    final logbook = _Versions();
    await _write(logbook, 'a');
    logbook.endsBeforeCaughtUp = true;

    expect(await _write(logbook, 'a'), isA<RulesVersionNotWritten>());
    expect(await _write(logbook, 'b'), isA<RulesVersionNotWritten>());
    expect(logbook.sentAfter, hasLength(1));
  });

  test('a lost answer is settled by resending after the same version: in '
      'already, or refused once another version came after it, never '
      'written over that version', () async {
    final logbook = _Versions();
    await _write(logbook, 'v1');
    final v1 = logbook.entries.single.id;
    logbook.loseNextAnswer = true;
    expect(
      await _write(logbook, 'loose'),
      isA<RulesVersionMayOrMayNotBeIn>().having(
        (m) => m.previous,
        'previous',
        v1,
      ),
    );

    // It got in, so the resend finds it there and writes nothing new.
    expect(
      await _write(logbook, 'loose', placement: ResendAfter(v1)),
      isA<RulesVersionWritten>(),
    );
    expect(logbook.entries, hasLength(2));

    // A stricter version comes after it; resending the loose one after v1
    // is refused rather than put after the stricter one.
    await _write(logbook, 'strict');
    final strict = logbook.entries.last.id;
    expect(
      await _write(logbook, 'other', placement: ResendAfter(v1)),
      isA<RulesVersionNotWritten>(),
    );
    expect(logbook.entries.last.id, strict);
  });

  test(
    'when another version gets in first, reads again and names it',
    () async {
      final logbook = _Versions();
      logbook.beforeNextSend = () => logbook.add(utf8.encode('{}'), null);
      final outcome = await _write(logbook, 'a');

      expect(logbook.sentAfter, [null, logbook.entries.first.id]);
      expect(
        outcome,
        isA<RulesVersionWritten>().having(
          (w) => w.previous,
          'previous',
          logbook.entries.first.id,
        ),
      );
    },
  );
}
