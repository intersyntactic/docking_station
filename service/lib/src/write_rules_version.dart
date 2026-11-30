/// An operator writing a version of the rules table: one `rules-version`
/// entry, chained to the version before it.
library;

import 'dart:convert';

import 'package:is_docking_station_api/is_docking_station_api.dart'
    show DockingStationEntryKind;
import 'package:is_flight_rules/is_flight_rules.dart' show RulesTable;
import 'package:is_logbook_client/is_logbook_client.dart'
    show
        AlreadyRecorded,
        Entry,
        Kind,
        NotTip,
        ObjectId,
        Subscribed,
        Unanswered,
        WriteFailed,
        WriteRefused,
        WriteResult,
        Written;

import 'read_until_caught_up.dart';

/// How [writeRulesVersion] ended.
sealed class RulesVersionOutcome {
  const RulesVersionOutcome();
}

/// The version is in the logbook, at [entry], after [previous], the version
/// before it, or as the first when [previous] is null.
final class RulesVersionWritten extends RulesVersionOutcome {
  const RulesVersionWritten(this.entry, {required this.previous});

  final ObjectId entry;
  final ObjectId? previous;
}

/// The newest version is this table already, at [entry], so nothing was
/// written: a second copy would be a new version that changes nothing.
final class RulesVersionUnchanged extends RulesVersionOutcome {
  const RulesVersionUnchanged(this.entry);

  final ObjectId entry;
}

/// Nothing was sent, or what was sent is not in: the logbook refused it, or
/// the versions' chain kept moving. [why] says which.
final class RulesVersionNotWritten extends RulesVersionOutcome {
  const RulesVersionNotWritten(this.why);

  final String why;
}

/// The version was sent but no answer said whether it is in. Running the
/// command again reads it back: it is then the newest, and unchanged.
final class RulesVersionMayOrMayNotBeIn extends RulesVersionOutcome {
  const RulesVersionMayOrMayNotBeIn(this.why);

  final String why;
}

/// Writes [table] as the newest rules version.
///
/// It reads the `rules-version` entries from the logbook's start with
/// [subscribe] until caught up, and sends [table], as [RulesTable.toJson]
/// writes it, with [send], naming the newest version as previous, or none
/// for the first. So the versions are one chain, and the logbook refuses
/// two operators' versions after the same one. When another version gets in
/// between the read and the send, the logbook answers [NotTip], and it
/// reads again and tries again, up to [attempts] times.
///
/// The docking station decides nothing until the first version is in; the
/// airlock acts under the newest.
Future<RulesVersionOutcome> writeRulesVersion({
  required Stream<Subscribed> Function(Set<Kind> kinds) subscribe,
  required Future<WriteResult> Function(
    Kind kind,
    List<int> body, {
    ObjectId? previous,
  })
  send,
  required RulesTable table,
  int attempts = 5,
}) async {
  final kind = DockingStationEntryKind.rulesVersion;
  final body = utf8.encode(jsonEncode(table.toJson()));
  for (var attempt = 0; attempt < attempts; attempt++) {
    const ({Entry? newest}) noVersion = (newest: null);
    final read = await foldUntilCaughtUp(
      subscribe({kind}),
      noVersion,
      (_, entry) => (newest: entry),
    );
    if (read == null) {
      return const RulesVersionNotWritten(
        'the logbook\'s subscription ended before it caught up',
      );
    }
    final newest = read.newest;
    if (newest != null && _sameBytes(newest.body, body)) {
      return RulesVersionUnchanged(newest.id);
    }
    final previous = newest?.id;
    switch (await send(kind, body, previous: previous)) {
      case Written(:final entry) || AlreadyRecorded(:final entry):
        return RulesVersionWritten(entry, previous: previous);
      case NotTip():
        continue;
      case WriteRefused(:final why):
        return RulesVersionNotWritten('the logbook refused it: $why');
      case WriteFailed(:final why) || Unanswered(:final why):
        return RulesVersionMayOrMayNotBeIn(why);
    }
  }
  return RulesVersionNotWritten(
    'the versions\' chain moved on $attempts times before this one got in',
  );
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
