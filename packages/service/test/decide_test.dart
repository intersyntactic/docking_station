// What [decide] makes of events against what [DecidedSoFar] holds, without a
// logbook: the questions one decision asks of the ones before it.
import 'dart:convert';

import 'package:checked_json/checked_json.dart'
    show JsonObject, VouchedJsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        Edited,
        ReceivedText,
        SourceMessageId,
        UserSaid;
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_flight_rules/is_flight_rules.dart' show TrajectoryMakeup;
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart'
    show ProposalCheck;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy, MissionId, TrajectoryId;
import 'package:test/test.dart';

/// A makeup with no network of its own that may run [mayRun], needing
/// nothing and given no tools.
TrajectoryMakeup _makeup([List<String> mayRun = const []]) =>
    TrajectoryMakeup.fromJson(
      VouchedJsonValue.notWrittenBySender(
        JsonObject.of({
          'programsNetwork': 'noNetworkOfTheirOwn',
          'programsItMayRun': mayRun,
          'programsItNeeds': <String>[],
          'givenTools': <Object?>[],
        }),
      ),
      check: ProposalCheck.none,
    );

/// The makeup [_Counting] gives on its [n]th asking, as an admission holds
/// it.
Map<String, Object?> _countedMakeup(int n) =>
    _makeup(['p$n']).toJson().asUncheckedMap();

final class _All implements DecidesWhichAddressStartsAMission, TurnRule {
  @override
  TrajectoryMakeup takeIn(AdmissibleEvent first) => _makeup();

  @override
  bool startsTurn(MessageSaid said, WhereSaidGoes where) => true;
}

/// Starts a turn only for something said that says `@agent`.
final class _Mentions implements TurnRule {
  @override
  bool startsTurn(MessageSaid said, WhereSaidGoes where) =>
      said.node.text.text.contains('@agent');
}

ObjectId _hash(String s) => ObjectId.of(utf8.encode(s));

void main() {
  test('every duplicate names the first event with its key, not the copy '
      'before it', () {
    final said = MessageSaid(
      addressInExternalSystem: AddressInExternalSystem.parse('teams:chat')!,
      containingAddress: null,
      addressedTo: null,
      postEndpoint: null,
      conversationKind: ConversationKind.notKnown,
      forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
      byAPerson: WhetherSaidByAPerson.saidByAPerson,
      key: EventKey.parse('message:1')!,
      node: UserSaid(
        author: ActorId.parse('teams:t/p')!,
        source: SourceMessageId.parse('chat|1')!,
        text: ReceivedText.withBadCharactersReplaced('hello'),
      ),
    );
    final decided = DecidedSoFar();
    final events = [for (final name in 'ABCD'.split('')) _hash(name)];
    final ofs = <DeliveryItem>[];
    for (final (i, event) in events.indexed) {
      final decision = _decideAt(
        event,
        said,
        decided,
        missions: _All(),
        turns: _All(),
      );
      if (decision case DuplicateEvent(:final of)) ofs.add(of);
      decided.take(_hash('decision $i'), decision);
    }
    // A third copy is where naming the copy before shows: two copies name
    // the first either way.
    final first = DeliveryItem.first(events[0]);
    expect(ofs, [first, first, first]);
  });

  test('something said that starts no turn is context on a trajectory already '
      'started, and never starts one', () {
    final chat = AddressInExternalSystem.parse('teams:chat')!;
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, String text) {
      final decision = _decideAt(
        _hash(key),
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
            author: ActorId.parse('teams:t/p')!,
            source: SourceMessageId.parse('chat|$key')!,
            text: ReceivedText.withBadCharactersReplaced(text),
          ),
        ),
        decided,
        missions: _All(),
        turns: _Mentions(),
      );
      decided.take(_hash('decision $key'), decision);
      return decision;
    }

    expect(step('a', 'morning all'), isA<SaidStartsNoTurn>());
    expect(step('b', '@agent hello'), isA<SaidStartsTrajectory>());
    expect(
      step('c', 'lunch?'),
      isA<SaidOnTrajectory>()
          .having(
            (s) => s.trajectory.hex,
            'trajectory',
            _hash('decision b').hex,
          )
          .having((s) => s.startsTurn, 'startsTurn', isFalse),
    );
  });

  test('a trajectory started in a mission already admitted records the makeup '
      'the mission started with, without asking the rule again', () {
    final channel = AddressInExternalSystem.parse('teams:channel')!;
    MessageSaid said(String thread, String key) => MessageSaid(
      addressInExternalSystem: AddressInExternalSystem.parse(
        'teams:channel;$thread',
      )!,
      containingAddress: channel,
      addressedTo: null,
      postEndpoint: null,
      conversationKind: ConversationKind.notKnown,
      forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
      byAPerson: WhetherSaidByAPerson.saidByAPerson,
      key: EventKey.parse(key)!,
      node: UserSaid(
        author: ActorId.parse('teams:t/p')!,
        source: SourceMessageId.parse('$thread|$key')!,
        text: ReceivedText.withBadCharactersReplaced('hi'),
      ),
    );
    final rule = _Counting();
    final decided = DecidedSoFar();
    final first = _decideAt(
      _hash('A'),
      said('t1', 'a'),
      decided,
      missions: rule,
      turns: _All(),
    );
    decided.take(_hash('decision A'), first);
    final second = _decideAt(
      _hash('B'),
      said('t2', 'b'),
      decided,
      missions: rule,
      turns: _All(),
    );
    expect(rule.asked, 1);
    expect(
      first,
      isA<SaidStartsTrajectory>().having(
        (s) => s.mission,
        'mission',
        isA<StartsMission>(),
      ),
    );
    expect(
      second,
      isA<SaidStartsTrajectory>()
          .having(
            (s) => s.mission,
            'mission',
            isA<InMission>().having(
              (j) => j.mission,
              'mission',
              MissionId.parse(_hash('decision A').hex),
            ),
          )
          .having(
            (s) => s.trajectoryMakeup.asUncheckedMap(),
            'trajectoryMakeup',
            _countedMakeup(1),
          ),
    );
  });

  test('after a mission ends, its address goes back to the mission rule, '
      'which starts a new mission with its own makeup', () {
    final channel = AddressInExternalSystem.parse('teams:channel')!;
    MessageSaid said(String key) => MessageSaid(
      addressInExternalSystem: AddressInExternalSystem.parse(
        'teams:channel;t1',
      )!,
      containingAddress: channel,
      addressedTo: null,
      postEndpoint: null,
      conversationKind: ConversationKind.notKnown,
      forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
      byAPerson: WhetherSaidByAPerson.saidByAPerson,
      key: EventKey.parse(key)!,
      node: UserSaid(
        author: ActorId.parse('teams:t/p')!,
        source: SourceMessageId.parse('t1|$key')!,
        text: ReceivedText.withBadCharactersReplaced('hi'),
      ),
    );
    final rule = _Counting();
    final decided = DecidedSoFar();
    AdmissionDecision step(String key) {
      final decision = _decideAt(
        _hash(key),
        said(key),
        decided,
        missions: rule,
        turns: _All(),
      );
      decided.take(_hash('decision $key'), decision);
      return decision;
    }

    final first = step('a') as SaidStartsTrajectory;
    final mission = MissionId.parse(_hash('decision a').hex)!;
    expect(step('b'), isA<SaidOnTrajectory>());
    decided.take(
      _hash('end'),
      MissionEnded(
        DeliveryItem.first(_hash('asked to end')),
        by: DecidedBy.person,
        mission: mission,
      ),
    );
    final again = step('c') as SaidStartsTrajectory;
    expect(again.mission, isA<StartsMission>());
    expect(
      again.trajectoryMakeup.asUncheckedMap(),
      isNot(first.trajectoryMakeup.asUncheckedMap()),
    );
    expect(rule.asked, 2);
    // The new mission is the one its next message goes into, never the
    // ended one.
    final next = step('d') as SaidOnTrajectory;
    expect(decided.missionOfTrajectory(next.trajectory), isNot(mission));
  });

  test('a close closes only its thread\'s trajectory; the thread\'s next '
      'message starts a new one in the same mission', () {
    final channel = AddressInExternalSystem.parse('teams:channel')!;
    AddressInExternalSystem thread(String t) =>
        AddressInExternalSystem.parse('teams:channel;$t')!;
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = _decideAt(
        _hash(key),
        translated,
        decided,
        missions: _All(),
        turns: _All(),
      );
      decided.take(_hash('decision $key'), decision);
      return decision;
    }

    AdmissionDecision say(String t, String key) => step(
      key,
      MessageSaid(
        addressInExternalSystem: thread(t),
        containingAddress: channel,
        addressedTo: null,
        postEndpoint: null,
        conversationKind: ConversationKind.notKnown,
        forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
        byAPerson: WhetherSaidByAPerson.saidByAPerson,
        key: EventKey.parse(key)!,
        node: UserSaid(
          author: ActorId.parse('teams:t/p')!,
          source: SourceMessageId.parse('$t|$key')!,
          text: ReceivedText.withBadCharactersReplaced('hi'),
        ),
      ),
    );
    TrajectoryId started(String key) =>
        TrajectoryId.parse(_hash('decision $key').hex)!;
    // A close pressed on a post sent in the trajectory [startedBy] started.
    AdmissionDecision close(
      String t,
      String key, {
      required String startedBy,
    }) => step(
      key,
      PersonAskedToCloseTrajectory(
        addressInExternalSystem: thread(t),
        containingAddress: channel,
        addressedTo: null,
        postEndpoint: null,
        from: ActorId.parse('teams:t/q')!,
        key: EventKey.parse(key)!,
        message: SourceMessageId.parse('$t|reply')!,
        trajectory: started(startedBy),
      ),
    );

    say('t1', 'a');
    final mission = MissionId.parse(_hash('decision a').hex)!;
    say('t2', 'b');

    expect(
      close('t2', 'x', startedBy: 'a'),
      isA<CloseAskedForTrajectoryNotOpenAtAddress>(),
      reason: "another address's trajectory",
    );
    expect(
      close('t1', 'c', startedBy: 'a'),
      isA<TrajectoryClosedBecausePersonAsked>()
          .having((c) => c.trajectory, 'trajectory', started('a'))
          .having((c) => c.mission, 'mission', mission)
          .having(
            (c) => c.translatedEvent.from.value,
            'who asked',
            'teams:t/q',
          ),
    );
    expect(
      say('t2', 'd'),
      isA<SaidOnTrajectory>().having(
        (s) => s.trajectory,
        'the same',
        started('b'),
      ),
    );
    expect(
      close('t1', 'e', startedBy: 'a'),
      isA<CloseAskedForTrajectoryNotOpenAtAddress>(),
      reason: 'closed already',
    );
    expect(close('t1', 'c', startedBy: 'a'), isA<DuplicateEvent>());
    expect(
      say('t1', 'f'),
      isA<SaidStartsTrajectory>().having(
        (s) => s.mission,
        'mission',
        isA<InMission>().having((m) => m.mission, 'mission', mission),
      ),
    );
    expect(
      close('t1', 'h', startedBy: 'a'),
      isA<CloseAskedForTrajectoryNotOpenAtAddress>(),
      reason: "an old post's close leaves the trajectory open now",
    );
    expect(
      close('t1', 'i', startedBy: 'f'),
      isA<TrajectoryClosedBecausePersonAsked>().having(
        (c) => c.trajectory,
        'trajectory',
        started('f'),
      ),
    );
    expect(
      close('t3', 'g', startedBy: 'a'),
      isA<CloseAskedForTrajectoryNotOpenAtAddress>(),
      reason: 'nothing open there',
    );
  });

  _joinsAndChanges();
}

void _joinsAndChanges() {
  final channel = AddressInExternalSystem.parse('teams:channel')!;
  final thread = AddressInExternalSystem.parse('teams:channel;t1')!;
  ActorsJoinedAddress join(String key) => ActorsJoinedAddress.of(
    addressInExternalSystem: channel,
    containingAddress: null,
    addressedTo: null,
    postEndpoint: null,
    from: null,
    key: EventKey.parse(key)!,
    joiners: [ActorId.parse('teams:t/q')!],
  )!;
  MessageSaid said(String key) => MessageSaid(
    addressInExternalSystem: thread,
    containingAddress: channel,
    addressedTo: null,
    postEndpoint: null,
    conversationKind: ConversationKind.notKnown,
    forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
    byAPerson: WhetherSaidByAPerson.saidByAPerson,
    key: EventKey.parse(key)!,
    node: UserSaid(
      author: ActorId.parse('teams:t/p')!,
      source: SourceMessageId.parse('t1|$key')!,
      text: ReceivedText.withBadCharactersReplaced('hi'),
    ),
  );
  MessageChanged edit(String key, String of) => MessageChanged(
    addressInExternalSystem: thread,
    containingAddress: channel,
    addressedTo: null,
    postEndpoint: null,
    from: ActorId.parse('teams:t/p')!,
    key: EventKey.parse(key)!,
    message: SourceMessageId.parse('t1|$of')!,
    change: Edited(text: ReceivedText.withBadCharactersReplaced('hello')),
  );

  test('a join starts its mission, on no trajectory; a later join goes into '
      'it, and something said in it starts a trajectory with the join\'s '
      'makeup', () {
    final rule = _Counting();
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = _decideAt(
        _hash(key),
        translated,
        decided,
        missions: rule,
        turns: _All(),
      );
      decided.take(_hash('decision $key'), decision);
      return decision;
    }

    final mission = MissionId.parse(_hash('decision a').hex)!;
    expect(
      step('a', join('a')),
      isA<JoinStartsMission>().having(
        (j) => j.trajectoryMakeup.asUncheckedMap(),
        'trajectoryMakeup',
        _countedMakeup(1),
      ),
    );
    expect(decided.trajectoryOf(channel), isNull);
    expect(
      step('b', join('b')),
      isA<JoinIntoMission>().having((j) => j.mission, 'mission', mission),
    );
    expect(
      step('c', said('c')),
      isA<SaidStartsTrajectory>()
          .having(
            (s) => s.mission,
            'mission',
            isA<InMission>().having((m) => m.mission, 'mission', mission),
          )
          .having(
            (s) => s.trajectoryMakeup.asUncheckedMap(),
            'trajectoryMakeup',
            _countedMakeup(1),
          ),
    );
    expect(rule.asked, 1);
  });

  test('a change goes on the trajectory its message went on, and a change to '
      'a message never admitted is not admitted', () {
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = _decideAt(
        _hash(key),
        translated,
        decided,
        missions: _All(),
        turns: _All(),
      );
      decided.take(_hash('decision $key'), decision);
      return decision;
    }

    step('a', said('a'));
    expect(
      step('b', edit('b', 'a')),
      isA<EventAboutEarlierMessageOnTrajectory>().having(
        (e) => e.trajectory.hex,
        'trajectory',
        _hash('decision a').hex,
      ),
    );
    expect(step('c', edit('c', 'z')), isA<ChangeToUnadmittedMessage>());
  });

  test('a settings choice made on a message never admitted goes on the open '
      'trajectory, but a change to that message is still not admitted', () {
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = _decideAt(
        _hash(key),
        translated,
        decided,
        missions: _All(),
        turns: _All(),
      );
      decided.take(_hash('decision $key'), decision);
      return decision;
    }

    step('a', said('a'));
    final chose = PersonChoseCallSettings(
      addressInExternalSystem: thread,
      containingAddress: channel,
      addressedTo: null,
      postEndpoint: null,
      from: ActorId.parse('teams:t/p')!,
      key: EventKey.parse('b')!,
      // An agent's card, say: never admitted as something said.
      on: SourceMessageId.parse('t1|card')!,
      settings: ModelAndAccount(
        account: Account.parse('cam-chatgpt')!,
        model: ModelName.parse('gpt-6.2-sol')!,
      ),
      effort: Effort.high,
      how: const ChosenInDialog(),
    );
    expect(step('b', chose), isA<EventAboutEarlierMessageOnTrajectory>());
    expect(step('c', edit('c', 'card')), isA<ChangeToUnadmittedMessage>());
  });
}

/// Takes every mission in, with a makeup that says how many times it was
/// asked.
final class _Counting implements DecidesWhichAddressStartsAMission {
  var asked = 0;

  @override
  TrajectoryMakeup takeIn(AdmissibleEvent first) => _makeup(['p${++asked}']);
}

/// [decide] for the only event in the delivery [event], translated as
/// [translated].
AdmissionDecision _decideAt(
  ObjectId event,
  AddressedEvent translated,
  DecidedSoFar decided, {
  required DecidesWhichAddressStartsAMission missions,
  required TurnRule turns,
}) => decide(
  DeliveryItem.first(event),
  Translated(translated),
  decided,
  missions: missions,
  turns: turns,
);
