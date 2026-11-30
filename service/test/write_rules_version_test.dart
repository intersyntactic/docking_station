// What the operator's rules command sends a logbook: each version chained to
// the one before, nothing when the table is unchanged, and again when
// another version got in first.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:docking_station_service/docking_station_service.dart';
import 'package:is_docking_station_api/is_docking_station_api.dart'
    show DockingStationEntryKind;
import 'package:is_flight_rules/is_flight_rules.dart' show RulesTable;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:test/test.dart';

/// A table starting every call on [model], with no people and no rows.
RulesTable _table(String model) => RulesTable.fromJson(
  JsonObject.decode(
    jsonEncode({
      'format': 'v1',
      'startingModel': {'signIn': 'team', 'model': model},
      'people': <String, Object?>{},
      'rules': <Object?>[],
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
    final tip = entries.lastOrNull?.id;
    if (previous != tip) return NotTip(tip!);
    return Written(add(body, previous).id);
  }
}

Future<RulesVersionOutcome> _write(_Versions logbook, String model) =>
    writeRulesVersion(
      subscribe: logbook.subscribe,
      send: logbook.send,
      table: _table(model),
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
