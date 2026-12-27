// The decision entry is a wire contract: whatever reads the logbook reads
// these field names. So this is kept (RULINGS, "Tests prove once": the
// suite keeps wire contracts).
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ApprovedVerdict,
        ConversationKind,
        Deleted,
        Edited,
        HeldOffVerdict,
        InputFieldId,
        PinName,
        PlatformName,
        PostEndpoint,
        ProposedCorrectionVerdict,
        ReceivedText,
        ServerAssignedMessageId,
        SourceMessageId,
        UserSaid,
        VerdictOnShownMessage,
        encodePostEndpoint;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy, MissionId, TrajectoryId;
import 'package:test/test.dart';

final _a = 'a' * 64, _b = 'b' * 64, _c = 'c' * 64;
final event = ObjectId.parse(_a)!;
final addressInExternalSystem = AddressInExternalSystem.parse(
  'teams:19:x;messageid=1',
)!;
final containingAddress = AddressInExternalSystem.parse('teams:19:x')!;
final key = EventKey.parse('message:1')!;
final from = ActorId.parse('teams:t/p')!;
final bot = ActorId.parse('teams:t/bot:app')!;
final message = SourceMessageId.parse('19:x;messageid=1|1')!;
final postEndpoint = PostEndpoint.of(PlatformName.parse('teams')!, {
  PinName.parse('serviceUrl')!: 'https://smba.trafficmanager.net/amer/',
  PinName.parse('conversation')!: '19:x',
})!;

final said = MessageSaid(
  addressInExternalSystem: addressInExternalSystem,
  containingAddress: containingAddress,
  addressedTo: bot,
  postEndpoint: postEndpoint,
  key: key,
  node: UserSaid(
    author: from,
    source: message,
    text: ReceivedText.withBadCharactersReplaced('hi'),
  ),
  conversationKind: ConversationKind.groupChat,
  forTheAgent: WhetherForTheAgent.mentionsTheAgent,
  byAPerson: WhetherSaidByAPerson.saidByAPerson,
);

/// [said] with each field given, and the rest as [said] has them.
MessageSaid saidWith({
  ConversationKind? conversationKind,
  WhetherForTheAgent? forTheAgent,
  WhetherSaidByAPerson? byAPerson,
}) => MessageSaid(
  addressInExternalSystem: said.addressInExternalSystem,
  containingAddress: said.containingAddress,
  addressedTo: said.addressedTo,
  postEndpoint: said.postEndpoint,
  key: said.key,
  node: said.node,
  conversationKind: conversationKind ?? said.conversationKind,
  forTheAgent: forTheAgent ?? said.forTheAgent,
  byAPerson: byAPerson ?? said.byAPerson,
);

MessageSaid _readBack(MessageSaid event) => decodeTranslatedEvent(
  JsonObject.decode(jsonEncode(encodeTranslatedEvent(event))),
) as MessageSaid; // cast-ok: a message-said always decodes as one.

/// That [field] of [said] is refused when missing or any of [wrong].
void _refusedWhenMissingOr(String field, List<Object?> wrong) {
  final good = JsonObject.decode(jsonEncode(encodeTranslatedEvent(said)));
  test('a missing `$field` is refused', () {
    expect(
      () => decodeTranslatedEvent(good.without({field})),
      throwsA(isA<FormatException>()),
    );
  });
  test('a `$field` it does not know is refused, not read as not known', () {
    for (final value in wrong) {
      expect(
        () => decodeTranslatedEvent(good.withFields({field: value})),
        throwsA(isA<FormatException>()),
        reason: '$value',
      );
    }
  });
}

final joined = ActorsJoinedAddress.of(
  addressInExternalSystem: containingAddress,
  containingAddress: null,
  addressedTo: null,
  postEndpoint: null,
  from: from,
  key: key,
  joiners: [from, ActorId.parse('teams:bot')!],
)!;

/// One translated event of each case, each read back as itself.
final translatedEvents = <AdmissibleEvent>[
  said,
  MessageChanged(
    addressInExternalSystem: addressInExternalSystem,
    containingAddress: containingAddress,
    addressedTo: bot,
    postEndpoint: postEndpoint,
    from: from,
    key: key,
    message: message,
    change: Edited(text: ReceivedText.withBadCharactersReplaced('hello')),
  ),
  MessageChanged(
    addressInExternalSystem: addressInExternalSystem,
    containingAddress: null,
    addressedTo: null,
    postEndpoint: null,
    from: null,
    key: key,
    message: message,
    change: const Deleted(),
  ),
  joined,
  judged(correction),
  PersonChoseCallSettings(
    addressInExternalSystem: addressInExternalSystem,
    containingAddress: containingAddress,
    addressedTo: bot,
    postEndpoint: postEndpoint,
    from: from,
    key: key,
    on: message,
    settings: ModelAndAccount(
      account: Account.parse('cam-chatgpt')!,
      model: ModelName.parse('gpt-6.2-sol')!,
    ),
    effort: Effort.high,
    how: const ChosenInDialog(),
  ),
];

final closeAsked = PersonAskedToCloseTrajectory(
  addressInExternalSystem: addressInExternalSystem,
  containingAddress: containingAddress,
  addressedTo: bot,
  postEndpoint: postEndpoint,
  from: from,
  key: EventKey.parse('invoke:1')!,
  message: message,
  trajectory: TrajectoryId.parse(_c)!,
);

final makeup = JsonObject.of({'tools': 'all'});

SaidStartsTrajectory _saidStarts(MissionPlacement mission, DecidedBy by) =>
    SaidStartsTrajectory(
      event,
      by: by,
      translatedEvent: said,
      mission: mission,
      trajectoryMakeup: makeup,
    );

SaidOnTrajectory _saidOn(
  TrajectoryId trajectory,
  DecidedBy by, {
  bool startsTurn = true,
}) => SaidOnTrajectory(
  event,
  by: by,
  translatedEvent: said,
  trajectory: trajectory,
  startsTurn: startsTurn,
);

/// The post a verdict judges, by the id its server gave it.
final judgedPost = ServerAssignedMessageId.parse('card-1')!;

/// A proposed correction, whose input is what the person typed.
final correction = ProposedCorrectionVerdict({
  InputFieldId.parse('note')!: ReceivedText.withBadCharactersReplaced(
    'typed-by-the-person',
  ),
});

/// A verdict on [judgedPost], as [verdict].
ShownMessageJudged judged(VerdictOnShownMessage verdict) => ShownMessageJudged(
  addressInExternalSystem: addressInExternalSystem,
  containingAddress: containingAddress,
  addressedTo: bot,
  postEndpoint: postEndpoint,
  from: from,
  key: key,
  to: judgedPost,
  verdict: verdict,
);

/// The mission and trajectory [everyDecision]'s decisions name.
final everyDecisionMission = MissionId.parse(_b)!;
final everyDecisionTrajectory = TrajectoryId.parse(_c)!;

/// One decision of every case the docking station writes, decided [by].
List<AdmissionDecision> everyDecision(DecidedBy by) {
  final mission = everyDecisionMission;
  final trajectory = everyDecisionTrajectory;
  return [
    _saidOn(trajectory, by),
    _saidOn(trajectory, by, startsTurn: false),
    _saidStarts(InMission(mission), by),
    _saidStarts(const StartsMission(), by),
    for (final translatedEvent in translatedEvents)
      if (translatedEvent case final EventAboutEarlierMessage about)
        EventAboutEarlierMessageOnTrajectory(
          event,
          by: by,
          translatedEvent: about,
          trajectory: trajectory,
        ),
    for (final verdict in [
      const ApprovedVerdict(),
      const HeldOffVerdict(),
      correction,
    ])
      ShownMessageJudgedOnTrajectory(
        event,
        by: by,
        translatedEvent: judged(verdict),
        trajectory: trajectory,
      ),
    JoinIntoMission(event, by: by, translatedEvent: joined, mission: mission),
    JoinStartsMission(
      event,
      by: by,
      translatedEvent: joined,
      trajectoryMakeup: makeup,
    ),
    MissionEnded(event, by: by, mission: mission),
    TrajectoryClosedBecausePersonAsked(
      event,
      by: by,
      translatedEvent: closeAsked,
      trajectory: trajectory,
      mission: mission,
    ),
    TrajectoryClosedByOperator(
      trajectory: trajectory,
      mission: mission,
      operator: OperatorName.parse('nick')!,
      reason: 'clearing test trajectories',
    ),
    CloseAskedForTrajectoryNotOpenAtAddress(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
    ),
    RelayedEventUnreadable(event, by: by),
    DuplicateEvent(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
      of: event,
    ),
    AddressNotAdmittedToMission(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
    ),
    SaidStartsNoTurn(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
    ),
    JudgedMessageHasNoTrajectory(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
    ),
    SettingsChoiceHasNoTrajectory(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
    ),
    ChangeToUnadmittedMessage(
      event,
      by: by,
      addressInExternalSystem: addressInExternalSystem,
      key: key,
      message: message,
    ),
  ];
}

String _text((Kind, Uint8List) entry) => utf8.decode(entry.$2);

void main() {
  group('the kind of conversation something said was in', () {
    test('every kind reads back as itself', () {
      for (final kind in ConversationKind.values) {
        expect(
          _readBack(saidWith(conversationKind: kind)).conversationKind,
          kind,
        );
      }
    });
    _refusedWhenMissingOr('conversationKind', ['channel', '', 1, null]);
  });

  group('whether something said is for the agent', () {
    test('every value reads back as itself, and has its own wire name', () {
      expect({
        for (final value in WhetherForTheAgent.values) value.wire,
      }, hasLength(WhetherForTheAgent.values.length));
      for (final value in WhetherForTheAgent.values) {
        expect(_readBack(saidWith(forTheAgent: value)).forTheAgent, value);
      }
    });
    _refusedWhenMissingOr('forTheAgent', ['mentioned', '', true, null]);
  });

  group('whether a person or a bot said something', () {
    test('every value reads back as itself, and has its own wire name', () {
      expect({
        for (final value in WhetherSaidByAPerson.values) value.wire,
      }, hasLength(WhetherSaidByAPerson.values.length));
      for (final value in WhetherSaidByAPerson.values) {
        expect(_readBack(saidWith(byAPerson: value)).byAPerson, value);
      }
    });
    _refusedWhenMissingOr('byAPerson', ['bot', 'person', '', true, null]);
  });

  test('an admission that starts a mission and its first trajectory', () {
    final entry = encodeDecision(
      _saidStarts(const StartsMission(), DecidedBy.rules),
    );
    expect(entry.$1, DockingStationEntryKind.eventAdmittedToMission);
    expect(
      _text(entry),
      '{"decisionFormat":5,'
      '"event":"$_a","by":"rules","translatedEvent":{'
      '"addressInExternalSystem":"teams:19:x;messageid=1",'
      '"addressedTo":"teams:t/bot:app","byAPerson":"said-by-a-person",'
      '"case":"message-said","containingAddress":"teams:19:x",'
      '"conversationKind":"group-chat","forTheAgent":"mentions-the-agent",'
      '"key":"message:1","node":{"author":"teams:t/p","shape":"UserSaid",'
      '"source":"19:x;messageid=1|1","text":"hi"},'
      '"postEndpoint":{"pinned":{"conversation":"19:x",'
      '"serviceUrl":"https://smba.trafficmanager.net/amer/"},'
      '"platform":"teams"}},'
      '"startsTrajectory":true,"startsMission":true,'
      '"trajectoryMakeup":{"tools":"all"},"startsTurn":true}',
    );
  });

  test('a start entry holds its post endpoint once, in its translated '
      'event, and a second copy beside it is refused', () {
    Map<String, Object?> json(EventAdmittedToMission decision) =>
        jsonDecode(utf8.decode(encodeDecision(decision).$2))
            as Map<String, Object?>;
    EventAdmittedToMission? read(Map<String, Object?> json) => decodeDecision(
      DockingStationEntryKind.eventAdmittedToMission,
      Uint8List.fromList(utf8.encode(jsonEncode(json))),
    ) as EventAdmittedToMission?;
    final starts = _saidStarts(const StartsMission(), DecidedBy.rules);
    final onTrajectory = _saidOn(TrajectoryId.parse(_c)!, DecidedBy.rules);
    expect(starts.postEndpoint, postEndpoint);
    expect(onTrajectory.postEndpoint, isNull);
    expect(json(starts).containsKey('postEndpoint'), isFalse);
    expect(json(onTrajectory).containsKey('postEndpoint'), isFalse);
    expect(read(json(starts))?.postEndpoint, postEndpoint);

    final elsewhere = encodePostEndpoint(
      PostEndpoint.of(PlatformName.parse('teams')!, {
        PinName.parse('serviceUrl')!: 'https://elsewhere.example.com/',
        PinName.parse('conversation')!: '19:x',
      })!,
    );
    for (final bad in [
      // The copy format 1 wrote beside the translated event, agreeing or not.
      json(starts)..['postEndpoint'] = encodePostEndpoint(postEndpoint),
      json(starts)..['postEndpoint'] = elsewhere,
      json(onTrajectory)..['postEndpoint'] = encodePostEndpoint(postEndpoint),
    ]) {
      expect(read(bad), isNull, reason: '$bad');
    }
  });

  test('a post endpoint with an extra field, or with no pins, is '
      'refused', () {
    final good = encodePostEndpoint(postEndpoint);
    for (final endpoint in [
      good.withFields({'extra': 1}),
      good.withFields({'pinned': <String, Object?>{}}),
    ]) {
      final entry = jsonDecode(
        utf8.decode(
          encodeDecision(_saidStarts(const StartsMission(), DecidedBy.rules))
              .$2,
        ),
      ) as Map<String, Object?>;
      (entry['translatedEvent']! as Map<String, Object?>)['postEndpoint'] =
          endpoint;
      expect(
        decodeDecision(
          DockingStationEntryKind.eventAdmittedToMission,
          Uint8List.fromList(utf8.encode(jsonEncode(entry))),
        ),
        isNull,
        reason: '$endpoint',
      );
    }
  });

  test(
    'an entry naming a field twice is refused, even with the same value',
    () {
      final (kind, body) = encodeDecision(
        _saidStarts(const StartsMission(), DecidedBy.rules),
      );
      final text = utf8.decode(body);
      final MapEntry(:key, :value) =
          (jsonDecode(text) as Map<String, Object?>).entries.first;
      final twice = text.replaceFirst(
        '{',
        '{${jsonEncode(key)}:${jsonEncode(value)},',
      );
      expect(decodeDecision(kind, body), isNotNull);
      expect(
        decodeDecision(kind, Uint8List.fromList(utf8.encode(twice))),
        isNull,
      );
    },
  );

  test('a close names the trajectory it closes, and one that names none is '
      'refused', () {
    final json = encodeTranslatedEvent(closeAsked).asUncheckedMap();
    expect(json['trajectory'], _c);
    expect(
      (decodeTranslatedEvent(
        JsonObject.of(json),
      ) as PersonAskedToCloseTrajectory).trajectory,
      TrajectoryId.parse(_c),
    );
    for (final bad in [
      {...json}..remove('trajectory'),
      {...json, 'trajectory': 'not-a-trajectory'},
    ]) {
      expect(
        () => decodeTranslatedEvent(JsonObject.of(bad)),
        throwsFormatException,
        reason: '$bad',
      );
    }
  });

  test('a duplicate', () {
    final entry = encodeDecision(
      DuplicateEvent(
        event,
        by: DecidedBy.rules,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
        of: ObjectId.parse(_b)!,
      ),
    );
    expect(entry.$1, DockingStationEntryKind.eventNotAdmittedToMission);
    expect(
      _text(entry),
      '{"decisionFormat":5,"event":"$_a","by":"rules","why":"duplicate-event",'
      '"addressInExternalSystem":"teams:19:x;messageid=1","key":"message:1",'
      '"of":"$_b"}',
    );
  });

  test('a close by an operator names no event and was decided by a person', () {
    final entry = encodeDecision(
      TrajectoryClosedByOperator(
        trajectory: TrajectoryId.parse(_c)!,
        mission: MissionId.parse(_b)!,
        operator: OperatorName.parse('nick')!,
        reason: 'clearing test trajectories',
      ),
    );
    expect(entry.$1, DockingStationEntryKind.trajectoryClosed);
    expect(
      _text(entry),
      '{"decisionFormat":5,"by":"person","trajectory":"$_c","mission":"$_b",'
      '"operator":"nick","reason":"clearing test trajectories"}',
    );
    expect(
      () => TrajectoryClosedByOperator(
        trajectory: TrajectoryId.parse(_c)!,
        mission: MissionId.parse(_b)!,
        operator: OperatorName.parse('nick')!,
        reason: '  ',
      ),
      throwsArgumentError,
    );
    expect([
      for (final s in ['nick', '_ops', 'a-b_1']) OperatorName.parse(s),
    ], everyElement(isNotNull));
    expect([
      for (final s in ['', 'Nick', '1nick', 'ni ck', 'a' * 33])
        OperatorName.parse(s),
    ], everyElement(isNull));
  });

  // A round trip can't catch a renamed word, since the writer and the
  // reader rename together. These are the words already promised to
  // infra's sender rows, trajectory_runner and the flight director.
  test('the logbook words are the ones promised to their readers', () {
    expect(DockingStationEntryKind.decisions.map((kind) => kind.name), {
      'event-admitted-to-mission',
      'event-not-admitted-to-mission',
      'mission-ended',
      'trajectory-closed',
    });
    String why(EventNotAdmittedToMission decision) =>
        (jsonDecode(_text(encodeDecision(decision))) as Map)['why'] as String;
    expect(
      [
        why(RelayedEventUnreadable(event, by: DecidedBy.rules)),
        for (final decline in [
          AddressNotAdmittedToMission.new,
          SaidStartsNoTurn.new,
          JudgedMessageHasNoTrajectory.new,
          SettingsChoiceHasNoTrajectory.new,
          CloseAskedForTrajectoryNotOpenAtAddress.new,
        ])
          why(
            decline(
              event,
              by: DecidedBy.rules,
              addressInExternalSystem: addressInExternalSystem,
              key: key,
            ),
          ),
      ],
      [
        'relayed-event-unreadable',
        'address-not-admitted-to-mission',
        'said-starts-no-turn',
        'judged-message-has-no-trajectory',
        'settings-choice-has-no-trajectory',
        'close-asked-for-trajectory-not-open-at-address',
      ],
    );
    expect(
      encodeTranslatedEvent(closeAsked).string('case'),
      'person-asked-to-close-trajectory',
    );
    expect([
      for (final translatedEvent in translatedEvents)
        encodeTranslatedEvent(translatedEvent).asUncheckedMap(),
    ], everyElement(contains('addressInExternalSystem')));
    expect(
      [
        for (final translatedEvent in translatedEvents)
          encodeTranslatedEvent(translatedEvent).string('case'),
      ],
      [
        'message-said',
        'message-changed',
        'message-changed',
        'actors-joined-address',
        'shown-message-judged',
        'person-chose-call-settings',
      ],
    );
    expect(
      encodeTranslatedEvent(said).string('containingAddress'),
      'teams:19:x',
    );
    expect(
      encodeTranslatedEvent(said).string('addressedTo'),
      'teams:t/bot:app',
    );
  });

  test('every case reads back as what was written, whoever decided it', () {
    for (final by in DecidedBy.values) {
      for (final decision in everyDecision(by)) {
        final (kind, body) = encodeDecision(decision);
        final back = decodeDecision(kind, body);
        expect(back, isNotNull, reason: utf8.decode(body));
        expect(back.runtimeType, decision.runtimeType);
        expect(_text(encodeDecision(back!)), utf8.decode(body));
      }
    }
  });

  test('anything else reads as null', () {
    Uint8List bytes(Map<String, Object?> json) =>
        Uint8List.fromList(utf8.encode(jsonEncode(json)));
    final translatedEvent = {
      'case': 'message-said',
      'addressInExternalSystem': 'teams:c',
      'key': 'k',
      'node': {
        'shape': 'UserSaid',
        'author': 'teams:p',
        'source': 'c|1',
        'text': 'hi',
      },
      'conversationKind': 'not-known',
      'forTheAgent': 'not-known',
      'byAPerson': 'not-known',
    };
    final good = {
      'decisionFormat': 5,
      'event': _a,
      'by': 'rules',
      'translatedEvent': translatedEvent,
      'trajectory': _c,
      'startsTurn': true,
    };
    expect(
      decodeDecision(
        DockingStationEntryKind.eventAdmittedToMission,
        bytes(good),
      ),
      isNotNull,
    );
    expect(
      decodeDecision(
        DockingStationEntryKind.eventAdmittedToMission,
        bytes({...good, 'startsTurn': false}),
      ),
      isNotNull,
    );
    final (joinKind, joinBody) = encodeDecision(
      JoinIntoMission(
        event,
        by: DecidedBy.rules,
        translatedEvent: joined,
        mission: MissionId.parse(_b)!,
      ),
    );
    final join = jsonDecode(utf8.decode(joinBody)) as Map<String, Object?>;
    expect(decodeDecision(joinKind, bytes(join)), isNotNull);
    final closeAskedJson = encodeTranslatedEvent(closeAsked).asUncheckedMap();
    final closed = {
      'decisionFormat': 5,
      'event': _a,
      'by': 'rules',
      'translatedEvent': closeAskedJson,
      'trajectory': _c,
      'mission': _b,
    };
    final byOperator = {
      'decisionFormat': 5,
      'by': 'person',
      'trajectory': _c,
      'mission': _b,
      'operator': 'nick',
      'reason': 'stuck loop',
    };
    final bad = <(Kind, Map<String, Object?>)>[
      // Something said must say whether it starts a turn, as a bool.
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good}..remove('startsTurn'),
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good, 'startsTurn': 'yes'},
      ),
      // Nothing but something said says it.
      (joinKind, {...join, 'startsTurn': true}),
      (DockingStationEntryKind.eventNotAdmittedToMission, good),
      (DockingStationEntryKind.eventAdmittedToMission, {...good, 'extra': 1}),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good}..remove('translatedEvent'),
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good, 'translatedEvent': 'message-said'},
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {...translatedEvent, 'extra': 1},
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {...translatedEvent}..remove('key'),
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {...translatedEvent, 'case': 'x'},
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {...translatedEvent, 'from': 'teams:p'},
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {...translatedEvent, 'containingAddress': null},
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {...translatedEvent, 'addressedTo': null},
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {
            ...translatedEvent,
            'addressedTo': 'not an actor',
          },
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {
            ...translatedEvent,
            'node': {'shape': 'Edited', 'text': 'hi'},
          },
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {
            'case': 'actors-joined-address',
            'addressInExternalSystem': 'teams:c',
            'key': 'k',
            'joiners': <String>[],
          },
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {
          ...good,
          'translatedEvent': {
            'case': 'shown-message-judged',
            'addressInExternalSystem': 'teams:c',
            'key': 'k',
            'to': 'c|1',
            'verdict': {'shape': 'ApprovedVerdict'},
          },
        },
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good, 'addressInExternalSystem': 'teams:c'},
      ),
      (DockingStationEntryKind.eventAdmittedToMission, {...good}..remove('by')),
      (DockingStationEntryKind.eventAdmittedToMission, {...good, 'by': 'nick'}),
      (DockingStationEntryKind.eventAdmittedToMission, {...good, 'by': null}),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good, 'event': 'nothex'},
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good, 'mission': _b},
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good}
          ..remove('trajectory')
          ..addAll({'mission': _b, 'startsMission': true}),
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good}
          ..remove('trajectory')
          ..addAll({'startsTrajectory': false, 'mission': _b}),
      ),
      (
        DockingStationEntryKind.eventNotAdmittedToMission,
        {
          'event': _a,
          'by': 'rules',
          'why': 'relayed-event-unreadable',
          'key': 'k',
        },
      ),
      (
        DockingStationEntryKind.eventNotAdmittedToMission,
        {'event': _a, 'by': 'rules', 'why': 'never-heard-of-it'},
      ),
      (
        DockingStationEntryKind.eventNotAdmittedToMission,
        {'event': _a, 'why': 'relayed-event-unreadable'},
      ),
      (DockingStationEntryKind.missionEnded, {'event': _a, 'by': 'rules'}),
      (
        DockingStationEntryKind.missionEnded,
        {'event': _a, 'by': 'rules', 'mission': 'x'},
      ),
      (
        DockingStationEntryKind.missionEnded,
        {'event': _a, 'by': 'rules', 'mission': _b, 'why': 'done'},
      ),
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {'event': _a, 'by': 'rules', 'mission': _b},
      ),
      (
        Kind.parse('event')!,
        {'event': _a, 'by': 'rules', 'why': 'relayed-event-unreadable'},
      ),
      // A close is never admitted, and only a close closes a trajectory.
      (
        DockingStationEntryKind.eventAdmittedToMission,
        {...good, 'translatedEvent': closeAskedJson}..remove('startsTurn'),
      ),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...closed, 'translatedEvent': translatedEvent},
      ),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...closed}..remove('mission'),
      ),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...closed, 'startsTurn': true},
      ),
      // A close by an operator is decided by a person, names who and why,
      // and never an event or a translated event.
      (
        DockingStationEntryKind.trajectoryClosed,
        {...byOperator, 'by': 'rules'},
      ),
      (DockingStationEntryKind.trajectoryClosed, {...byOperator, 'event': _a}),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...byOperator, 'translatedEvent': closeAskedJson},
      ),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...byOperator}..remove('reason'),
      ),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...byOperator, 'reason': ' '},
      ),
      (DockingStationEntryKind.trajectoryClosed, {...byOperator, 'reason': 1}),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...byOperator, 'operator': 'Nick'},
      ),
      (
        DockingStationEntryKind.trajectoryClosed,
        {...byOperator}..remove('mission'),
      ),
      (DockingStationEntryKind.trajectoryClosed, {...byOperator, 'extra': 1}),
      (DockingStationEntryKind.missionEnded, {...byOperator}),
    ];
    expect(
      decodeDecision(DockingStationEntryKind.trajectoryClosed, bytes(closed)),
      isNotNull,
    );
    expect(
      decodeDecision(
        DockingStationEntryKind.trajectoryClosed,
        bytes(byOperator),
      ),
      isA<TrajectoryClosedByOperator>(),
    );
    for (final (kind, json) in bad) {
      expect(decodeDecision(kind, bytes(json)), isNull, reason: '$json');
    }
    final starts = {
      ...good,
      'startsTrajectory': true,
      'startsMission': true,
      'trajectoryMakeup': {'tools': 'all'},
    }..remove('trajectory');
    expect(
      decodeDecision(
        DockingStationEntryKind.eventAdmittedToMission,
        bytes(starts),
      ),
      isNotNull,
    );
    for (final json in [
      {
        ...good,
        'trajectoryMakeup': {'tools': 'all'},
      },
      {...starts}..remove('trajectoryMakeup'),
      {...starts, 'trajectoryMakeup': 'all'},
      {...starts, 'trajectoryMakeup': null},
      // Something said that starts no turn starts no trajectory.
      {...starts, 'startsTurn': false},
      // Something said goes on a trajectory or starts one, never into a
      // mission alone.
      {...starts}..remove('startsTrajectory'),
      // Only something said starts a trajectory: never a join, a change or
      // a verdict.
      for (final other in [
        encodeTranslatedEvent(joined),
        for (final about
            in translatedEvents.whereType<EventAboutEarlierMessage>())
          encodeTranslatedEvent(about),
      ]) ...[
        {...starts, 'translatedEvent': other.asUncheckedMap()}
          ..remove('startsTurn'),
        {...starts, 'translatedEvent': other.asUncheckedMap()},
      ],
      // A join goes into a mission, never on a trajectory.
      {
        ...good,
        'translatedEvent': encodeTranslatedEvent(joined).asUncheckedMap(),
      }..remove('startsTurn'),
      // A change or a verdict goes on a trajectory, never into a mission.
      for (final about
          in translatedEvents.whereType<EventAboutEarlierMessage>())
        {
          ...join,
          'translatedEvent': encodeTranslatedEvent(about).asUncheckedMap(),
        },
    ]) {
      expect(
        decodeDecision(
          DockingStationEntryKind.eventAdmittedToMission,
          bytes(json),
        ),
        isNull,
        reason: '$json',
      );
    }
    expect(
      decodeDecision(
        DockingStationEntryKind.eventAdmittedToMission,
        Uint8List.fromList([0xff]),
      ),
      isNull,
    );
  });
}
