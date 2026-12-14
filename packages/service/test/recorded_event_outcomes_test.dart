// What tool/translate_recorded_events.dart reports for each recorded event.
import 'dart:convert';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, ConversationKind, SourceMessageId, UserSaid;
import 'package:is_docking_station_format/is_docking_station_format.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey, RelayedEvent, RelayedEventSource, encodeRelayedEvent;
import 'package:is_shapes/is_shapes.dart' show ActorId;
import 'package:test/test.dart';

import 'package:is_docking_station_service/src/recorded_event_outcomes.dart';

final _ann = ActorId.parse('teams:t/p')!;
final _chat = AddressInExternalSystem.parse('teams:chat')!;
final _source = RelayedEventSource.parse('test')!;
final _startKind = Kind.parse('test-start')!;

Entry _entry(Kind kind, List<int> body) {
  final bytes = Uint8List.fromList([
    ...utf8.encode('${kind.name}\n-\n'),
    ...body,
  ]);
  return Entry(
    id: ObjectId.of(bytes),
    kind: kind,
    previous: null,
    trajectory: null,
    recorded: bytes,
  );
}

Entry _event(Map<String, Object?> what) {
  final (kind, body) = encodeRelayedEvent(
    _source,
    at: DateTime.utc(2026, 12, 8),
    bytes: Uint8List.fromList(utf8.encode(jsonEncode(what))),
  );
  return _entry(kind, body);
}

/// Reads `{"key": <key>}` as said by [_ann] in [_chat] under that key, and
/// anything else as nothing to admit. Its state counts the events whose
/// state it kept.
final class _Translator implements TranslatesRelayedEvents<int> {
  final statesGiven = <int>[];

  @override
  RelayedEventSource get source => _source;

  @override
  int get start => 0;

  @override
  StepTaken<int> step(int state, RelayedEvent event) {
    statesGiven.add(state);
    final what = jsonDecode(utf8.decode(event.bytes)) as Map<String, Object?>;
    if (what case {'unreadable': true}) return const EventUnreadable();
    if (what case {'onVersion': final int version}) {
      return TranslatorBehindRelay.of(readsVersion: 1, eventVersion: version)!;
    }
    if (what case {'key': final String key}) {
      return EventTranslated(
        state + 1,
        MessageSaid(
          addressInExternalSystem: _chat,
          containingAddress: null,
          addressedTo: null,
          replyEndpoint: null,
          conversationKind: ConversationKind.notKnown,
          forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
          byAPerson: WhetherSaidByAPerson.saidByAPerson,
          key: EventKey.parse(key)!,
          node: UserSaid(
            author: _ann,
            source: SourceMessageId.parse('chat|$key')!,
            text: 'hi',
          ),
        ),
      );
    }
    return EventTranslated(state + 1, const NothingToAdmit());
  }
}

Future<List<RecordedEventOutcome>?> _outcomes(
  List<Entry> entries, {
  bool caughtUp = true,
  _Translator? translator,
}) => recordedEventOutcomes(
  subscribe: (kinds) => Stream.fromIterable([
    for (final entry in entries)
      if (kinds.contains(entry.kind)) entry,
    if (caughtUp) CaughtUp(entries.lastOrNull?.id),
  ]),
  translators: [translator ?? _Translator()],
  startKind: _startKind,
);

void main() {
  test(
    'each event, in order, with its key, before or after the start',
    () async {
      final before = _event({'key': 'message:1'});
      final start = _entry(_startKind, utf8.encode('{}'));
      final nothing = _event({'other': true});
      final after = _event({'key': 'message:2'});
      final outcomes = (await _outcomes([before, start, nothing, after]))!;
      expect(
        [for (final o in outcomes) o.line],
        [
          '${before.id.hex} test before-start key "message:1"',
          '${nothing.id.hex} test after-start nothing-to-admit',
          '${after.id.hex} test after-start key "message:2"',
        ],
      );
    },
  );

  test(
    'a body that is not what a relay records is an unreadable envelope',
    () async {
      final broken = _entry(_source.kind, utf8.encode('not a relayed event'));
      final outcomes = (await _outcomes([broken]))!;
      expect(outcomes.single.outcome, isA<UnreadableEnvelopeOutcome>());
    },
  );

  test('a body its translator answers unreadable keeps the state', () async {
    final translator = _Translator();
    final unreadable = _event({'unreadable': true});
    final outcomes = (await _outcomes([
      _event({'key': 'message:1'}),
      unreadable,
      _event({'key': 'message:2'}),
    ], translator: translator))!;
    expect(
      outcomes[1].line,
      '${unreadable.id.hex} test before-start translator-unreadable',
    );
    expect(translator.statesGiven, [0, 1, 1]);
  });

  test('a translator behind its relay stops the run there, as the station '
      'does, and is the verdict', () async {
    final translator = _Translator();
    final start = _entry(_startKind, utf8.encode('{}'));
    final behind = _event({'onVersion': 2});
    final outcomes = (await _outcomes([
      start,
      _event({'key': 'message:1'}),
      behind,
      _event({'key': 'm' * 601}),
    ], translator: translator))!;
    expect(
      outcomes.last.line,
      '${behind.id.hex} test after-start translator-behind reads 1 event 2',
    );
    expect(outcomes, hasLength(2));
    expect(
      verdictOf(outcomes),
      isA<TranslatorBehind>().having(
        (v) => v.outcome.entry,
        'entry',
        behind.id,
      ),
    );
  });

  test(
    'a redelivery keeps the state from before it, as the station does',
    () async {
      final translator = _Translator();
      await _outcomes([
        _event({'key': 'message:1'}),
        _event({'key': 'message:1', 'again': true}),
        _event({'key': 'message:2'}),
      ], translator: translator);
      expect(translator.statesGiven, [0, 1, 1]);
    },
  );

  test('nothing when the subscription ends before it caught up', () async {
    expect(
      await _outcomes([
        _event({'key': 'k'}),
      ], caughtUp: false),
      isNull,
    );
  });

  group('the verdict', () {
    final start = _entry(_startKind, utf8.encode('{}'));

    test(
      'passes only with an event after the start, every key in bound',
      () async {
        final outcomes = await _outcomes([
          start,
          _event({'key': 'message:1'}),
        ]);
        expect(verdictOf(outcomes!), isA<AllWithinTheBound>());
      },
    );

    test(
      'is nothing checked with no start entry, or nothing after it',
      () async {
        final noStart = await _outcomes([
          _event({'key': 'message:1'}),
        ]);
        expect(verdictOf(noStart!), isA<NothingChecked>());
        final nothingAfter = await _outcomes([
          _event({'key': 'message:1'}),
          start,
        ]);
        expect(verdictOf(nothingAfter!), isA<NothingChecked>());
        expect(verdictOf(const []), isA<NothingChecked>());
      },
    );

    test('is nothing checked, naming it, when an expected source has no '
        'event after the start', () {
      final other = RelayedEventSource.parse('other')!;
      final fromTest = RecordedEventOutcome(
        start.id,
        _source,
        true,
        const KeyOutcome('message:1'),
      );
      expect(
        verdictOf([fromTest], expected: {_source, other}),
        isA<NothingChecked>().having((v) => v.missing, 'missing', {other}),
      );
      expect(
        verdictOf([fromTest], expected: {_source}),
        isA<AllWithinTheBound>(),
      );
      expect(
        verdictOf(const [], expected: {other}),
        isA<NothingChecked>().having((v) => v.missing, 'missing', {other}),
      );
    });

    test('names every key outside the bound, before or after the start', () {
      final inBound = RecordedEventOutcome(
        start.id,
        _source,
        true,
        const KeyOutcome('message:1'),
      );
      final long = RecordedEventOutcome(
        start.id,
        _source,
        false,
        KeyOutcome('m' * 601),
      );
      final verdict = verdictOf([inBound, long]);
      expect(
        verdict,
        isA<OutsideTheBound>().having((v) => v.outcomes, 'outcomes', [long]),
      );
    });
  });

  test('the bound takes printable ASCII up to 600, and nothing else', () {
    expect(eventKeyBound.hasMatch('message:1'), isTrue);
    expect(eventKeyBound.hasMatch('a' * 600), isTrue);
    expect(eventKeyBound.hasMatch('a' * 601), isFalse);
    expect(eventKeyBound.hasMatch(''), isFalse);
    expect(eventKeyBound.hasMatch('tab\there'), isFalse);
    expect(eventKeyBound.hasMatch('café'), isFalse);
  });
}
