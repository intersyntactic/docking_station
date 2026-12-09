// What [decide] makes of events against what [DecidedSoFar] holds, without a
// logbook: the questions one decision asks of the ones before it.
import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        Edited,
        SourceMessageId,
        UserSaid;
import 'package:docking_station_service/docking_station_service.dart';
import 'package:is_docking_station_api/is_docking_station_api.dart';
import 'package:is_flight_rules/is_flight_rules.dart' show TrajectoryMakeup;
import 'package:is_logbook_client/is_logbook_client.dart' show ObjectId;
import 'package:is_shapes/is_shapes.dart'
    show ActorId, DecidedBy, MissionId, TrajectoryId;
import 'package:test/test.dart';

/// A makeup with no network of its own that may run [mayRun], needing
/// nothing and given no tools.
TrajectoryMakeup _makeup([List<String> mayRun = const []]) =>
    TrajectoryMakeup.fromJson(
      JsonObject.of({
        'programsNetwork': 'noNetworkOfTheirOwn',
        'programsItMayRun': mayRun,
        'programsItNeeds': <String>[],
        'givenTools': <Object?>[],
      }),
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
      said.node.text.contains('@agent');
}

ObjectId _hash(String s) => ObjectId.of(utf8.encode(s));

void main() {
  test('every duplicate names the first event with its key, not the copy '
      'before it', () {
    final said = MessageSaid(
      addressInExternalSystem: AddressInExternalSystem.parse('test:chat')!,
      containingAddress: null,
      addressedTo: null,
      replyEndpoint: null,
      conversationKind: ConversationKind.notKnown,
      forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
      key: EventKey.parse('message:1')!,
      node: UserSaid(
        author: ActorId.parse('teams:t/p')!,
        source: SourceMessageId.parse('chat|1')!,
        text: 'hello',
      ),
    );
    final decided = DecidedSoFar();
    final events = [for (final name in 'ABCD'.split('')) _hash(name)];
    final ofs = <ObjectId>[];
    for (final (i, event) in events.indexed) {
      final decision = decide(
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
    expect(ofs, [events[0], events[0], events[0]]);
  });

  test('something said that starts no turn is context on a trajectory already '
      'started, and never starts one', () {
    final chat = AddressInExternalSystem.parse('test:chat')!;
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, String text) {
      final decision = decide(
        _hash(key),
        MessageSaid(
          addressInExternalSystem: chat,
          containingAddress: null,
          addressedTo: null,
          replyEndpoint: null,
          conversationKind: ConversationKind.notKnown,
          forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
          key: EventKey.parse(key)!,
          node: UserSaid(
            author: ActorId.parse('teams:t/p')!,
            source: SourceMessageId.parse('chat|$key')!,
            text: text,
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

  test(
    'a trajectory started in a mission already admitted records the makeup '
    'the rule gives its address now, not the one the mission started with',
    () {
      final channel = AddressInExternalSystem.parse('test:channel')!;
      MessageSaid said(String thread, String key) => MessageSaid(
        addressInExternalSystem: AddressInExternalSystem.parse(
          'test:channel;$thread',
        )!,
        containingAddress: channel,
        addressedTo: null,
        replyEndpoint: null,
        conversationKind: ConversationKind.notKnown,
        forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
        key: EventKey.parse(key)!,
        node: UserSaid(
          author: ActorId.parse('teams:t/p')!,
          source: SourceMessageId.parse('$thread|$key')!,
          text: 'hi',
        ),
      );
      final rule = _Counting();
      final decided = DecidedSoFar();
      final first = decide(
        _hash('A'),
        said('t1', 'a'),
        decided,
        missions: rule,
        turns: _All(),
      );
      decided.take(_hash('decision A'), first);
      final second = decide(
        _hash('B'),
        said('t2', 'b'),
        decided,
        missions: rule,
        turns: _All(),
      );
      expect(rule.asked, 2);
      expect(
        first,
        isA<SaidStartsTrajectory>()
            .having((s) => s.mission, 'mission', isA<StartsMission>())
            .having(
              (s) => s.trajectoryMakeup.asUncheckedMap(),
              'trajectoryMakeup',
              _countedMakeup(1),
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
              _countedMakeup(2),
            ),
      );
    },
  );

  test('a trajectory started in a mission whose address the rule no longer '
      'takes in records the makeup the mission started with', () {
    final channel = AddressInExternalSystem.parse('test:channel')!;
    MessageSaid said(String thread, String key) => MessageSaid(
      addressInExternalSystem: AddressInExternalSystem.parse(
        'test:channel;$thread',
      )!,
      containingAddress: channel,
      addressedTo: null,
      replyEndpoint: null,
      conversationKind: ConversationKind.notKnown,
      forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
      key: EventKey.parse(key)!,
      node: UserSaid(
        author: ActorId.parse('teams:t/p')!,
        source: SourceMessageId.parse('$thread|$key')!,
        text: 'hi',
      ),
    );
    final decided = DecidedSoFar();
    final first = decide(
      _hash('A'),
      said('t1', 'a'),
      decided,
      missions: _Counting(),
      turns: _All(),
    );
    decided.take(_hash('decision A'), first);
    final second = decide(
      _hash('B'),
      said('t2', 'b'),
      decided,
      missions: _TakesNothingIn(),
      turns: _All(),
    );
    expect(
      second,
      isA<SaidStartsTrajectory>().having(
        (s) => s.trajectoryMakeup.asUncheckedMap(),
        'trajectoryMakeup',
        _countedMakeup(1),
      ),
    );
  });

  test('after a mission ends, its address starts a new trajectory in the '
      'same mission, with the makeup the rule gives it now', () {
    final channel = AddressInExternalSystem.parse('test:channel')!;
    MessageSaid said(String key) => MessageSaid(
      addressInExternalSystem: AddressInExternalSystem.parse(
        'test:channel;t1',
      )!,
      containingAddress: channel,
      addressedTo: null,
      replyEndpoint: null,
      conversationKind: ConversationKind.notKnown,
      forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
      key: EventKey.parse(key)!,
      node: UserSaid(
        author: ActorId.parse('teams:t/p')!,
        source: SourceMessageId.parse('t1|$key')!,
        text: 'hi',
      ),
    );
    final rule = _Counting();
    final decided = DecidedSoFar();
    AdmissionDecision step(String key) {
      final decision = decide(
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
        _hash('asked to end'),
        by: DecidedBy.person,
        mission: mission,
      ),
    );
    final again = step('c') as SaidStartsTrajectory;
    expect(
      again.mission,
      isA<InMission>().having((j) => j.mission, 'mission', mission),
    );
    expect(first.trajectoryMakeup.asUncheckedMap(), _countedMakeup(1));
    expect(again.trajectoryMakeup.asUncheckedMap(), _countedMakeup(2));
    expect(rule.asked, 2);
  });

  test('a close closes only its thread\'s trajectory; the thread\'s next '
      'message starts a new one in the same mission', () {
    final channel = AddressInExternalSystem.parse('test:channel')!;
    AddressInExternalSystem thread(String t) =>
        AddressInExternalSystem.parse('test:channel;$t')!;
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = decide(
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
        replyEndpoint: null,
        conversationKind: ConversationKind.notKnown,
        forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
        key: EventKey.parse(key)!,
        node: UserSaid(
          author: ActorId.parse('teams:t/p')!,
          source: SourceMessageId.parse('$t|$key')!,
          text: 'hi',
        ),
      ),
    );
    TrajectoryId started(String key) =>
        TrajectoryId.parse(_hash('decision $key').hex)!;
    // A close pressed on a reply sent in the trajectory [startedBy] started.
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
        replyEndpoint: null,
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
      reason: "an old reply's close leaves the trajectory open now",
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
  final channel = AddressInExternalSystem.parse('test:channel')!;
  final thread = AddressInExternalSystem.parse('test:channel;t1')!;
  ActorsJoinedAddress join(String key) => ActorsJoinedAddress.of(
    addressInExternalSystem: channel,
    containingAddress: null,
    addressedTo: null,
    replyEndpoint: null,
    from: null,
    key: EventKey.parse(key)!,
    joiners: [ActorId.parse('teams:t/q')!],
  )!;
  MessageSaid said(String key) => MessageSaid(
    addressInExternalSystem: thread,
    containingAddress: channel,
    addressedTo: null,
    replyEndpoint: null,
    conversationKind: ConversationKind.notKnown,
    forTheAgent: WhetherForTheAgent.everyMessageHereIsForTheAgent,
    key: EventKey.parse(key)!,
    node: UserSaid(
      author: ActorId.parse('teams:t/p')!,
      source: SourceMessageId.parse('t1|$key')!,
      text: 'hi',
    ),
  );
  MessageChanged edit(String key, String of) => MessageChanged(
    addressInExternalSystem: thread,
    containingAddress: channel,
    addressedTo: null,
    replyEndpoint: null,
    from: ActorId.parse('teams:t/p')!,
    key: EventKey.parse(key)!,
    message: SourceMessageId.parse('t1|$of')!,
    change: const Edited(text: 'hello'),
  );

  test('a join starts its mission, on no trajectory; a later join goes into '
      'it, and something said in it starts a trajectory with the makeup the '
      'rule gives it now', () {
    final rule = _Counting();
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = decide(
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
            _countedMakeup(3),
          ),
    );
    // Asked for each: the join into the mission asks too, though a join
    // starts no trajectory, so its makeup goes nowhere.
    expect(rule.asked, 3);
  });

  test('a change goes on the trajectory its message went on, and a change to '
      'a message never admitted is not admitted', () {
    final decided = DecidedSoFar();
    AdmissionDecision step(String key, AddressedEvent translated) {
      final decision = decide(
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
}

/// Takes every mission in, with a makeup that says how many times it was
/// asked.
final class _Counting implements DecidesWhichAddressStartsAMission {
  var asked = 0;

  @override
  TrajectoryMakeup takeIn(AdmissibleEvent first) => _makeup(['p${++asked}']);
}

/// Takes no address in: a makeup file that no longer lists it.
final class _TakesNothingIn implements DecidesWhichAddressStartsAMission {
  @override
  TrajectoryMakeup? takeIn(AdmissibleEvent first) => null;
}
