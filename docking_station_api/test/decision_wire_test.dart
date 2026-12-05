// The decision entry is a wire contract: whatever reads the logbook reads
// these field names. So this is kept (RULINGS, "Tests prove once": the
// suite keeps wire contracts).
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_annotation_shapes/is_annotation_shapes.dart'
    show ProposedCorrectionVerdict;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        Deleted,
        Edited,
        RepliesUnderWebAddress,
        SourceMessageId,
        UserSaid,
        encodeReplyEndpoint;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_api/is_docking_station_api.dart';
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndSignIn, ModelName, ModelSignInName;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey;
import 'package:is_shapes/is_shapes.dart'
    show ActorId, DecidedBy, MissionId, TrajectoryId;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show AddressPrefix, Origin, PathPrefix;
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
final replyEndpoint = RepliesUnderWebAddress(
  AddressPrefix.of(
    Origin.parse('https://smba.trafficmanager.net')!,
    PathPrefix.parse('/amer/v3/conversations/19:x/activities/')!,
  ),
);

final said = MessageSaid(
  addressInExternalSystem: addressInExternalSystem,
  containingAddress: containingAddress,
  addressedTo: bot,
  replyEndpoint: replyEndpoint,
  key: key,
  node: UserSaid(author: from, source: message, text: 'hi'),
  conversationKind: ConversationKind.groupChat,
  forTheAgent: WhetherForTheAgent.mentionsTheAgent,
);

final joined = ActorsJoinedAddress.of(
  addressInExternalSystem: containingAddress,
  containingAddress: null,
  addressedTo: null,
  replyEndpoint: null,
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
    replyEndpoint: replyEndpoint,
    from: from,
    key: key,
    message: message,
    change: const Edited(text: 'hello'),
  ),
  MessageChanged(
    addressInExternalSystem: addressInExternalSystem,
    containingAddress: null,
    addressedTo: null,
    replyEndpoint: null,
    from: null,
    key: key,
    message: message,
    change: const Deleted(),
  ),
  joined,
  ShownMessageJudged(
    addressInExternalSystem: addressInExternalSystem,
    containingAddress: containingAddress,
    addressedTo: bot,
    replyEndpoint: replyEndpoint,
    from: from,
    key: key,
    to: message,
    verdict: ProposedCorrectionVerdict({'note': 'not yet'}),
  ),
  PersonChoseCallSettings(
    addressInExternalSystem: addressInExternalSystem,
    containingAddress: containingAddress,
    addressedTo: bot,
    replyEndpoint: replyEndpoint,
    from: from,
    key: key,
    on: message,
    settings: ModelAndSignIn(
      signIn: ModelSignInName.parse('cam-chatgpt')!,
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
  replyEndpoint: replyEndpoint,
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
    NoTranslatorForSource(event, by: by),
    TranslatorFoundNothing(event, by: by),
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

const _replyEndpointField =
    '"replyEndpoint":{"case":"under-web-address","addressPrefix":'
    '{"origin":"https://smba.trafficmanager.net",'
    '"pathPrefix":"/amer/v3/conversations/19:x/activities/"}}';

void main() {
  group('the kind of conversation something said was in', () {
    MessageSaid saidIn(ConversationKind kind) => MessageSaid(
      addressInExternalSystem: addressInExternalSystem,
      containingAddress: containingAddress,
      addressedTo: bot,
      replyEndpoint: replyEndpoint,
      key: key,
      node: said.node,
      conversationKind: kind,
      forTheAgent: said.forTheAgent,
    );

    test('every kind reads back as itself', () {
      for (final kind in ConversationKind.values) {
        final read = decodeTranslatedEvent(
          JsonObject.decode(jsonEncode(encodeTranslatedEvent(saidIn(kind)))),
        );
        expect((read as MessageSaid).conversationKind, kind);
      }
    });

    test('an entry written before the field existed reads as not known', () {
      final json = JsonObject.decode(jsonEncode(encodeTranslatedEvent(said)))
          .without(const {'conversationKind'});
      final read = decodeTranslatedEvent(json) as MessageSaid;
      expect(read.conversationKind, ConversationKind.notKnown);
    });

    test('a kind it does not know is refused, not read as not known', () {
      for (final wrong in <Object?>['channel', '', 1, null]) {
        final json = JsonObject.decode(jsonEncode(encodeTranslatedEvent(said)))
            .withFields({'conversationKind': wrong});
        expect(
          () => decodeTranslatedEvent(json),
          throwsA(isA<FormatException>()),
          reason: '$wrong',
        );
      }
    });
  });

  group('whether something said is for the agent', () {
    MessageSaid saidWith(WhetherForTheAgent forTheAgent) => MessageSaid(
      addressInExternalSystem: addressInExternalSystem,
      containingAddress: containingAddress,
      addressedTo: bot,
      replyEndpoint: replyEndpoint,
      key: key,
      node: said.node,
      conversationKind: said.conversationKind,
      forTheAgent: forTheAgent,
    );

    test('every value reads back as itself, and has its own wire name', () {
      expect({
        for (final value in WhetherForTheAgent.values) value.wire,
      }, hasLength(WhetherForTheAgent.values.length));
      for (final forTheAgent in WhetherForTheAgent.values) {
        final read = decodeTranslatedEvent(
          JsonObject.decode(
            jsonEncode(encodeTranslatedEvent(saidWith(forTheAgent))),
          ),
        );
        expect((read as MessageSaid).forTheAgent, forTheAgent);
      }
    });

    test('an entry written before the field existed reads as not known', () {
      final json = JsonObject.decode(jsonEncode(encodeTranslatedEvent(said)))
          .without(const {'forTheAgent'});
      final read = decodeTranslatedEvent(json) as MessageSaid;
      expect(read.forTheAgent, WhetherForTheAgent.notKnown);
    });

    test('a value it does not know is refused, not read as not known', () {
      for (final wrong in <Object?>['mentioned', '', true, null]) {
        final json = JsonObject.decode(jsonEncode(encodeTranslatedEvent(said)))
            .withFields({'forTheAgent': wrong});
        expect(
          () => decodeTranslatedEvent(json),
          throwsA(isA<FormatException>()),
          reason: '$wrong',
        );
      }
    });
  });

  test('an admission that starts a mission and its first trajectory', () {
    final entry = encodeDecision(
      _saidStarts(const StartsMission(), DecidedBy.rules),
    );
    expect(entry.$1, DockingStationEntryKind.eventAdmittedToMission);
    expect(
      _text(entry),
      '{"decisionFormat":2,'
      '"event":"$_a","by":"rules","translatedEvent":{"case":"message-said",'
      '"addressInExternalSystem":"teams:19:x;messageid=1",'
      '"containingAddress":"teams:19:x","addressedTo":"teams:t/bot:app",'
      '$_replyEndpointField,'
      '"key":"message:1","node":{"shape":"UserSaid","author":"teams:t/p",'
      '"source":"19:x;messageid=1|1","text":"hi"},'
      '"conversationKind":"group-chat","forTheAgent":"mentions-the-agent"},'
      '"startsTrajectory":true,"startsMission":true,'
      '"trajectoryMakeup":{"tools":"all"},"startsTurn":true}',
    );
  });

  test('a start entry holds its reply endpoint once, in its translated '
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
    expect(starts.replyEndpoint, replyEndpoint);
    expect(onTrajectory.replyEndpoint, isNull);
    expect(json(starts).containsKey('replyEndpoint'), isFalse);
    expect(json(onTrajectory).containsKey('replyEndpoint'), isFalse);
    expect(read(json(starts))?.replyEndpoint, replyEndpoint);

    final elsewhere = encodeReplyEndpoint(
      RepliesUnderWebAddress(
        AddressPrefix.of(
          Origin.parse('https://elsewhere.example.com')!,
          PathPrefix.parse('/')!,
        ),
      ),
    );
    for (final bad in [
      // The copy format 1 wrote beside the translated event, agreeing or not.
      json(starts)..['replyEndpoint'] = encodeReplyEndpoint(replyEndpoint),
      json(starts)..['replyEndpoint'] = elsewhere,
      json(onTrajectory)
        ..['replyEndpoint'] = encodeReplyEndpoint(replyEndpoint),
    ]) {
      expect(read(bad), isNull, reason: '$bad');
    }
  });

  test('a reply endpoint with an extra field, on it or in its address '
      'prefix, is refused', () {
    final good = encodeReplyEndpoint(replyEndpoint);
    final prefix = good.object('addressPrefix');
    for (final endpoint in [
      good.withFields({'extra': 1}),
      good.withFields({
        'addressPrefix': prefix.withFields({'extra': 1}),
      }),
    ]) {
      final entry = jsonDecode(
        utf8.decode(
          encodeDecision(_saidStarts(const StartsMission(), DecidedBy.rules))
              .$2,
        ),
      ) as Map<String, Object?>;
      (entry['translatedEvent']! as Map<String, Object?>)['replyEndpoint'] =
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
      '{"decisionFormat":2,"event":"$_a","by":"rules","why":"duplicate-event",'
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
      '{"decisionFormat":2,"by":"person","trajectory":"$_c","mission":"$_b",'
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
  // infra's sender rows, trajectory_runner and the airlock.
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
        why(NoTranslatorForSource(event, by: DecidedBy.rules)),
        why(TranslatorFoundNothing(event, by: DecidedBy.rules)),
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
        'no-translator-for-source',
        'translator-found-nothing',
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
    };
    final good = {
      'decisionFormat': 2,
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
      'decisionFormat': 2,
      'event': _a,
      'by': 'rules',
      'translatedEvent': closeAskedJson,
      'trajectory': _c,
      'mission': _b,
    };
    final byOperator = {
      'decisionFormat': 2,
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
          'why': 'no-translator-for-source',
          'key': 'k',
        },
      ),
      (
        DockingStationEntryKind.eventNotAdmittedToMission,
        {'event': _a, 'by': 'rules', 'why': 'never-heard-of-it'},
      ),
      (
        DockingStationEntryKind.eventNotAdmittedToMission,
        {'event': _a, 'why': 'no-translator-for-source'},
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
        {'event': _a, 'by': 'rules', 'why': 'no-translator-for-source'},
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
