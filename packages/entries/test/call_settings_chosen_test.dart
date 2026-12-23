// A settings choice is read by the flight director through
// readForTrajectoryFollowers and written by the docking station with toJson:
// both sides of one wire.
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/trajectory_followers.dart';
import 'package:is_relayed_event_vocabulary/call_settings.dart';
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, EntryId;
import 'package:test/test.dart';

final _a = 'a' * 64, _b = 'b' * 64, _c = 'c' * 64;

final _choice = CallSettingsChosen(
  event: DeliveryItem.first(ObjectId.parse(_a)!),
  chooser: ActorId.parse('teams:t/p')!,
  settings: ModelAndAccount(
    account: Account.parse('nick-claude-personal')!,
    model: ModelName.parse('claude-opus-5-5')!,
  ),
  effort: Effort.high,
  how: const ChosenInDialog(),
);

Uint8List _entry(Object? json, {String previous = '-'}) => Uint8List.fromList(
  utf8.encode('call-settings-chosen\n$previous\n${jsonEncode(json)}'),
);

DecisionReadForTrajectoryFollowers<JsonObject, JsonObject> _read(
  Uint8List entry,
) => readForTrajectoryFollowers(
  entry,
  // The id the logbook gives an entry is the hash of its bytes.
  logbookId: ObjectId.of(entry),
  trajectoryMakeup: (json) => json,
  rulesTable: (json) => json,
);

void main() {
  test('is written as agreed with the flight director', () {
    expect(_choice.toJson(), {
      'choiceFormat': 2,
      'event': _a,
      'position': 0,
      'chooser': 'teams:t/p',
      'settings': {
        'account': 'nick-claude-personal',
        'model': 'claude-opus-5-5',
        'effort': 'high',
      },
      'how': 'chosenInDialog',
    });
    expect(
      CallSettingsChosen(
        event: _choice.event,
        chooser: _choice.chooser,
        settings: _choice.settings,
        effort: _choice.effort,
        how: AcceptedProposal(ObjectId.parse(_c)!),
      ).toJson()['how'],
      {'accepted': _c},
    );
  });

  test('a follower reads it back whole, named by its whole entry', () {
    for (final how in [
      const ChosenInDialog(),
      const ChosenFromMenuInMessage(),
      AcceptedProposal(ObjectId.parse(_c)!),
    ]) {
      final written = CallSettingsChosen(
        event: _choice.event,
        chooser: _choice.chooser,
        settings: _choice.settings,
        effort: Effort.parse('ultra')!,
        how: how,
      );
      final bytes = _entry(written.toJson());
      if (_read(bytes) case CallSettingsChosenRead(
        :final entry,
        :final choice,
      )) {
        expect(entry.hex, ObjectId.of(bytes).hex);
        expect(choice.toJson(), written.toJson());
        expect(choice.event, written.event);
        expect(choice.chooser, written.chooser);
        expect(choice.settings, written.settings);
        expect(choice.effort, written.effort);
      } else {
        fail('not read as a settings choice: ${_read(bytes)}');
      }
    }
    EntryId? idOf(Uint8List bytes) => switch (_read(bytes)) {
      CallSettingsChosenRead(:final entry) => entry,
      _ => null,
    };
    final first = idOf(_entry(_choice.toJson()));
    final afterAnother = idOf(_entry(_choice.toJson(), previous: _c));
    // Both read, so a difference is the previous's, never a failed read.
    expect(first, isNotNull);
    expect(afterAnother, isNotNull);
    expect(afterAnother, isNot(first));
  });

  test('anything else is unreadable, with its reason', () {
    final good = _choice.toJson();
    final settings = good.object('settings');
    final bad = <Object?, String>{
      good.without(const {'choiceFormat'}):
          '`choiceFormat` is not a format this reads',
      good.withFields({'choiceFormat': 1}):
          '`choiceFormat` is not a format this reads',
      good.withFields({'decisionFormat': 2}): 'not exactly',
      good.withFields({'extra': 1}): 'not exactly',
      good.without(const {'how'}): 'not exactly',
      good.withFields({
        'settings': settings.without(const {'effort'}),
      }): '`settings.effort` is not an effort level',
      good.withFields({
        'settings': settings.withFields({'effort': null}),
      }): '`settings.effort` is not an effort level',
      good.withFields({
        'settings': settings.withFields({'effort': 'High'}),
      }): '`settings.effort` is not an effort level',
      good.withFields({
        'settings': settings.withFields({'temperature': 1}),
      }): '`settings`',
      good.withFields({
        'settings': settings.without(const {'model'}),
      }): '`settings',
      good.withFields({'settings': 'opus'}): '`settings` is not a JSON object',
      good.withFields({'event': 'x'}): '`event` is not an entry hash',
      // The trajectory comes from the event's admission, never the choice.
      good.withFields({'trajectory': _b}): 'not exactly',
      good.withFields({'chooser': 'nick'}): '`chooser` is not an actor',
      good.withFields({'how': 'chosen'}): '`how` is not "chosenInDialog"',
      good.withFields({'how': 'ChosenFromMenuInMessage'}):
          '`how` is not "chosenInDialog"',
      good.withFields({
        'how': {'accepted': 'x'},
      }): '`how.accepted` is not an entry hash',
      good.withFields({
        'how': {'accepted': _c, 'by': 'nick'},
      }): '`how` is not "chosenInDialog"',
      [1]: 'not a JSON object',
    };
    for (final MapEntry(key: json, value: why) in bad.entries) {
      expect(
        _read(_entry(json)),
        isA<UnreadableForTrajectoryFollowers<JsonObject, JsonObject>>().having(
          (u) => u.why.message,
          'why',
          contains(why),
        ),
        reason: '$json',
      );
    }
  });
}
