// What the docking station sends a logbook, and when: against a logbook kept in
// memory the way the logbook service keeps one.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, ConversationKind, SourceMessageId, UserSaid;
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_docking_station_format/is_docking_station_format.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_flight_rules/is_flight_rules.dart' show TrajectoryMakeup;
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart'
    show ProposalCheck;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_format/is_logbook_format.dart'
    show Kind, RefusedKindForUser;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndSignIn, ModelName, ModelSignInName;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey, RelayedEvent, RelayedEventSource, encodeRelayedEvent;
import 'package:is_shapes/is_shapes.dart' show ActorId, DecidedBy, TrajectoryId;
import 'package:test/test.dart';

final ann = ActorId.parse('teams:t/p')!;
final chat = AddressInExternalSystem.parse('teams:chat')!;

/// The event a decision was decided at; every decision these tests send has
/// one.
extension on AdmissionDecision {
  ObjectId get event => switch (this) {
    DecidedAtEvent(:final event) => event,
    _ => throw StateError('$this was decided at no event'),
  };
}

/// The start entry's kind in these tests. The real one is the service's to
/// name, so the runner is given it.
const _startKind = 'test-start';

/// A logbook in memory: entries in order, a subscription that sends the
/// backlog, then caught-up, then each new entry, and one chain of decisions
/// whose tip a sent decision must name as previous, as the logbook service
/// checks. It starts with a rules version, unless [rulesWritten] is false,
/// and its start entry, unless [started] is false.
final class _Logbook {
  _Logbook({bool started = true, bool rulesWritten = true}) {
    if (rulesWritten) writeRules();
    if (started) start();
  }

  final _entries = <Entry>[];
  final _subscribers = <(Set<Kind>, StreamController<Subscribed>)>[];
  ObjectId? _tip;

  /// Each decision sent, refused or not, with the previous it named.
  final sent = <(ObjectId?, AdmissionDecision)>[];

  /// Each settings choice sent, refused or not, with the previous it named.
  final sentChoices = <(ObjectId?, CallSettingsChosen)>[];

  /// The settings choices recorded, in order, each with its id.
  List<(ObjectId, CallSettingsChosen)> get choices => [
    for (final entry in _entries)
      if (entry.kind == DockingStationEntryKind.callSettingsChosen)
        (
          entry.id,
          CallSettingsChosen.fromJson(
            JsonObject.decode(utf8.decode(entry.body)),
          ),
        ),
  ];

  /// The id of every entry the docking station chains, start entry first,
  /// in the order recorded.
  List<ObjectId> get chained => [
    for (final entry in _entries)
      if (entry.kind.name == _startKind ||
          entry.kind == DockingStationEntryKind.callSettingsChosen ||
          decodeDecision(entry.kind, entry.body) != null)
        entry.id,
  ];

  /// Run once, as the next decision is sent, before it is checked.
  void Function()? beforeNextSend;

  /// What every decision sent is answered with instead, when set.
  WriteResult? answer;

  /// When set, the next decision sent is recorded first, byte for byte, as
  /// if another docking station had sent the same decision just before.
  bool sameBytesFirst = false;

  /// The decisions recorded, in order.
  List<AdmissionDecision> get decisions => [
    for (final entry in _entries) ?decodeDecision(entry.kind, entry.body),
  ];

  /// The first start entry's id.
  ObjectId get startEntry =>
      _entries.firstWhere((e) => e.kind.name == _startKind).id;

  /// The ids of the decisions recorded, in order.
  List<ObjectId> get decisionEntries => [
    for (final entry in _entries)
      if (decodeDecision(entry.kind, entry.body) != null) entry.id,
  ];

  Entry add(String kind, ObjectId? previous, List<int> body) {
    final header = utf8.encode('$kind\n${previous?.hex ?? '-'}\n');
    final bytes = Uint8List.fromList([...header, ...body]);
    // Named by the sha256 of its text, as the logbook names it. A kind made
    // from its name, never one of the docking station's own, so the docking
    // station has to compare kinds by value.
    final entry = Entry(
      id: ObjectId.of(bytes),
      kind: Kind.parse(kind)!,
      previous: previous,
      trajectory: null,
      recorded: bytes,
    );
    _entries.add(entry);
    for (final (kinds, subscriber) in _subscribers) {
      if (kinds.contains(entry.kind)) subscriber.add(entry);
    }
    return entry;
  }

  /// An event from [source], whose bytes are [what] as JSON, recorded as
  /// its relay records it.
  Entry recordEvent(Map<String, Object?> what, {String source = 'test'}) {
    final (kind, body) = encodeRelayedEvent(
      RelayedEventSource.parse(source)!,
      at: DateTime.utc(2026, 11, 16),
      bytes: Uint8List.fromList(utf8.encode(jsonEncode(what))),
    );
    return add(kind.name, null, body);
  }

  /// The start entry, as setup writes it: with no previous, and the first
  /// thing a decision names as previous.
  Entry start() {
    final entry = add(_startKind, null, utf8.encode('{}'));
    _tip ??= entry.id;
    return entry;
  }

  /// A rules version, as the operator's command writes one. Its body is
  /// never read by the docking station, so any object stands in for a
  /// table.
  Entry writeRules() =>
      add(DockingStationEntryKind.rulesVersion.name, null, utf8.encode('{}'));

  /// [decision], sent by another docking station, naming the tip.
  void decideElsewhere(AdmissionDecision decision) {
    final (kind, body) = encodeDecision(decision);
    _tip = add(kind.name, _tip, body).id;
  }

  /// [choice], sent by another docking station, naming the tip.
  void chooseElsewhere(CallSettingsChosen choice) {
    _tip = add(
      DockingStationEntryKind.callSettingsChosen.name,
      _tip,
      utf8.encode(jsonEncode(choice.toJson())),
    ).id;
  }

  /// [body] as a settings choice, naming the tip.
  void chooseElsewhereRaw(String body) {
    _tip = add(
      DockingStationEntryKind.callSettingsChosen.name,
      _tip,
      utf8.encode(body),
    ).id;
  }

  Stream<Subscribed> subscribe(Set<Kind> kinds) {
    final subscriber = StreamController<Subscribed>();
    for (final entry in _entries) {
      if (kinds.contains(entry.kind)) subscriber.add(entry);
    }
    subscriber.add(CaughtUp(_entries.lastOrNull?.id));
    _subscribers.add((kinds, subscriber));
    return subscriber.stream;
  }

  Future<WriteResult> send(
    Kind kind,
    List<int> body, {
    ObjectId? previous,
  }) async {
    if (kind == DockingStationEntryKind.callSettingsChosen) {
      sentChoices.add((
        previous,
        CallSettingsChosen.fromJson(JsonObject.decode(utf8.decode(body))),
      ));
    } else {
      sent.add((previous, decodeDecision(kind, Uint8List.fromList(body))!));
    }
    final before = beforeNextSend;
    beforeNextSend = null;
    before?.call();
    if (sameBytesFirst) {
      sameBytesFirst = false;
      _tip = add(kind.name, previous, body).id;
    }
    if (answer case final answer?) return answer;
    // As the logbook does: bytes already in are answered before the tip is
    // checked, since their header names the previous they were sent after.
    final id = ObjectId.of(
      Uint8List.fromList([
        ...utf8.encode('${kind.name}\n${previous?.hex ?? '-'}\n'),
        ...body,
      ]),
    );
    if (_entries.any((entry) => entry.id == id)) return AlreadyRecorded(id);
    if (previous != _tip) return NotTip(_tip!);
    _tip = add(kind.name, previous, body).id;
    return Written(_tip!);
  }

  Future<void> close() async {
    for (final (_, subscriber) in _subscribers) {
      await subscriber.close();
    }
  }
}

/// Reads an event's bytes, `{"said": <text>, "key": <key>}`, as [ann]
/// saying it in [chat], and `{"chose": <model>, "key": <key>}` as [ann]
/// choosing [_settings] with that model in [chat]; anything else as nothing
/// to admit. `{"unreadable": true}` it answers unreadable, and
/// `{"onVersion": <n>}` behind the relay, reading version 1. Keeps which
/// events it was given, in order, and the state it was given with each.
final class _Translator implements TranslatesRelayedEvents<int> {
  final given = <ObjectId>[];
  final statesGiven = <int>[];

  @override
  RelayedEventSource get source => RelayedEventSource.parse('test')!;

  @override
  int get start => 0;

  @override
  StepTaken<int> step(int state, RelayedEvent event) {
    given.add(event.entry);
    statesGiven.add(state);
    final what = jsonDecode(utf8.decode(event.bytes)) as Map<String, Object?>;
    if (what case {'unreadable': true}) return const EventUnreadable();
    if (what case {'onVersion': final int version}) {
      return TranslatorBehindRelay.of(readsVersion: 1, eventVersion: version)!;
    }
    if (what case {'chose': final String model, 'key': final String key}) {
      return EventTranslated(state + 1, _chose(model, key));
    }
    if (what case {'said': final String text, 'key': final String key}) {
      return EventTranslated(
        state + 1,
        MessageSaid(
          addressInExternalSystem: chat,
          containingAddress: null,
          addressedTo: null,
          replyEndpoint: null,
          conversationKind: ConversationKind.notKnown,
          forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
          byAPerson: WhetherSaidByAPerson.saidByAPerson,
          key: EventKey.parse(key)!,
          node: UserSaid(
            author: ann,
            source: SourceMessageId.parse('chat|$key')!,
            text: text,
          ),
        ),
      );
    }
    return EventTranslated(state + 1, const NothingToAdmit());
  }
}

/// Keeps the latest text of each message, from events
/// `{"message": <id>, "text": <text>, "key": <key>}`, each said by [ann] in
/// [chat]; anything else is nothing to admit. Keeps each state it was given,
/// in order.
final class _LatestTextPerMessage
    implements TranslatesRelayedEvents<Map<String, String>> {
  final given = <Map<String, String>>[];

  @override
  RelayedEventSource get source => RelayedEventSource.parse('test')!;

  @override
  Map<String, String> get start => const {};

  @override
  StepTaken<Map<String, String>> step(
    Map<String, String> state,
    RelayedEvent event,
  ) {
    given.add(state);
    if (jsonDecode(utf8.decode(event.bytes)) case {
      'message': final String message,
      'text': final String text,
      'key': final String key,
    }) {
      return EventTranslated(
        Map.unmodifiable({...state, message: text}),
        MessageSaid(
          addressInExternalSystem: chat,
          containingAddress: null,
          addressedTo: null,
          replyEndpoint: null,
          conversationKind: ConversationKind.notKnown,
          forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
          byAPerson: WhetherSaidByAPerson.saidByAPerson,
          key: EventKey.parse(key)!,
          node: UserSaid(
            author: ann,
            source: SourceMessageId.parse('chat|$key')!,
            text: text,
          ),
        ),
      );
    }
    return EventTranslated(state, const NothingToAdmit());
  }
}

/// A makeup with no network of its own, no programs and no tools.
final _makeup = TrajectoryMakeup.fromJson(
  JsonObject.of({
    'programsNetwork': 'noNetworkOfTheirOwn',
    'programsItMayRun': <String>[],
    'programsItNeeds': <String>[],
    'givenTools': <Object?>[],
  }),
  check: ProposalCheck.none,
);

final class _TakesIn implements DecidesWhichAddressStartsAMission {
  const _TakesIn();

  @override
  TrajectoryMakeup takeIn(AdmissibleEvent first) => _makeup;
}

final class _EverySaid implements TurnRule {
  const _EverySaid();

  @override
  bool startsTurn(MessageSaid said, WhereSaidGoes where) => true;
}

Future<void> _run(
  _Logbook logbook,
  _Translator translator, {
  List<String>? notes,
}) => runDockingStation(
  subscribe: logbook.subscribe,
  send: logbook.send,
  startKind: Kind.parse(_startKind)!,
  translators: [translator],
  missions: const _TakesIn(),
  turns: const _EverySaid(),
  note: (notes ?? <String>[]).add,
);

/// Runs the docking station on [logbook] until it has done all it can, then
/// ends the logbook and waits for it to finish.
Future<void> _runToEnd(_Logbook logbook, _Translator translator) async {
  final running = _run(logbook, translator);
  await pumpEventQueue();
  await logbook.close();
  await running;
}

final _signIn = ModelSignInName.parse('cam-chatgpt')!;

/// [ann] choosing [model] under [_signIn] at high effort in a dialog, on a
/// reply in [chat].
PersonChoseCallSettings _chose(String model, String key) =>
    PersonChoseCallSettings(
      addressInExternalSystem: chat,
      containingAddress: null,
      addressedTo: null,
      replyEndpoint: null,
      from: ann,
      key: EventKey.parse(key)!,
      on: SourceMessageId.parse('chat|reply')!,
      settings: ModelAndSignIn(signIn: _signIn, model: ModelName.parse(model)!),
      effort: Effort.high,
      how: const ChosenInDialog(),
    );

/// The entry [_chose] owes once admitted at [event].
CallSettingsChosen _choiceAt(ObjectId event, String model) =>
    CallSettingsChosen(
      event: event,
      chooser: ann,
      settings: ModelAndSignIn(signIn: _signIn, model: ModelName.parse(model)!),
      effort: Effort.high,
      how: const ChosenInDialog(),
    );

SaidStartsTrajectory _startsChat(ObjectId event, String key) =>
    SaidStartsTrajectory(
      event,
      by: DecidedBy.rules,
      translatedEvent: MessageSaid(
        addressInExternalSystem: chat,
        containingAddress: null,
        addressedTo: null,
        replyEndpoint: null,
        conversationKind: ConversationKind.notKnown,
        forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
        byAPerson: WhetherSaidByAPerson.saidByAPerson,
        key: EventKey.parse(key)!,
        node: UserSaid(
          author: ann,
          source: SourceMessageId.parse('chat|$key')!,
          text: 'hi',
        ),
      ),
      mission: const StartsMission(),
      trajectoryMakeup: _makeup.toJson(),
    );

void main() {
  test('once caught up, decides each waiting event, each naming the '
      'one before', () async {
    final logbook = _Logbook();
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    final b = logbook.recordEvent({'said': 'again', 'key': 'b'});
    await _runToEnd(logbook, _Translator());

    final [(firstPrevious, first), (secondPrevious, second)] = logbook.sent;
    final [firstEntry, _] = logbook.decisionEntries;
    expect(firstPrevious, logbook.startEntry);
    expect(first.event, a.id);
    expect(first.by, DecidedBy.rules);
    expect(
      first,
      isA<SaidStartsTrajectory>().having(
        (s) => s.mission,
        'mission',
        isA<StartsMission>(),
      ),
    );
    expect(secondPrevious, firstEntry);
    expect(second.event, b.id);
    expect(
      second,
      isA<SaidOnTrajectory>().having(
        (s) => s.trajectory.hex,
        'trajectory',
        firstEntry.hex,
      ),
    );
  });

  test('decides nothing until a rules version is in, then decides each '
      'waiting event', () async {
    final logbook = _Logbook(rulesWritten: false);
    final notes = <String>[];
    final running = _run(logbook, _Translator(), notes: notes);
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    await pumpEventQueue();
    expect(logbook.sent, isEmpty);
    // Said once, however many events wait.
    expect(notes, [
      'caught up, but no rules-version entry is in the logbook: '
          'deciding nothing until one is written',
    ]);

    final rules = logbook.writeRules();
    await pumpEventQueue();
    await logbook.close();
    await running;
    expect(logbook.decisions.map((d) => d.event), [a.id]);
    expect(notes.last, 'rules version ${rules.id.hex} read');
  });

  test('takes the decisions in the logbook, and decides only what is left, '
      'translating every event', () async {
    final logbook = _Logbook();
    final translator = _Translator();
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    logbook.decideElsewhere(_startsChat(a.id, 'a'));
    final b = logbook.recordEvent({'said': 'again', 'key': 'b'});
    await _runToEnd(logbook, translator);

    final aDecision = logbook.decisionEntries.first;
    final [(previous, decision)] = logbook.sent;
    expect(translator.given, [a.id, b.id]);
    expect(previous, aDecision);
    expect(decision.event, b.id);
    expect(
      decision,
      isA<SaidOnTrajectory>().having(
        (s) => s.trajectory.hex,
        'trajectory',
        aDecision.hex,
      ),
    );
  });

  test('decides an event that comes after catching up, as it comes', () async {
    final logbook = _Logbook();
    final running = _run(logbook, _Translator());
    await pumpEventQueue();
    expect(logbook.sent, isEmpty);

    final c = logbook.recordEvent({'said': 'late', 'key': 'c'});
    await pumpEventQueue();
    await logbook.close();
    await running;

    final [(_, decision)] = logbook.sent;
    expect(decision.event, c.id);
    expect(logbook.decisions.map((d) => d.event), [c.id]);
  });

  test('when another docking station decided first, takes its decision and '
      'sends nothing more', () async {
    final logbook = _Logbook();
    final a0 = logbook.recordEvent({'said': 'hello', 'key': 'a0'});
    logbook.decideElsewhere(_startsChat(a0.id, 'a0'));
    final a = logbook.recordEvent({'said': 'again', 'key': 'a'});
    logbook.beforeNextSend = () => logbook.decideElsewhere(
      SaidStartsNoTurn(
        a.id,
        by: DecidedBy.rules,
        addressInExternalSystem: chat,
        key: EventKey.parse('a')!,
      ),
    );
    await _runToEnd(logbook, _Translator());

    expect(logbook.sent, hasLength(1));
    expect(logbook.decisions.map((d) => d.event), [a0.id, a.id]);
    expect(logbook.decisions.last, isA<SaidStartsNoTurn>());
  });

  for (final (what, answer, stops) in [
    (
      'a refusal',
      WriteResult.refused(
        RefusedKindForUser.forUid(
          DockingStationEntryKind.eventAdmittedToMission,
          1001,
        )!,
      ),
      isA<LogbookNoRestartChanges>(),
    ),
    // The decision may be in: started again, it reads back whatever got in.
    ('a failed add', const WriteFailed('disk full'), isA<StateError>()),
    (
      'no answer',
      const Unanswered('closed before answering'),
      isA<StateError>(),
    ),
  ]) {
    test('$what, rather than not-tip, stops it', () async {
      final logbook = _Logbook();
      final a0 = logbook.recordEvent({'said': 'hello', 'key': 'a0'});
      logbook.decideElsewhere(_startsChat(a0.id, 'a0'));
      logbook.recordEvent({'said': 'again', 'key': 'a'});
      logbook.answer = answer;

      await expectLater(_run(logbook, _Translator()), throwsA(stops));
      expect(logbook.decisions, hasLength(1));
      await logbook.close();
    });
  }

  test('a decision it cannot read stops it', () async {
    final logbook = _Logbook();
    logbook.add(
      'event-admitted-to-mission',
      null,
      utf8.encode('{"not": "a decision"}'),
    );

    await expectLater(
      _run(logbook, _Translator()),
      throwsA(isA<LogbookNoRestartChanges>()),
    );
    await logbook.close();
  });

  test('an event from a source no translator takes is never received, so '
      'never decided', () async {
    final logbook = _Logbook();
    logbook.recordEvent({'said': 'hi', 'key': 'x'}, source: 'elsewhere');
    final translator = _Translator();
    await _runToEnd(logbook, translator);

    expect(logbook.sent, isEmpty);
    expect(translator.given, isEmpty);
  });

  test('an event whose body names its own source is not admitted, '
      'untranslated', () async {
    final logbook = _Logbook();
    final x = logbook.add(
      'test-event',
      null,
      utf8.encode(
        jsonEncode({
          'at': '2026-11-16T00:00:00Z',
          'source': 'test',
          'bytes': base64Encode(utf8.encode('{"said":"hi","key":"x"}')),
        }),
      ),
    );
    final translator = _Translator();
    final notes = <String>[];
    final running = _run(logbook, translator, notes: notes);
    await pumpEventQueue();
    await logbook.close();
    await running;

    final [(_, decision)] = logbook.sent;
    expect(decision, isA<RelayedEventUnreadable>());
    expect(decision.event, x.id);
    expect(translator.given, isEmpty);
    expect(notes.where((n) => n.startsWith('ERROR')), [
      'ERROR: ${x.id.hex}: the relayed event of kind test-event could not be '
          'read; decided relayed-event-unreadable',
    ]);
  });

  test('an event its translator answers unreadable is decided unreadable, '
      'once, with an error line, and keeps the state', () async {
    final logbook = _Logbook();
    final translator = _Translator();
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    final x = logbook.recordEvent({'unreadable': true});
    logbook.recordEvent({'said': 'again', 'key': 'b'});
    final notes = <String>[];
    final running = _run(logbook, translator, notes: notes);
    await pumpEventQueue();
    await logbook.close();
    await running;

    final decisions = [for (final (_, d) in logbook.sent) d];
    expect(decisions.map((d) => d.event), [a.id, x.id, isNot(x.id)]);
    expect(decisions[1], isA<RelayedEventUnreadable>());
    expect(translator.statesGiven, [0, 1, 1]);
    expect(notes.where((n) => n.startsWith('ERROR')), [
      'ERROR: ${x.id.hex}: the test translator answered unreadable; '
          'decided relayed-event-unreadable',
    ]);
  });

  test('an event on a newer wire than its translator reads stops it there, '
      'deciding nothing, and keeps no state for it', () async {
    final logbook = _Logbook();
    final translator = _Translator();
    logbook.recordEvent({'said': 'hello', 'key': 'a'});
    final behind = logbook.recordEvent({'onVersion': 2});
    logbook.recordEvent({'said': 'again', 'key': 'b'});

    await expectLater(
      _run(logbook, translator),
      throwsA(
        isA<TranslatorBehindRelayStop>()
            .having((e) => e.event, 'event', behind.id)
            .having((e) => e.readsVersion, 'readsVersion', 1)
            .having((e) => e.eventVersion, 'eventVersion', 2),
      ),
    );
    expect(logbook.sent, isEmpty);
    expect(translator.given, hasLength(2));
  });

  test('an event before the start entry is read but never decided, and the '
      'first decision names the start entry', () async {
    final logbook = _Logbook(started: false);
    final translator = _Translator();
    final before = logbook.recordEvent({'said': 'test', 'key': 'a'});
    final start = logbook.start();
    final after = logbook.recordEvent({'said': 'real', 'key': 'b'});
    await _runToEnd(logbook, translator);

    expect(translator.given, [before.id, after.id]);
    final [(previous, decision)] = logbook.sent;
    expect(previous, start.id);
    expect(decision.event, after.id);
  });

  test('with no start entry, decides nothing until one comes', () async {
    final logbook = _Logbook(started: false);
    logbook.recordEvent({'said': 'test', 'key': 'a'});
    final running = _run(logbook, _Translator());
    await pumpEventQueue();
    expect(logbook.sent, isEmpty);

    final start = logbook.start();
    final after = logbook.recordEvent({'said': 'real', 'key': 'b'});
    await pumpEventQueue();
    await logbook.close();
    await running;

    final [(previous, decision)] = logbook.sent;
    expect(previous, start.id);
    expect(decision.event, after.id);
  });

  test('when two docking stations make the first decision at once, the '
      'second takes the first one\'s', () async {
    final logbook = _Logbook();
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    logbook.beforeNextSend = () =>
        logbook.decideElsewhere(_startsChat(a.id, 'a'));
    await _runToEnd(logbook, _Translator());

    // Its own first decision named the start entry, as the other's did,
    // so the logbook refused it rather than starting a second chain.
    expect(logbook.sent, hasLength(1));
    expect(logbook.decisions.map((d) => d.event), [a.id]);
  });

  test('a decision whose exact bytes are already in is taken as written, '
      'and the next names it', () async {
    final logbook = _Logbook();
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    logbook.sameBytesFirst = true;
    final running = _run(logbook, _Translator());
    await pumpEventQueue();
    final b = logbook.recordEvent({'said': 'again', 'key': 'b'});
    await pumpEventQueue();
    await logbook.close();
    await running;

    // Recorded once, not twice, and the docking station went on.
    expect(logbook.decisions.map((d) => d.event), [a.id, b.id]);
    final [_, (previous, _)] = logbook.sent;
    expect(previous, logbook.decisionEntries.first);
  });

  test('a second start entry stops it', () async {
    final logbook = _Logbook();
    logbook.start();

    await expectLater(
      _run(logbook, _Translator()),
      throwsA(isA<LogbookNoRestartChanges>()),
    );
    await logbook.close();
  });

  test('a decision before the start entry stops it', () async {
    final logbook = _Logbook(started: false);
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    logbook.decideElsewhere(_startsChat(a.id, 'a'));
    logbook.start();

    await expectLater(
      _run(logbook, _Translator()),
      throwsA(isA<LogbookNoRestartChanges>()),
    );
    await logbook.close();
  });

  test('the start entry\'s kind is no event\'s, decision\'s, rules '
      'version\'s or settings choice\'s', () async {
    for (final kind in [
      'test-event',
      'teams-event',
      'event-admitted-to-mission',
      'event-not-admitted-to-mission',
      'mission-ended',
      'rules-version',
      'call-settings-chosen',
    ]) {
      final logbook = _Logbook();
      await expectLater(
        runDockingStation(
          subscribe: logbook.subscribe,
          send: logbook.send,
          startKind: Kind.parse(kind)!,
          translators: [_Translator()],
          missions: const _TakesIn(),
          turns: const _EverySaid(),
        ),
        throwsA(isA<ArgumentError>()),
        reason: kind,
      );
    }
  });

  group('an operator closing a trajectory', () {
    final nick = OperatorName.parse('nick')!;

    Future<OperatorCloseOutcome> close(
      _Logbook logbook,
      TrajectoryId trajectory,
    ) => closeTrajectoryByOperator(
      subscribe: logbook.subscribe,
      send: logbook.send,
      startKind: Kind.parse(_startKind)!,
      trajectory: trajectory,
      operator: nick,
      reason: 'clearing test trajectories',
    );

    test('closes it while the docking station runs, which reads the close '
        'back and starts a new trajectory at its address', () async {
      final logbook = _Logbook();
      final running = _run(logbook, _Translator());
      logbook.recordEvent({'said': 'hello', 'key': 'a'});
      await pumpEventQueue();
      final started = TrajectoryId.parse(logbook.decisionEntries.single.hex)!;

      final outcome = await close(logbook, started);
      expect(
        outcome,
        isA<OperatorClosedTrajectory>()
            .having((c) => c.decision.trajectory, 'trajectory', started)
            .having((c) => c.decision.mission.hex, 'mission', started.hex),
      );
      final (previous, _) = logbook.sent.last;
      expect(previous, logbook.decisionEntries.first);

      logbook.recordEvent({'said': 'again', 'key': 'b'});
      await pumpEventQueue();
      await logbook.close();
      await running;

      expect(
        logbook.decisions.last,
        isA<SaidStartsTrajectory>().having(
          (s) => s.mission,
          'in the same mission',
          isA<InMission>().having((m) => m.mission.hex, 'mission', started.hex),
        ),
      );
    });

    test('reads the chain again when the docking station decided between '
        'its read and its send', () async {
      final logbook = _Logbook();
      final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
      logbook.decideElsewhere(_startsChat(a.id, 'a'));
      final started = TrajectoryId.parse(logbook.decisionEntries.single.hex)!;
      final b = logbook.recordEvent({'said': 'again', 'key': 'b'});
      logbook.beforeNextSend = () => logbook.decideElsewhere(
        SaidStartsNoTurn(
          b.id,
          by: DecidedBy.rules,
          addressInExternalSystem: chat,
          key: EventKey.parse('b')!,
        ),
      );

      expect(await close(logbook, started), isA<OperatorClosedTrajectory>());
      final [(firstTry, _), (secondTry, _)] = logbook.sent;
      expect(firstTry, logbook.decisionEntries[0]);
      expect(secondTry, logbook.decisionEntries[1]);
      expect(logbook.decisions.last, isA<TrajectoryClosedByOperator>());
    });

    test('names a settings choice as previous when one is the tip', () async {
      final logbook = _Logbook();
      final said = logbook.recordEvent({'said': 'hi', 'key': 'a'});
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      logbook.decideElsewhere(_startsChat(said.id, 'a'));
      final started = TrajectoryId.parse(logbook.decisionEntries.first.hex)!;
      logbook
        ..decideElsewhere(
          EventAboutEarlierMessageOnTrajectory(
            chose.id,
            by: DecidedBy.rules,
            translatedEvent: _chose('gpt-6.2-sol', 'b'),
            trajectory: started,
          ),
        )
        ..chooseElsewhere(_choiceAt(chose.id, 'gpt-6.2-sol'));

      expect(await close(logbook, started), isA<OperatorClosedTrajectory>());
      final [(previous, _)] = logbook.sent;
      expect(previous, logbook.choices.single.$1);
      expect(logbook.decisions.last, isA<TrajectoryClosedByOperator>());
    });

    test('sends nothing after a settings choice it cannot read', () async {
      final logbook = _Logbook();
      final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
      logbook.decideElsewhere(_startsChat(a.id, 'a'));
      final started = TrajectoryId.parse(logbook.decisionEntries.single.hex)!;
      logbook.chooseElsewhereRaw('{"not": "a choice"}');

      expect(
        await close(logbook, started),
        isA<OperatorCloseNotSent>().having(
          (n) => n.why,
          'why',
          startsWith('cannot read the settings choice'),
        ),
      );
      expect(logbook.sent, isEmpty);
    });

    test('closes nothing that is not open', () async {
      final logbook = _Logbook();
      final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
      logbook.decideElsewhere(_startsChat(a.id, 'a'));
      final started = TrajectoryId.parse(logbook.decisionEntries.single.hex)!;

      expect(await close(logbook, started), isA<OperatorClosedTrajectory>());
      expect(await close(logbook, started), isA<NoOpenTrajectory>());
      expect(
        await close(logbook, TrajectoryId.parse('e' * 64)!),
        isA<NoOpenTrajectory>(),
      );
      expect(
        await close(_Logbook(started: false), started),
        isA<NoStartEntry>(),
      );
      expect(logbook.sent, hasLength(1));
    });

    test('says a close may or may not be in when the logbook does not '
        'answer', () async {
      final logbook = _Logbook()..answer = const Unanswered('timed out');
      final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
      logbook.decideElsewhere(_startsChat(a.id, 'a'));
      final started = TrajectoryId.parse(logbook.decisionEntries.single.hex)!;

      expect(
        await close(logbook, started),
        isA<OperatorCloseMayOrMayNotBeIn>(),
      );
    });
  });

  test('a redelivered event leaves its translator\'s state as it was, so a '
      'change between is kept', () async {
    final logbook = _Logbook();
    final translator = _LatestTextPerMessage();
    logbook
      ..recordEvent({'message': 'm', 'text': 'hello', 'key': 'said'})
      ..recordEvent({'message': 'm', 'text': 'goodbye', 'key': 'edited'})
      ..recordEvent({'message': 'm', 'text': 'hello', 'key': 'said'})
      ..recordEvent({'look': true});
    final running = runDockingStation(
      subscribe: logbook.subscribe,
      send: logbook.send,
      startKind: Kind.parse(_startKind)!,
      translators: [translator],
      missions: const _TakesIn(),
      turns: const _EverySaid(),
    );
    await pumpEventQueue();
    await logbook.close();
    await running;

    expect(translator.given.last, {'m': 'goodbye'});
  });

  group('a settings choice', () {
    test('is admitted onto the trajectory open at its address, then its '
        'entry is written after the admission, before the next event is '
        'decided', () async {
      final logbook = _Logbook();
      logbook.recordEvent({'said': 'hello', 'key': 'a'});
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      final later = logbook.recordEvent({'said': 'again', 'key': 'c'});
      await _runToEnd(logbook, _Translator());

      final [started, admitted, after] = logbook.decisions;
      final [_, startedEntry, admittedEntry, choiceEntry, afterEntry] =
          logbook.chained;
      expect(
        admitted,
        isA<EventAboutEarlierMessageOnTrajectory>()
            .having((a) => a.event, 'event', chose.id)
            .having(
              (a) => a.trajectory.hex,
              'trajectory',
              logbook.decisionEntries.first.hex,
            )
            .having(
              (a) => a.translatedEvent,
              'translatedEvent',
              isA<PersonChoseCallSettings>(),
            ),
      );
      expect(started, isA<SaidStartsTrajectory>());
      expect(
        after,
        isA<SaidOnTrajectory>().having((s) => s.event, 'event', later.id),
      );

      final [(choiceId, choice)] = logbook.choices;
      expect(choiceId, choiceEntry);
      expect(choice.toJson(), _choiceAt(chose.id, 'gpt-6.2-sol').toJson());
      // The choice names the admission as previous, and the next decision
      // names the choice.
      final [(choicePrevious, _)] = logbook.sentChoices;
      expect(choicePrevious, admittedEntry);
      expect(logbook.sent.last.$1, choiceEntry);
      expect(startedEntry, logbook.decisionEntries.first);
      expect(afterEntry, logbook.decisionEntries.last);
    });

    test('with no trajectory open at its address is not admitted, and owes '
        'no entry', () async {
      final logbook = _Logbook();
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      await _runToEnd(logbook, _Translator());

      expect(logbook.decisions, [
        isA<SettingsChoiceHasNoTrajectory>().having(
          (s) => s.event,
          'event',
          chose.id,
        ),
      ]);
      expect(logbook.sentChoices, isEmpty);
    });

    test('admitted, with no entry yet, is written when it starts again, '
        'after the admission', () async {
      final logbook = _Logbook();
      final said = logbook.recordEvent({'said': 'hi', 'key': 'a'});
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      logbook.decideElsewhere(_startsChat(said.id, 'a'));
      final trajectory = TrajectoryId.parse(logbook.decisionEntries.first.hex)!;
      logbook.decideElsewhere(
        EventAboutEarlierMessageOnTrajectory(
          chose.id,
          by: DecidedBy.rules,
          translatedEvent: _chose('gpt-6.2-sol', 'b'),
          trajectory: trajectory,
        ),
      );
      await _runToEnd(logbook, _Translator());

      expect(logbook.sent, isEmpty);
      final [(previous, choice)] = logbook.sentChoices;
      expect(previous, logbook.decisionEntries.last);
      expect(choice.toJson(), _choiceAt(chose.id, 'gpt-6.2-sol').toJson());
    });

    test('already recorded is never written again', () async {
      final logbook = _Logbook();
      final said = logbook.recordEvent({'said': 'hi', 'key': 'a'});
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      logbook.decideElsewhere(_startsChat(said.id, 'a'));
      final trajectory = TrajectoryId.parse(logbook.decisionEntries.first.hex)!;
      logbook.decideElsewhere(
        EventAboutEarlierMessageOnTrajectory(
          chose.id,
          by: DecidedBy.rules,
          translatedEvent: _chose('gpt-6.2-sol', 'b'),
          trajectory: trajectory,
        ),
      );
      logbook.chooseElsewhere(_choiceAt(chose.id, 'gpt-6.2-sol'));
      final next = logbook.recordEvent({'said': 'again', 'key': 'c'});
      await _runToEnd(logbook, _Translator());

      expect(logbook.sentChoices, isEmpty);
      // The next decision names the recorded choice, the decisions' tip.
      final [(previous, decision)] = logbook.sent;
      expect(previous, logbook.choices.single.$1);
      expect(decision.event, next.id);
    });

    test('that another docking station wrote first, byte for byte, is taken '
        'as written', () async {
      final logbook = _Logbook();
      final said = logbook.recordEvent({'said': 'hi', 'key': 'a'});
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      logbook.decideElsewhere(_startsChat(said.id, 'a'));
      final trajectory = TrajectoryId.parse(logbook.decisionEntries.first.hex)!;
      logbook.decideElsewhere(
        EventAboutEarlierMessageOnTrajectory(
          chose.id,
          by: DecidedBy.rules,
          translatedEvent: _chose('gpt-6.2-sol', 'b'),
          trajectory: trajectory,
        ),
      );
      // The only send is the owed choice, and the same bytes go in from
      // elsewhere just before it.
      logbook.sameBytesFirst = true;
      final next = logbook.recordEvent({'said': 'again', 'key': 'c'});
      await _runToEnd(logbook, _Translator());

      final [(choiceId, _)] = logbook.choices;
      expect(logbook.sentChoices, hasLength(1));
      // Taken as written: the next decision names it.
      final [(previous, decision)] = logbook.sent;
      expect(previous, choiceId);
      expect(decision.event, next.id);
    });

    test('it cannot read stops it', () async {
      final logbook = _Logbook();
      logbook.chooseElsewhereRaw('{"not": "a choice"}');

      await expectLater(
        _run(logbook, _Translator()),
        throwsA(isA<LogbookNoRestartChanges>()),
      );
      await logbook.close();
    });
  });
}
