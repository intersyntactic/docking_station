// readForTrajectoryFollowers reads the decision wire on its own, apart from
// decodeDecision, so the airlock and the loop launcher never decode a
// translated event. Two readers of one wire can drift apart: this holds them
// together over every case the docking station writes, and holds the narrow
// reader as strict as the full one everywhere outside `translatedEvent`.
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        PinnedBodyFields,
        ReplyEndpoint,
        RepliesThroughDriverToAddress,
        RepliesWithPinnedBodyFields,
        encodeReplyEndpoint;
import 'package:is_docking_station_api/is_docking_station_api.dart';
import 'package:is_docking_station_api/trajectory_followers.dart';
import 'package:is_shapes/is_shapes.dart'
    show DecidedBy, MissionId, TrajectoryId;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show Origin, WebPath;
import 'package:test/test.dart';

import 'decision_wire_test.dart'
    show
        everyDecision,
        everyDecisionMission,
        everyDecisionTrajectory,
        event,
        rules,
        said;

final _b = 'b' * 64, _c = 'c' * 64;

/// [decision] as the logbook holds it: the header its ids are hashed with,
/// then its body.
Uint8List _entry(AdmissionDecision decision, {String previous = '-'}) {
  final (kind, body) = encodeDecision(decision);
  return Uint8List.fromList([...utf8.encode('$kind\n$previous\n'), ...body]);
}

Uint8List _raw(String kind, Map<String, Object?> json) =>
    Uint8List.fromList(utf8.encode('$kind\n-\n${jsonEncode(json)}'));

DecisionReadForTrajectoryFollowers<JsonObject> _read(Uint8List entry) =>
    readForTrajectoryFollowers(entry, rules: JsonObject.parse);

void main() {
  test('names the four kinds DecisionEntryKind does', () {
    expect(
      {for (final k in DecisionKindForTrajectoryFollowers.values) k.wire},
      {for (final k in DecisionEntryKind.all) k.name},
    );
  });

  test('reads every decision the docking station writes as its case, and '
      'agrees with decodeDecision on what it reads', () {
    for (final by in DecidedBy.values) {
      for (final decision in everyDecision(by)) {
        final entry = _entry(decision);
        final (kind, body) = encodeDecision(decision);
        final full = decodeDecision(kind, body)!;
        final narrow = _read(entry);
        final reason = utf8.decode(body);
        switch (full) {
          case EventAdmittedToMission(
            :final placement,
            event: final admitted,
            by: final decidedBy,
          ):
            switch (placement) {
              case OnTrajectory(:final trajectory):
                final on = narrow as EventGoesOnTrajectory<JsonObject>;
                expect(on.trajectory, trajectory, reason: reason);
                expect(on.event, admitted);
                expect(on.by, decidedBy);
              case IntoMission(mission: final into):
                final joins = narrow as EventJoinsMission<JsonObject>;
                expect(joins.mission, switch (into) {
                  InMission(:final mission) => mission,
                  StartsMission() => MissionId.of(entry),
                }, reason: reason);
                expect(joins.event, admitted);
              case StartsTrajectory(mission: final into):
                final starts = narrow as TrajectoryStarts<JsonObject>;
                expect(starts.event, admitted);
                expect(starts.by, decidedBy);
                expect(starts.trajectory, TrajectoryId.of(entry));
                expect(starts.mission, switch (into) {
                  InMission(:final mission) => mission,
                  StartsMission() => MissionId.of(entry),
                });
                expect(
                  starts.rules.asUncheckedMap(),
                  full.rules!.asUncheckedMap(),
                );
                expect(starts.replyEndpoint, full.replyEndpoint);
                expect(starts.replyEndpoint, isNotNull);
            }
          case EventNotAdmittedToMission():
            expect(
              narrow,
              isA<EventNotAdmittedRead<JsonObject>>(),
              reason: reason,
            );
          case MissionEnded(:final mission):
            expect((narrow as MissionEndedRead).mission, mission);
          case TrajectoryClosed(:final trajectory, :final mission):
            final closed = narrow as TrajectoryClosedRead;
            expect(closed.trajectory, trajectory, reason: reason);
            expect(closed.mission, mission);
        }
      }
    }
    // The list covers every case the reader returns for a decision.
    final seen = {
      for (final decision in everyDecision(DecidedBy.rules))
        _read(_entry(decision)).runtimeType,
    };
    expect(seen, {
      TrajectoryStarts<JsonObject>,
      EventGoesOnTrajectory<JsonObject>,
      EventJoinsMission<JsonObject>,
      EventNotAdmittedRead<JsonObject>,
      MissionEndedRead<JsonObject>,
      TrajectoryClosedRead<JsonObject>,
    });
    expect(everyDecisionMission, MissionId.parse(_b));
    expect(everyDecisionTrajectory, TrajectoryId.parse(_c));
  });

  test('both readers read an entry in format 1 or with no format, and '
      'refuse every other format, in every kind', () {
    for (final decision in everyDecision(DecidedBy.rules)) {
      final (kind, body) = encodeDecision(decision);
      final written = jsonDecode(
        utf8.decode(body),
      ) as Map<String, Object?>; // cast-ok: test
      expect(written['decisionFormat'], 1);
      bool bothRead(Map<String, Object?> json) {
        final full = decodeDecision(
          kind,
          Uint8List.fromList(utf8.encode(jsonEncode(json))),
        );
        final narrow = _read(_raw(kind.name, json));
        expect(
          narrow is! UnreadableForTrajectoryFollowers,
          full != null,
          reason: 'the two readers disagree on $json',
        );
        return full != null;
      }

      expect(bothRead(written), isTrue);
      expect(bothRead({...written}..remove('decisionFormat')), isTrue);
      for (final other in <Object?>[0, 2, '1', 1.5, null]) {
        expect(
          bothRead({...written, 'decisionFormat': other}),
          isFalse,
          reason: '$other',
        );
      }
    }
  });

  EventAdmittedToMission startsWith(ReplyEndpoint endpoint) =>
      EventAdmittedToMission(
        event,
        by: DecidedBy.rules,
        translatedEvent: MessageSaid(
          addressInExternalSystem: said.addressInExternalSystem,
          containingAddress: said.containingAddress,
          addressedTo: said.addressedTo,
          replyEndpoint: endpoint,
          key: said.key,
          node: said.node,
          conversationKind: said.conversationKind,
          forTheAgent: said.forTheAgent,
        ),
        placement: const StartsTrajectory(StartsMission()),
        rules: rules,
        startsTurn: true,
      );

  RepliesWithPinnedBodyFields pinned(
    String origin,
    String path,
    Map<String, String> fields, {
    Set<String> mustBeAbsent = const {},
  }) => RepliesWithPinnedBodyFields.at(
    origin: Origin.parse(origin)!,
    path: WebPath.parse(path)!,
    pinned: PinnedBodyFields.of(fields, mustBeAbsent: mustBeAbsent)!,
  )!;

  test('reads an endpoint with pinned body fields, or through a driver, as '
      'decodeDecision does', () {
    for (final endpoint in <ReplyEndpoint>[
      RepliesThroughDriverToAddress(
        AddressInExternalSystem.parse('whatsapp-group:120363@g.us')!,
      ),
      pinned('https://graph.facebook.com', '/v27.0/106540352242922/messages', {
        'messaging_product': 'whatsapp',
        'recipient_type': 'individual',
        'to': '61400000000',
      }),
      pinned('https://slack.com', '/api/chat.postMessage', {
        'channel': 'C0123ABCD',
        'thread_ts': '1700000000.000100',
      }),
    ]) {
      final decision = startsWith(endpoint);
      final full =
          decodeDecision(
                DecisionEntryKind.eventAdmittedToMission,
                encodeDecision(decision).$2,
              )!
              as EventAdmittedToMission;
      final narrow = _read(_entry(decision)) as TrajectoryStarts;
      expect(full.replyEndpoint, endpoint);
      expect(narrow.replyEndpoint, endpoint);
    }
  });

  test('a decision recorded with a Slack endpoint as 0.9 wrote it still '
      'reads, in both readers, as its pinned fields', () {
    // The endpoint exactly as is_conversation_vocabulary 0.1 wrote it, in
    // both places an admission carries it, threaded and not. The service
    // replays its own decisions at start and stops on one it can't read.
    final cases = <Map<String, Object?>, RepliesWithPinnedBodyFields>{
      {
        'case': 'in-slack-conversation',
        'origin': 'https://slack.com',
        'channel': 'C0123ABCD',
        'thread': '1700000000.000100',
      }: pinned('https://slack.com', '/api/chat.postMessage', {
        'channel': 'C0123ABCD',
        'thread_ts': '1700000000.000100',
      }),
      // Sent at the conversation's top level, so a reply may not pick a
      // thread.
      {
        'case': 'in-slack-conversation',
        'origin': 'https://slack.com',
        'channel': 'D0123ABCD',
      }: pinned(
        'https://slack.com',
        '/api/chat.postMessage',
        {'channel': 'D0123ABCD'},
        mustBeAbsent: {'thread_ts'},
      ),
    };
    final written = startsWith(
      pinned('https://slack.com', '/api/chat.postMessage', {'channel': 'x'}),
    );
    for (final MapEntry(key: asFirstWritten, value: meant) in cases.entries) {
      final json = jsonDecode(utf8.decode(encodeDecision(written).$2));
      if (json case {
        'translatedEvent': final Map<String, Object?> translatedEvent,
      }) {
        translatedEvent['replyEndpoint'] = asFirstWritten;
      }
      if (json case final Map<String, Object?> top) {
        top['replyEndpoint'] = asFirstWritten;
      }
      final body = Uint8List.fromList(utf8.encode(jsonEncode(json)));
      final full = decodeDecision(
        DecisionEntryKind.eventAdmittedToMission,
        body,
      ) as EventAdmittedToMission?;
      expect(full?.replyEndpoint, meant);
      final entry = Uint8List.fromList([
        ...utf8.encode('${DecisionEntryKind.eventAdmittedToMission}\n-\n'),
        ...body,
      ]);
      expect((_read(entry) as TrajectoryStarts).replyEndpoint, meant);
      // Written back, it takes the new form.
      expect(
        encodeReplyEndpoint(full!.replyEndpoint!).raw('case'),
        'with-pinned-body-fields',
      );
    }
  });

  test('a trajectory is named by the whole entry, header included', () {
    final decision = EventAdmittedToMission(
      event,
      by: DecidedBy.rules,
      translatedEvent: said,
      placement: const StartsTrajectory(StartsMission()),
      rules: rules,
      startsTurn: true,
    );
    final a = _read(_entry(decision)) as TrajectoryStarts;
    final b = _read(_entry(decision, previous: _b)) as TrajectoryStarts;
    expect(a.trajectory, isNot(b.trajectory));
  });

  test('a kind the docking station never writes is not a decision', () {
    for (final kind in ['teams-event', 'rules-version', 'x']) {
      expect(_read(_raw(kind, {})), isA<NotADecision<JsonObject>>());
    }
  });

  test('anything else is unreadable', () {
    final good = {
      'event': 'a' * 64,
      'by': 'rules',
      'translatedEvent': {'case': 'message-said', 'node': 'never decoded'},
      'startsTrajectory': true,
      'startsMission': true,
      'rules': {'tools': 'all'},
      'startsTurn': true,
    };
    expect(
      _read(_raw('event-admitted-to-mission', good)),
      isA<TrajectoryStarts<JsonObject>>(),
    );
    final under = {...good, 'trajectory': _c}
      ..remove('startsTrajectory')
      ..remove('startsMission')
      ..remove('rules');
    expect(
      _read(_raw('event-admitted-to-mission', under)),
      isA<EventGoesOnTrajectory<JsonObject>>(),
    );
    final ended = {'event': 'a' * 64, 'by': 'rules', 'mission': _b};
    final closed = {
      'event': 'a' * 64,
      'by': 'person',
      'translatedEvent': {'case': 'person-asked-to-close-trajectory'},
      'trajectory': _c,
      'mission': _b,
    };
    final closedByOperator = {
      'by': 'person',
      'trajectory': _c,
      'mission': _b,
      'operator': 'nick',
      'reason': 'stalled',
    };
    expect(
      _read(_raw('trajectory-closed', closed)),
      isA<TrajectoryClosedRead<JsonObject>>(),
    );
    expect(
      _read(_raw('trajectory-closed', closedByOperator)),
      isA<TrajectoryClosedRead<JsonObject>>(),
    );

    final bad = <Uint8List>[
      Uint8List.fromList(utf8.encode('event-admitted-to-mission')),
      _raw('event-admitted-to-mission', {...good, 'extra': 1}),
      _raw('event-admitted-to-mission', {...good, 'event': 'x'}),
      _raw('event-admitted-to-mission', {...good, 'by': 'nobody'}),
      _raw('event-admitted-to-mission', {
        ...good,
        'translatedEvent': 'message-said',
      }),
      _raw('event-admitted-to-mission', {
        ...good,
        'translatedEvent': <String, Object?>{},
      }),
      _raw('event-admitted-to-mission', {...good}..remove('rules')),
      _raw('event-admitted-to-mission', {...good, 'rules': 'all'}),
      _raw('event-admitted-to-mission', {
        ...under,
        'rules': {'tools': 'all'},
      }),
      _raw('event-admitted-to-mission', {...good}..remove('startsTurn')),
      _raw('event-admitted-to-mission', {...good, 'startsTurn': 'yes'}),
      _raw('event-admitted-to-mission', {...good, 'startsTurn': false}),
      _raw('event-admitted-to-mission', {
        ...good,
        'translatedEvent': {'case': 'actors-joined-address'},
      }),
      _raw('event-admitted-to-mission', {...good, 'mission': _b}),
      _raw('event-admitted-to-mission', {...good, 'startsTrajectory': 1}),
      _raw('event-admitted-to-mission', {...under, 'trajectory': 'x'}),
      Uint8List.fromList([
        ...utf8.encode('event-admitted-to-mission\n-\n'),
        0xff,
      ]),
      _raw('event-not-admitted-to-mission', {...good, 'event': 'x'}),
      _raw('mission-ended', {...ended, 'extra': 1}),
      _raw('mission-ended', {...ended, 'mission': 'x'}),
      _raw('mission-ended', {...ended}..remove('mission')),
      _raw('trajectory-closed', {...closed, 'extra': 1}),
      _raw('trajectory-closed', {...closed, 'trajectory': 'x'}),
      _raw('trajectory-closed', {
        ...closed,
        'translatedEvent': {'case': 'message-said'},
      }),
      _raw('trajectory-closed', {...closedByOperator, 'by': 'rules'}),
      _raw('trajectory-closed', {...closedByOperator, 'reason': ' '}),
      _raw('trajectory-closed', {...closedByOperator, 'operator': 'Nick!'}),
      _raw('trajectory-closed', {...closedByOperator, 'extra': 1}),
    ];
    for (final entry in bad) {
      expect(
        _read(entry),
        isA<UnreadableForTrajectoryFollowers<JsonObject>>(),
        reason: utf8.decode(entry, allowMalformed: true),
      );
    }
  });
}
