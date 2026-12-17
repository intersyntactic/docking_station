/// Writes one `call-settings-chosen` and then one `mission-ended` on the
/// docking station's chain, for a rehearsal against a scratch logbook: no
/// live input makes the docking station write either kind yet, so this is
/// how a rehearsal checks the logbook's sender table accepts both where the
/// station would write them. Run by the docking station's own user, never
/// against a logbook in use: it ends a real mission.
///
///   dart run tool/write_mission_ended_and_call_settings_chosen.dart
///     --read-socket=PATH      the logbook's read socket
///     --write-socket=PATH     the logbook's write socket
///     --start-kind=KIND       the kind of the docking station's start entry
///     --account=NAME          the settings choice's model account
///     --model=NAME            the settings choice's model
///
/// It reads the docking station's chain until caught up and takes its last
/// admission. The choice names that admission's event and its sender as the
/// chooser, and follows the chain's tip; the mission end names the same
/// event and the admission's mission, and follows the choice. So the two
/// pairings it checks are a choice after the tip and a mission end after a
/// choice.
///
/// It exits 0 with both entry ids printed; 1 when the chain has no start
/// entry or no admission with a sender yet; 64 for bad arguments; 65 when
/// the logbook refused a write, with its refusal printed, which is what a
/// rehearsal looks for; 75 when a write got no answer.
library;

import 'dart:convert' show jsonEncode, utf8;
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show missionAddress;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_docking_station_service/src/read_until_caught_up.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show Kind, SenderWritableKind;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show DecidedBy;

const _options = {
  'read-socket',
  'write-socket',
  'start-kind',
  'account',
  'model',
};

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
  final settings = ModelAndAccount(
    account:
        Account.parse(given['account']!) ??
        _exit('--account is not an account name', 64),
    model:
        ModelName.parse(given['model']!) ?? _exit('--model is not a model', 64),
  );

  final reader = LogbookReader(given['read-socket']!);
  final writer = LogbookWriter(given['write-socket']!);
  final choiceKind = DockingStationEntryKind.callSettingsChosen;

  final decided = DecidedSoFar();
  const ({ObjectId? start, EventAdmittedToMission? admission}) nothingRead = (
    start: null,
    admission: null,
  );
  final read = await foldUntilCaughtUp(
    reader.subscribe(
      kinds: {...DockingStationEntryKind.decisions, choiceKind, startKind},
    ),
    nothingRead,
    (
      ({ObjectId? start, EventAdmittedToMission? admission}) state,
      Entry entry,
    ) {
      final Entry(:id, :kind, :body) = entry;
      if (kind == startKind) return (start: id, admission: state.admission);
      if (kind == choiceKind) {
        decided.takeChoice(
          id,
          CallSettingsChosen.fromJson(JsonObject.decode(utf8.decode(body))),
        );
        return state;
      }
      final decision =
          decodeDecision(kind, body) ??
          _exit('cannot read the decision ${id.hex}', 65);
      decided.take(id, decision);
      return switch (decision) {
        final EventAdmittedToMission admission => (
          start: state.start,
          admission: admission,
        ),
        EventNotAdmittedToMission() ||
        MissionEnded() ||
        TrajectoryClosed() => state,
      };
    },
  );
  if (read == null) _exit('the subscription ended before it caught up', 65);
  final previous =
      decided.tip ?? read.start ?? _exit('the chain has no start entry', 1);
  final admission =
      read.admission ?? _exit('the chain has no admission yet', 1);
  final chooser =
      admission.from ?? _exit('the last admission names no sender', 1);
  final mission =
      decided.missionOf(
        missionAddress(
          address: admission.addressInExternalSystem,
          containingAddress: admission.containingAddress,
        ),
      ) ??
      _exit('the last admission\'s mission has ended', 1);

  final choice = CallSettingsChosen(
    event: admission.event,
    chooser: chooser,
    settings: settings,
    effort: Effort.high,
    how: const ChosenInDialog(),
  );
  final choiceEntry = await _send(
    writer,
    choiceKind,
    utf8.encode(jsonEncode(choice.toJson())),
    previous,
    'call-settings-chosen',
  );
  final (endKind, endBody) = encodeDecision(
    MissionEnded(admission.event, by: DecidedBy.rules, mission: mission),
  );
  final endEntry = await _send(
    writer,
    endKind,
    endBody,
    choiceEntry,
    'mission-ended',
  );
  stdout.writeln('call-settings-chosen ${choiceEntry.hex}');
  stdout.writeln('mission-ended ${endEntry.hex} for mission ${mission.hex}');
  exit(0);
}

Future<ObjectId> _send(
  LogbookWriter writer,
  SenderWritableKind kind,
  List<int> body,
  ObjectId previous,
  String what,
) async => switch (await writer.write(kind, body, previous: previous)) {
  Written(:final entry) || AlreadyRecorded(:final entry) => entry,
  NotTip() => _exit('$what: the chain moved on; run it again', 65),
  WriteRefused(:final why) => _exit('$what refused: $why', 65),
  WriteFailed(:final why) ||
  Unanswered(:final why) => _exit('$what may or may not be in: $why', 75),
};

Never _exit(String why, int code) {
  stderr.writeln('write_mission_ended_and_call_settings_chosen: $why');
  exit(code);
}
