// What the docking station sends a logbook, and when: against a logbook kept in
// memory the way the logbook service keeps one.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart'
    show JsonObject, VouchedJsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        ReceivedText,
        SourceMessageId,
        UserSaid;
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_deck_chief_entries/is_deck_chief_entries.dart'
    show RefusedAtStart, TrajectoryStoppedAtUnreadableEntry;
import 'package:is_flight_rules/is_flight_rules.dart' show TrajectoryMakeup;
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart'
    show ProposalCheck;
import 'package:is_logbook_client/is_logbook_client.dart' hide Unreadable;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show Kind, RefusedKindForUser, SenderWritableKind, UserId;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy, EntryId, MissionId, TrajectoryId;
import 'package:test/test.dart';

final ann = ActorId.parse('teams:t/p')!;
final chat = AddressInExternalSystem.parse('teams:chat')!;

/// The relay's entry a decision was decided at; every decision these tests
/// send has one.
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

  /// A delivery of one event from [source], whose bytes are [what] as JSON,
  /// recorded as its relay records it: one entry, of [_translate]'s
  /// translation of it.
  Entry recordEvent(Map<String, Object?> what, {String source = 'teams'}) {
    final [entry] = recordDelivery([what], source: source);
    return entry;
  }

  /// A delivery of [items] from [source], one event each, recorded as its
  /// relay records it: an entry for each item [_translate] translates, in
  /// order, and none for the rest.
  List<Entry> recordDelivery(
    List<Map<String, Object?>> items, {
    String source = 'teams',
  }) => switch (encodeRelayedTranslations(
    RelayedEvent(
      source: RelayedEventSource.parse(source)!,
      bytes: Uint8List.fromList(utf8.encode(jsonEncode(items))),
    ),
    Translations.of([for (final what in items) _translate(what)])!,
  )) {
    EntriesToWrite(:final entries) => [
      for (final (kind, body) in entries) add(kind.name, null, body),
    ],
    TranslationNamesAnotherPlatform(:final item) => throw StateError(
      'item $item names a platform other than $source',
    ),
  };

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

  /// The deck chief's entry that it stopped [trajectory].
  Entry stop(TrajectoryId trajectory) => add(
    TrajectoryStoppedAtUnreadableEntry.kind.name,
    null,
    TrajectoryStoppedAtUnreadableEntry(
      usersAssigned: EntryId.parse('a' * 64)!,
      trajectory: trajectory,
      unreadable: EntryId.parse('b' * 64)!,
    ).toBody(),
  );

  /// The deck chief's entry that it refused [trajectory] at its start.
  Entry refuseAtStart(TrajectoryId trajectory) =>
      add(RefusedAtStart.kind.name, null, RefusedAtStart(trajectory).toBody());

  /// The trajectory the last admission that starts one started.
  TrajectoryId get lastStarted => TrajectoryId.parse(
    _entries
        .lastWhere(
          (e) => decodeDecision(e.kind, e.body) is SaidStartsTrajectory,
        )
        .id
        .hex,
  )!;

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
    SenderWritableKind kind,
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
    _subscribers.clear();
  }
}

/// What a relay's translator makes of one item of a delivery, as these tests
/// fake one: `{"said": <text>, "key": <key>}` is [ann] saying it in [chat],
/// `{"chose": <model>, "key": <key>}` is [ann] choosing [_settings] with that
/// model in [chat], `{"unreadable": true}` is a body it can't read, and
/// anything else is nothing to admit.
Translation _translate(Map<String, Object?> what) {
  if (what case {'unreadable': true}) return const Unreadable();
  if (what case {'chose': final String model, 'key': final String key}) {
    return Translated(_chose(model, key));
  }
  if (what case {'said': final String text, 'key': final String key}) {
    return Translated(
      MessageSaid(
        addressInExternalSystem: chat,
        containingAddress: null,
        addressedTo: null,
        postEndpoint: null,
        conversationKind: ConversationKind.notKnown,
        forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
        byAPerson: WhetherSaidByAPerson.saidByAPerson,
        key: EventKey.parse(key)!,
        node: UserSaid(
          author: ann,
          source: SourceMessageId.parse('chat|$key')!,
          text: ReceivedText.withBadCharactersReplaced(text),
        ),
      ),
    );
  }
  return const NothingToAdmit();
}

/// A makeup with no network of its own, no programs and no tools.
final _makeup = TrajectoryMakeup.fromJson(
  VouchedJsonValue.notWrittenBySender(
    JsonObject.of({
      'programsNetwork': 'noNetworkOfTheirOwn',
      'programsItMayRun': <String>[],
      'programsItNeeds': <String>[],
      'givenTools': <Object?>[],
    }),
  ),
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

/// Something said starts a turn on a trajectory already open, and never starts
/// a trajectory: a person writing in a channel without naming the agent.
final class _OnlyOnOpenTrajectory implements TurnRule {
  const _OnlyOnOpenTrajectory();

  @override
  bool startsTurn(MessageSaid said, WhereSaidGoes where) => switch (where) {
    SaidGoesOnTrajectory() => true,
    SaidWouldStartTrajectory() => false,
  };
}

/// How long these tests leave a stopped trajectory open.
const _wait = Duration(seconds: 7);

/// Timers that end only when a test says so.
final class _Timers {
  final started = <_TimerByHand>[];

  Timer start(Duration wait, void Function() then) {
    final timer = _TimerByHand(wait, then);
    started.add(timer);
    return timer;
  }

  /// Those neither ended nor cancelled.
  List<_TimerByHand> get active => [
    for (final timer in started)
      if (timer.isActive) timer,
  ];
}

final class _TimerByHand implements Timer {
  _TimerByHand(this.wait, this._then);

  final Duration wait;
  final void Function() _then;

  @override
  bool isActive = true;

  @override
  int get tick => 0;

  @override
  void cancel() => isActive = false;

  void end() {
    isActive = false;
    _then();
  }
}

/// The sources the docking station reads in these tests: `teams` alone, the platform every address here is on.
final _sources = {RelayedEventSource.parse('teams')!};

Future<void> _run(
  _Logbook logbook, {
  List<String>? notes,
  TurnRule turns = const _EverySaid(),
  Timer Function(Duration, void Function()) startTimer = Timer.new,
}) => runDockingStation(
  subscribe: logbook.subscribe,
  send: logbook.send,
  startKind: Kind.parse(_startKind)!,
  sources: _sources,
  missions: const _TakesIn(),
  turns: turns,
  waitBeforeClosingStopped: _wait,
  startTimer: startTimer,
  note: (notes ?? <String>[]).add,
);

/// Runs the docking station on [logbook] until it has done all it can, then
/// ends the logbook and waits for it to finish.
Future<void> _runToEnd(_Logbook logbook, {List<String>? notes}) async {
  final running = _run(logbook, notes: notes);
  await pumpEventQueue();
  await logbook.close();
  await running;
}

final _account = Account.parse('cam-chatgpt')!;

/// [ann] choosing [model] under [_account] at high effort in a dialog, on a
/// post in [chat].
PersonChoseCallSettings _chose(String model, String key) =>
    PersonChoseCallSettings(
      addressInExternalSystem: chat,
      containingAddress: null,
      addressedTo: null,
      postEndpoint: null,
      from: ann,
      key: EventKey.parse(key)!,
      on: SourceMessageId.parse('chat|reply')!,
      settings: ModelAndAccount(
        account: _account,
        model: ModelName.parse(model)!,
      ),
      effort: Effort.high,
      how: const ChosenInDialog(),
    );

/// The entry [_chose] owes once admitted at [event].
CallSettingsChosen _choiceAt(ObjectId event, String model) =>
    CallSettingsChosen(
      event: event,
      chooser: ann,
      settings: ModelAndAccount(
        account: _account,
        model: ModelName.parse(model)!,
      ),
      effort: Effort.high,
      how: const ChosenInDialog(),
    );

SaidStartsTrajectory _startsChat(
  ObjectId event,
  String key, {
  AddressInExternalSystem? at,
}) => SaidStartsTrajectory(
  event,
  by: DecidedBy.rules,
  translatedEvent: MessageSaid(
    addressInExternalSystem: at ?? chat,
    containingAddress: null,
    addressedTo: null,
    postEndpoint: null,
    conversationKind: ConversationKind.notKnown,
    forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
    byAPerson: WhetherSaidByAPerson.saidByAPerson,
    key: EventKey.parse(key)!,
    node: UserSaid(
      author: ann,
      source: SourceMessageId.parse('chat|$key')!,
      text: ReceivedText.withBadCharactersReplaced('hi'),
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
    await _runToEnd(logbook);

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
    final running = _run(logbook, notes: notes);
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

  test(
    'takes the decisions in the logbook, and decides only what is left',
    () async {
      final logbook = _Logbook();
      final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
      logbook.decideElsewhere(_startsChat(a.id, 'a'));
      final b = logbook.recordEvent({'said': 'again', 'key': 'b'});
      await _runToEnd(logbook);

      final aDecision = logbook.decisionEntries.first;
      final [(previous, decision)] = logbook.sent;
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
    },
  );

  test('decides an event that comes after catching up, as it comes', () async {
    final logbook = _Logbook();
    final running = _run(logbook);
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
    await _runToEnd(logbook);

    expect(logbook.sent, hasLength(1));
    expect(logbook.decisions.map((d) => d.event), [a0.id, a.id]);
    expect(logbook.decisions.last, isA<SaidStartsNoTurn>());
  });

  for (final (what, answer, stops) in [
    (
      'a refusal',
      WriteResult.refused(
        RefusedKindForUser(
          DockingStationEntryKind.eventAdmittedToMission,
          UserId.parse(1001)!,
        ),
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

      await expectLater(_run(logbook), throwsA(stops));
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

    await expectLater(_run(logbook), throwsA(isA<LogbookNoRestartChanges>()));
    await logbook.close();
  });

  test('a delivery from a source not in its config is never received, so '
      'never decided', () async {
    final logbook = _Logbook();
    // Its relay vouches only for its own platform, so its body is never
    // reached: the station doesn't subscribe to its kind.
    logbook.add('elsewhere-event', null, utf8.encode('{}'));
    await _runToEnd(logbook);

    expect(logbook.sent, isEmpty);
  });

  test('a delivery of several events is an entry for each its relay '
      'translated, each decided in order; what it found nothing in or could '
      'not read leaves no entry and no decision', () async {
    final logbook = _Logbook();
    final [one, two] = logbook.recordDelivery([
      {'said': 'one', 'key': 'a'},
      {'typing': true},
      {'unreadable': true},
      {'said': 'two', 'key': 'b'},
    ]);
    final notes = <String>[];
    await _runToEnd(logbook, notes: notes);

    final decisions = [for (final (_, decision) in logbook.sent) decision];
    expect(
      [for (final decision in decisions) decision.event],
      [one.id, two.id],
    );
    expect(decisions[0], isA<SaidStartsTrajectory>());
    expect(decisions[1], isA<SaidOnTrajectory>());
    expect(notes.where((n) => n.startsWith('ERROR')), isEmpty);
  });

  test('an entry that can\'t be read is decided unreadable, once, with an '
      'error line holding none of its text, and what comes after it is '
      'decided as ever', () async {
    final logbook = _Logbook();
    final x = logbook.add(
      'teams-event',
      null,
      utf8.encode('{"translationFormat":5,"event":"not read"}'),
    );
    final b = logbook.recordEvent({'said': 'again', 'key': 'b'});
    final notes = <String>[];
    await _runToEnd(logbook, notes: notes);

    final decisions = [for (final (_, d) in logbook.sent) d];
    expect(decisions.map((d) => d.event), [x.id, b.id]);
    expect(decisions[0], isA<RelayedEventUnreadable>());
    expect(decisions[1], isA<SaidStartsTrajectory>());
    final errors = notes.where((n) => n.startsWith('ERROR')).toList();
    expect(errors, hasLength(1));
    expect(
      errors.single,
      allOf(
        startsWith('ERROR: ${x.id.hex}: it could not be read'),
        endsWith('; decided relayed-event-unreadable'),
        isNot(contains('not read')),
      ),
    );
  });

  group('an entry in a newer format than this reads', () {
    final newer = utf8.encode(
      '{"translationFormat":6,"somethingNew":"not read"}',
    );
    Matcher stopsAt(ObjectId entry) =>
        isA<RelayedTranslationNewerThanThisReads>()
            .having((e) => e.entry, 'entry', entry)
            .having((e) => e.format, 'format', 6)
            .having((e) => e.newestThisReads, 'newestThisReads', 5);

    test(
      'met while catching up, stops it before anything is decided',
      () async {
        final logbook = _Logbook();
        logbook.recordEvent({'said': 'hello', 'key': 'a'});
        final x = logbook.add('teams-event', null, newer);
        logbook.recordEvent({'said': 'again', 'key': 'b'});

        await expectLater(_run(logbook), throwsA(stopsAt(x.id)));
        expect(logbook.sent, isEmpty);
        await logbook.close();
      },
    );

    test('met as it comes, stops it with what came before decided and '
        'nothing from it', () async {
      final logbook = _Logbook();
      final running = _run(logbook);
      await pumpEventQueue();
      final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
      await pumpEventQueue();
      final x = logbook.add('teams-event', null, newer);

      await expectLater(running, throwsA(stopsAt(x.id)));
      expect(logbook.decisions.map((d) => d.event), [a.id]);
      await logbook.close();
    });
  });

  test('a delivery before the start entry is never decided, and the first '
      'decision names the start entry', () async {
    final logbook = _Logbook(started: false);
    logbook.recordEvent({'said': 'test', 'key': 'a'});
    final start = logbook.start();
    final after = logbook.recordEvent({'said': 'real', 'key': 'b'});
    await _runToEnd(logbook);

    final [(previous, decision)] = logbook.sent;
    expect(previous, start.id);
    expect(decision.event, after.id);
  });

  test('with no start entry, decides nothing until one comes', () async {
    final logbook = _Logbook(started: false);
    logbook.recordEvent({'said': 'test', 'key': 'a'});
    final running = _run(logbook);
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
    await _runToEnd(logbook);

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
    final running = _run(logbook);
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

    await expectLater(_run(logbook), throwsA(isA<LogbookNoRestartChanges>()));
    await logbook.close();
  });

  test('a decision before the start entry stops it', () async {
    final logbook = _Logbook(started: false);
    final a = logbook.recordEvent({'said': 'hello', 'key': 'a'});
    logbook.decideElsewhere(_startsChat(a.id, 'a'));
    logbook.start();

    await expectLater(_run(logbook), throwsA(isA<LogbookNoRestartChanges>()));
    await logbook.close();
  });

  test('the start entry\'s kind is no event\'s, decision\'s, rules '
      'version\'s, settings choice\'s or the deck chief\'s', () async {
    for (final kind in [
      'teams-event',
      'teams-event',
      'event-admitted-to-mission',
      'event-not-admitted-to-mission',
      'mission-ended',
      'rules-version',
      'call-settings-chosen',
      'trajectory-stopped-at-unreadable-entry',
      'refused-at-start',
    ]) {
      final logbook = _Logbook();
      await expectLater(
        runDockingStation(
          subscribe: logbook.subscribe,
          send: logbook.send,
          startKind: Kind.parse(kind)!,
          sources: _sources,
          missions: const _TakesIn(),
          turns: const _EverySaid(),
          waitBeforeClosingStopped: _wait,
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
      final running = _run(logbook);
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

  group('a trajectory no agent runs on', () {
    Matcher closeOf(TrajectoryId trajectory, Entry deckChiefEntry) =>
        isA<TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt>()
            .having((c) => c.trajectory, 'trajectory', trajectory)
            .having((c) => c.mission.hex, 'mission', trajectory.hex)
            .having(
              (c) => c.deckChiefEntry,
              'deckChiefEntry',
              deckChiefEntry.id,
            );

    /// A logbook whose one decision starts a trajectory, with the docking
    /// station running on it.
    Future<
      ({
        _Logbook logbook,
        Future<void> running,
        _Timers timers,
        TrajectoryId trajectory,
      })
    >
    startedOne({
      TurnRule turns = const _EverySaid(),
      List<String>? notes,
    }) async {
      final logbook = _Logbook();
      logbook.decideElsewhere(
        _startsChat(logbook.recordEvent({'said': 'hi', 'key': 'a'}).id, 'a'),
      );
      final timers = _Timers();
      final running = _run(
        logbook,
        turns: turns,
        notes: notes,
        startTimer: timers.start,
      );
      await pumpEventQueue();
      return (
        logbook: logbook,
        running: running,
        timers: timers,
        trajectory: logbook.lastStarted,
      );
    }

    test('stopped, is closed once the wait is over, and the next message '
        'starts another in the same mission', () async {
      final notes = <String>[];
      final (:logbook, :running, :timers, :trajectory) = await startedOne(
        notes: notes,
      );
      final stop = logbook.stop(trajectory);
      await pumpEventQueue();
      expect(logbook.sent, isEmpty);
      expect(timers.active.single.wait, _wait);

      timers.active.single.end();
      await pumpEventQueue();
      final (previous, close) = logbook.sent.single;
      expect(previous, logbook.decisionEntries.first);
      expect(close, closeOf(trajectory, stop));
      expect(notes.last, contains(trajectory.hex));

      logbook.recordEvent({'said': 'again', 'key': 'b'});
      await pumpEventQueue();
      expect(
        logbook.decisions.last,
        isA<SaidStartsTrajectory>().having(
          (s) => s.mission,
          'mission',
          isA<InMission>().having(
            (m) => m.mission.hex,
            'mission',
            trajectory.hex,
          ),
        ),
      );
      expect(logbook.sent, hasLength(2));
      await logbook.close();
      await running;
    });

    test('refused at start, is closed at once', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne();
      final refused = logbook.refuseAtStart(trajectory);
      await pumpEventQueue();
      expect(logbook.sent.single.$2, closeOf(trajectory, refused));
      expect(timers.started, isEmpty);
      await logbook.close();
      await running;
    });

    test('is closed before the wait is over by a message that starts another '
        'in its place', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne();
      final stop = logbook.stop(trajectory);
      await pumpEventQueue();
      final again = logbook.recordEvent({'said': 'again', 'key': 'b'});
      await pumpEventQueue();

      final [(_, close), (previous, starts)] = logbook.sent;
      expect(close, closeOf(trajectory, stop));
      expect(previous, logbook.decisionEntries[1]);
      expect(starts, isA<SaidStartsTrajectory>());
      expect(starts.event, again.id);
      expect(timers.active, isEmpty);
      await logbook.close();
      await running;
    });

    test('stays open for the whole wait when a message would start none in '
        'its place', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne(
        turns: const _OnlyOnOpenTrajectory(),
      );
      final stop = logbook.stop(trajectory);
      logbook.recordEvent({'said': 'again', 'key': 'b'});
      await pumpEventQueue();
      expect(logbook.sent.single.$2, isA<SaidOnTrajectory>());

      timers.active.single.end();
      await pumpEventQueue();
      expect(logbook.sent, hasLength(2));
      expect(logbook.sent.last.$2, closeOf(trajectory, stop));
      await logbook.close();
      await running;
    });

    test('stays open for the whole wait when a message already decided comes '
        'again', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne();
      logbook.stop(trajectory);
      logbook.recordEvent({'said': 'hi, edited', 'key': 'a'});
      await pumpEventQueue();
      expect(logbook.sent.single.$2, isA<DuplicateEvent>());
      expect(timers.active, hasLength(1));
      await logbook.close();
      await running;
    });

    test('is closed after the whole wait again when the docking station '
        'starts again', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne();
      final stop = logbook.stop(trajectory);
      await pumpEventQueue();
      await logbook.close();
      await running;
      expect(timers.active, isEmpty, reason: 'stopping cancels the wait');
      expect(logbook.sent, isEmpty);

      final again = _Timers();
      final runningAgain = _run(logbook, startTimer: again.start);
      await pumpEventQueue();
      expect(logbook.sent, isEmpty);
      again.active.single.end();
      await pumpEventQueue();
      expect(logbook.sent.single.$2, closeOf(trajectory, stop));
      await logbook.close();
      await runningAgain;

      final third = _Timers();
      final runningThird = _run(logbook, startTimer: third.start);
      await pumpEventQueue();
      expect(third.started, isEmpty);
      expect(logbook.sent, hasLength(1));
      await logbook.close();
      await runningThird;
    });

    test(
      'closed by someone else during the wait, is not closed again',
      () async {
        final (:logbook, :running, :timers, :trajectory) = await startedOne();
        logbook.stop(trajectory);
        await pumpEventQueue();
        final [timer] = timers.active;
        logbook.decideElsewhere(
          TrajectoryClosedByOperator(
            trajectory: trajectory,
            mission: MissionId.parse(trajectory.hex)!,
            operator: OperatorName.parse('nick')!,
            reason: 'clearing test trajectories',
          ),
        );
        await pumpEventQueue();
        expect(timer.isActive, isFalse);
        expect(logbook.sent, isEmpty);
        await logbook.close();
        await running;
      },
    );

    test('is closed once another docking station\'s decision, written first, '
        'is taken', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne();
      final stop = logbook.stop(trajectory);
      await pumpEventQueue();
      logbook.beforeNextSend = () => logbook.decideElsewhere(
        RelayedEventUnreadable(ObjectId.parse('c' * 64)!, by: DecidedBy.rules),
      );
      timers.active.single.end();
      await pumpEventQueue();
      expect(
        logbook.decisions.whereType<TrajectoryClosed>().single,
        closeOf(trajectory, stop),
      );
      expect(logbook.sent, hasLength(2));
      await logbook.close();
      await running;
    });

    test('stopped while another is, is closed as its own wait ends', () async {
      final (:logbook, :running, :timers, :trajectory) = await startedOne();
      logbook.decideElsewhere(
        _startsChat(
          ObjectId.parse('c' * 64)!,
          'a',
          at: AddressInExternalSystem.parse('teams:other-chat')!,
        ),
      );
      final other = logbook.lastStarted;
      logbook
        ..stop(trajectory)
        ..stop(other);
      await pumpEventQueue();
      final [first, second] = timers.active;
      List<TrajectoryId> closed() => [
        for (final close in logbook.decisions.whereType<TrajectoryClosed>())
          close.trajectory,
      ];
      second.end();
      await pumpEventQueue();
      expect(closed(), [other]);
      first.end();
      await pumpEventQueue();
      expect(closed(), [other, trajectory]);
      await logbook.close();
      await running;
    });

    test(
      'started in place of one closed, is stopped and closed in its turn',
      () async {
        final (:logbook, :running, :timers, :trajectory) = await startedOne();
        logbook.stop(trajectory);
        await pumpEventQueue();
        logbook.recordEvent({'said': 'again', 'key': 'b'});
        await pumpEventQueue();
        final second = logbook.lastStarted;
        expect(second, isNot(trajectory));
        logbook.stop(second);
        await pumpEventQueue();
        timers.active.single.end();
        await pumpEventQueue();
        expect(
          [
            for (final close in logbook.decisions.whereType<TrajectoryClosed>())
              close.trajectory,
          ],
          [trajectory, second],
        );
        await logbook.close();
        await running;
      },
    );

    test('that is not open here changes nothing', () async {
      final (:logbook, :running, :timers, trajectory: _) = await startedOne();
      logbook
        ..stop(TrajectoryId.parse('d' * 64)!)
        ..refuseAtStart(TrajectoryId.parse('e' * 64)!);
      await pumpEventQueue();
      expect(logbook.sent, isEmpty);
      expect(timers.started, isEmpty);
      await logbook.close();
      await running;
    });

    test('whose entry can\'t be read is noted and left open, and deciding '
        'goes on', () async {
      final notes = <String>[];
      final (:logbook, :running, :timers, trajectory: _) = await startedOne(
        notes: notes,
      );
      for (final kind in [
        TrajectoryStoppedAtUnreadableEntry.kind,
        RefusedAtStart.kind,
      ]) {
        final entry = logbook.add(kind.name, null, utf8.encode('{}'));
        await pumpEventQueue();
        expect(notes.last, startsWith('ERROR: ${entry.id.hex}: '));
      }
      logbook.recordEvent({'said': 'again', 'key': 'b'});
      await pumpEventQueue();
      expect(logbook.sent.single.$2, isA<SaidOnTrajectory>());
      expect(timers.started, isEmpty);
      await logbook.close();
      await running;
    });
  });

  group('a settings choice', () {
    test('is admitted onto the trajectory open at its address, then its '
        'entry is written after the admission, before the next event is '
        'decided', () async {
      final logbook = _Logbook();
      logbook.recordEvent({'said': 'hello', 'key': 'a'});
      final chose = logbook.recordEvent({'chose': 'gpt-6.2-sol', 'key': 'b'});
      final later = logbook.recordEvent({'said': 'again', 'key': 'c'});
      await _runToEnd(logbook);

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
      await _runToEnd(logbook);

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
      await _runToEnd(logbook);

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
      await _runToEnd(logbook);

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
      await _runToEnd(logbook);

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

      await expectLater(_run(logbook), throwsA(isA<LogbookNoRestartChanges>()));
      await logbook.close();
    });
  });
}
