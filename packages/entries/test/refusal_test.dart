// What an entry or a module holds is a stranger's text, and a refusal's
// message ends up in logs. is_lint_rules' refusal lints hold where refusals
// are built and caught; these plant a marker in each place a sender writes
// and find it in no refusal.
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_docking_station_entries/trajectory_followers.dart';
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy;
import 'package:test/test.dart';

import 'decision_wire_test.dart' show event, makeup, said, translatedEvents;

const _sent = 'SENT-TEXT-7f3a';

final _choice = CallSettingsChosen(
  event: DeliveryItem.first(ObjectId.parse('a' * 64)!),
  chooser: ActorId.parse('teams:t/p')!,
  settings: ModelAndAccount(
    account: Account.parse('nick-claude-personal')!,
    model: ModelName.parse('claude-opus-5-5')!,
  ),
  effort: Effort.high,
  how: const ChosenInDialog(),
);

/// The message of what [decode] throws, or the reason a follower gives;
/// null when it reads.
String? _refusal(Object? Function() decode) {
  try {
    return switch (decode()) {
      UnreadableForTrajectoryFollowers(:final why) => why.message,
      _ => null,
    };
  } on FormatException catch (e) {
    return e.message;
  }
}

DecisionReadForTrajectoryFollowers<JsonObject, JsonObject> _follow(
  String kind,
  Object? json, {
  JsonObject Function(JsonObject json)? makeupParser,
  JsonObject Function(JsonObject json)? tableParser,
}) {
  final entry = Uint8List.fromList(
    utf8.encode('$kind\n-\n${json is String ? json : jsonEncode(json)}'),
  );
  return readForTrajectoryFollowers(
    entry,
    logbookId: ObjectId.of(entry),
    trajectoryMakeup: makeupParser ?? (json) => json,
    rulesTable: tableParser ?? (json) => json,
  );
}

void main() {
  test('the choice key list a refusal names is the keys a choice writes', () {
    expect(
      RegExp(r'`(\w+)`')
          .allMatches(DockingStationPart.choiceFields.wanted)
          .map((m) => m[1])
          .toSet(),
      _choice.toJson().keys.toSet(),
    );
  });

  test('no refusal repeats what a sender wrote', () {
    final good = _choice.toJson();
    final settings = good.object('settings');
    final admitted = encodeDecision(
      SaidStartsTrajectory(
        event,
        by: DecidedBy.rules,
        translatedEvent: said,
        mission: const StartsMission(),
        trajectoryMakeup: makeup,
      ),
    );
    final start = JsonObject.decode(utf8.decode(admitted.$2));
    final translated = start.object('translatedEvent');
    Never parserRefuses(JsonObject _) => throw const FormatException(_sent);

    final refusals = <String, String?>{
      'choice format': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({'choiceFormat': _sent}),
        ),
      ),
      'choice key': _refusal(
        () => CallSettingsChosen.fromJson(good.withFields({_sent: 1})),
      ),
      'choice how': _refusal(
        () => CallSettingsChosen.fromJson(good.withFields({'how': _sent})),
      ),
      'choice how object': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'how': {_sent: 1},
          }),
        ),
      ),
      'choice account': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({'account': _sent}),
          }),
        ),
      ),
      'choice model': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({'model': '$_sent with spaces'}),
          }),
        ),
      ),
      'choice settings key': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({_sent: 1}),
          }),
        ),
      ),
      'followed choice': _refusal(
        () => _follow('call-settings-chosen', good.withFields({'how': _sent})),
      ),
      'event case': _refusal(
        () => decodeTranslatedEvent(translated.withFields({'case': _sent})),
      ),
      'said by a person': _refusal(
        () =>
            decodeTranslatedEvent(translated.withFields({'byAPerson': _sent})),
      ),
      'event key': _refusal(
        () => decodeTranslatedEvent(translated.withFields({_sent: 1})),
      ),
      'said node shape': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'node': {'shape': _sent},
          }),
        ),
      ),
      'said node key': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'node': translated.object('node').withFields({_sent: 1}),
          }),
        ),
      ),
      'change shape': _refusal(
        () => decodeTranslatedEvent(
          encodeTranslatedEvent(
            translatedEvents.whereType<MessageChanged>().first,
          ).withFields({
            'change': {'shape': _sent},
          }),
        ),
      ),
      'verdict shape': _refusal(
        () => decodeTranslatedEvent(
          encodeTranslatedEvent(
            translatedEvents.whereType<ShownMessageJudged>().first,
          ).withFields({
            'verdict': {'shape': _sent},
          }),
        ),
      ),
      'event post endpoint': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'postEndpoint': {_sent: 1},
          }),
        ),
      ),
      'not JSON': _refusal(
        () => _follow('event-admitted-to-mission', '{"$_sent"'),
      ),
      'decision format': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start.withFields({'decisionFormat': _sent}),
        ),
      ),
      'decision key': _refusal(
        () =>
            _follow('event-admitted-to-mission', start.withFields({_sent: 1})),
      ),
      'makeup parser': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start,
          makeupParser: parserRefuses,
        ),
      ),
      'post endpoint': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start.withFields({
            'translatedEvent': translated.withFields({'postEndpoint': _sent}),
          }),
        ),
      ),
      'rules table parser': _refusal(
        () => _follow('rules-version', {
          'rows': <Object?>[],
        }, tableParser: parserRefuses),
      ),
    };
    expect(
      refusals.entries.where((r) => r.value == null).map((r) => r.key),
      isEmpty,
      reason: 'each of these must be refused for the test to mean anything',
    );
    expect({
      for (final MapEntry(:key, :value) in refusals.entries)
        if (value!.contains(_sent)) key: value,
    }, isEmpty);
  });
}
