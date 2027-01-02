// readForTrajectoryFollowers reads the decision wire on its own, apart from
// decodeDecision, so the flight director and the trajectory runner never decode
// a translated event. Two readers of one wire can drift apart: this holds them
// together over every case the docking station writes, and holds the narrow
// reader as strict as the full one everywhere outside `translatedEvent`.
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show CardButton, PinName, PlatformName, PostEndpoint, encodePostEndpoint;

import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_docking_station_entries/trajectory_followers.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show DecidedBy, EntryId, MissionId, TrajectoryId;
import 'package:test/test.dart';

import 'decision_wire_test.dart'
    show
        everyDecision,
        everyDecisionMission,
        everyDecisionTrajectory,
        event,
        joined,
        judged,
        makeup,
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

/// A decision entry of [kind] in the format the docking station writes.
Uint8List _decision(String kind, Map<String, Object?> json) =>
    _raw(kind, {'decisionFormat': 5, ...json});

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
  test('names the four decision kinds DockingStationEntryKind does, its rules '
      'version and its settings choice', () {
    expect(
      {for (final k in DecisionKindForTrajectoryFollowers.values) k.wire},
      {
        for (final k in DockingStationEntryKind.decisions) k.name,
        DockingStationEntryKind.rulesVersion.name,
        DockingStationEntryKind.callSettingsChosen.name,
      },
    );
    expect(
      DockingStationEntryKind.decisions,
      isNot(contains(DockingStationEntryKind.rulesVersion)),
    );
    expect(
      DockingStationEntryKind.decisions,
      isNot(contains(DockingStationEntryKind.callSettingsChosen)),
    );
  });

  test('reads every decision the docking station writes as its case, and '
      'agrees with decodeDecision on what it reads', () {
    for (final by in DecidedBy.values) {
      for (final decision in everyDecision(by)) {
        final entry = _entry(decision);
        // The id the logbook gives an entry is the hash of its bytes.
        final id = EntryId.parse(ObjectId.of(entry).hex)!;
        final (kind, body) = encodeDecision(decision);
        final full = decodeDecision(kind, body)!;
        final narrow = _read(entry);
        final reason = utf8.decode(body);
        switch (full) {
          case SaidOnTrajectory(:final trajectory, :final event) ||
              EventAboutEarlierMessageOnTrajectory(
                :final trajectory,
                :final event,
              ):
            final on = narrow as EventGoesOnTrajectory<JsonObject, JsonObject>;
            expect(on.trajectory, trajectory, reason: reason);
            expect(on.event, event);
            expect(on.by, full.by);
          case ShownMessageJudgedOnTrajectory(
            :final trajectory,
            :final event,
            :final translatedEvent,
          ):
            final verdict =
                narrow as VerdictGoesOnTrajectory<JsonObject, JsonObject>;
            expect(verdict.trajectory, trajectory, reason: reason);
            expect(verdict.event, event);
            expect(verdict.by, full.by);
            expect(verdict.from, translatedEvent.from);
            expect(verdict.to, translatedEvent.to);
            expect(
              verdict.approvalCardSecretSha256,
              translatedEvent.approvalCardSecretSha256,
            );
            expect(
              verdict.verdict.shape,
              translatedEvent.verdict.toJson().raw('shape'),
            );
          case JoinAdmitted():
            final joins = narrow as EventJoinsMission<JsonObject, JsonObject>;
            expect(joins.mission, switch (full) {
              JoinIntoMission(:final mission) => mission,
              JoinStartsMission() => MissionId.startedBy(id),
            }, reason: reason);
            expect(joins.event, full.event);
            expect(joins.by, full.by);
          case SaidStartsTrajectory(
            mission: final into,
            :final trajectoryMakeup,
          ):
            final starts = narrow as TrajectoryStarts<JsonObject, JsonObject>;
            expect(starts.event, full.event);
            expect(starts.by, full.by);
            expect(starts.trajectory, TrajectoryId.startedBy(id));
            expect(starts.mission, switch (into) {
              InMission(:final mission) => mission,
              StartsMission() => MissionId.startedBy(id),
            });
            expect(
              starts.trajectoryMakeup.asUncheckedMap(),
              trajectoryMakeup.asUncheckedMap(),
            );
            expect(starts.address, full.addressInExternalSystem);
            expect(starts.containingAddress, full.containingAddress);
            expect(starts.postEndpoint, full.postEndpoint);
            expect(starts.postEndpoint, isNotNull);
          case EventNotAdmittedToMission():
            expect(
              narrow,
              isA<EventNotAdmittedRead<JsonObject, JsonObject>>(),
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
      TrajectoryStarts<JsonObject, JsonObject>,
      EventGoesOnTrajectory<JsonObject, JsonObject>,
      VerdictGoesOnTrajectory<JsonObject, JsonObject>,
      EventJoinsMission<JsonObject, JsonObject>,
      EventNotAdmittedRead<JsonObject, JsonObject>,
      MissionEndedRead<JsonObject, JsonObject>,
      TrajectoryClosedRead<JsonObject, JsonObject>,
    });
    expect(everyDecisionMission, MissionId.parse(_b));
    expect(everyDecisionTrajectory, TrajectoryId.parse(_c));
  });

  test('both readers read an entry in format 5, and refuse every earlier '
      'format, no format, every other format, and a `position` beside '
      '`event`, in every kind', () {
    for (final decision in everyDecision(DecidedBy.rules)) {
      final (kind, body) = encodeDecision(decision);
      final written = jsonDecode(
        utf8.decode(body),
      ) as Map<String, Object?>; // cast-ok: test
      expect(written['decisionFormat'], 5);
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
      expect(bothRead({...written}..remove('decisionFormat')), isFalse);
      // A follower checks a decline's format, `event` and `by` alone, so
      // only the full reader refuses one with a `position`.
      final withPosition = {...written, 'position': 0};
      expect(
        decodeDecision(
          kind,
          Uint8List.fromList(utf8.encode(jsonEncode(withPosition))),
        ),
        isNull,
      );
      if (decision is! EventNotAdmittedToMission) {
        expect(
          _read(_raw(kind.name, withPosition)),
          isA<UnreadableForTrajectoryFollowers<JsonObject, JsonObject>>(),
        );
      }
      for (final other in <Object?>[0, 1, 2, 3, 4, 6, '5', 5.5, null]) {
        expect(
          bothRead({...written, 'decisionFormat': other}),
          isFalse,
          reason: '$other',
        );
      }
    }
  });

  SaidStartsTrajectory startsWith(PostEndpoint endpoint) =>
      SaidStartsTrajectory(
        event,
        by: DecidedBy.rules,
        translatedEvent: MessageSaid(
          addressInExternalSystem: said.addressInExternalSystem,
          containingAddress: said.containingAddress,
          addressedTo: said.addressedTo,
          postEndpoint: endpoint,
          key: said.key,
          node: said.node,
          conversationKind: said.conversationKind,
          forTheAgent: said.forTheAgent,
          byAPerson: said.byAPerson,
        ),
        mission: const StartsMission(),
        trajectoryMakeup: makeup,
      );

  PostEndpoint pinned(String platform, Map<String, String> pins) =>
      PostEndpoint.of(PlatformName.parse(platform)!, {
        for (final MapEntry(:key, :value) in pins.entries)
          PinName.parse(key)!: value,
      })!;

  test('reads an endpoint on each platform as decodeDecision does', () {
    for (final endpoint in <PostEndpoint>[
      pinned('whatsapp-linked', {'chat': '120363@g.us'}),
      pinned('slack', {
        'channel': 'C0123ABCD',
        'thread_ts': '1700000000.000100',
      }),
    ]) {
      final decision = startsWith(endpoint);
      final full =
          decodeDecision(
                DockingStationEntryKind.eventAdmittedToMission,
                encodeDecision(decision).$2,
              )!
              as EventAdmittedToMission;
      final narrow = _read(_entry(decision)) as TrajectoryStarts;
      expect(full.postEndpoint, endpoint);
      expect(narrow.postEndpoint, endpoint);
    }
  });

  test('a decision whose endpoint is in a form written before 0.20 is '
      'refused by both readers', () {
    // A reader here never guesses at an old endpoint: the service stops on a
    // decision it can't read, and the upgrade starts a new logbook.
    final earlierForms = <Map<String, Object?>>[
      {
        'case': 'in-slack-conversation',
        'origin': 'https://slack.com',
        'channel': 'C0123ABCD',
        'thread': '1700000000.000100',
      },
      {
        'case': 'with-pinned-body-fields',
        'origin': 'https://slack.com',
        'path': '/api/chat.postMessage',
        'pinned': {
          'mustEqual': {'channel': 'D0123ABCD'},
          'mustBeAbsent': ['thread_ts'],
        },
      },
      // The 0.20 form but for its missing textField key.
      {
        'case': 'with-pinned-body-fields',
        'origin': 'https://slack.com',
        'path': '/api/chat.postMessage',
        'pinned': {
          'mustEqual': {'channel': 'D0123ABCD'},
        },
      },
    ];
    final written = startsWith(pinned('slack', {'channel': 'D0123ABCD'}));
    Uint8List withEndpoint(Object? endpoint) {
      final json = jsonDecode(utf8.decode(encodeDecision(written).$2));
      if (json case {
        'translatedEvent': final Map<String, Object?> translatedEvent,
      }) {
        translatedEvent['postEndpoint'] = endpoint;
      }
      return Uint8List.fromList(utf8.encode(jsonEncode(json)));
    }

    Uint8List entry(Uint8List body) => Uint8List.fromList([
      ...utf8.encode('${DockingStationEntryKind.eventAdmittedToMission}\n-\n'),
      ...body,
    ]);

    // The decision as written reads, so a refusal below is the endpoint's.
    final asWritten = withEndpoint(
      encodePostEndpoint(written.postEndpoint!).asUncheckedMap(),
    );
    expect(
      decodeDecision(DockingStationEntryKind.eventAdmittedToMission, asWritten),
      isNotNull,
    );
    expect(
      _read(entry(asWritten)),
      isA<TrajectoryStarts<JsonObject, JsonObject>>(),
    );
    for (final form in earlierForms) {
      final body = withEndpoint(form);
      expect(
        decodeDecision(DockingStationEntryKind.eventAdmittedToMission, body),
        isNull,
        reason: '$form',
      );
      expect(
        _read(entry(body)),
        isA<UnreadableForTrajectoryFollowers<JsonObject, JsonObject>>(),
        reason: '$form',
      );
    }
  });

  test('what an entry starts is named by the id the logbook gave it, never '
      'by a hash of its bytes', () {
    // An id that is not the hash of the entry read, so a follower that
    // hashed the bytes itself would name a different trajectory.
    final logbookId = ObjectId.of(Uint8List.fromList(utf8.encode('other')));
    final id = EntryId.parse(logbookId.hex)!;
    DecisionReadForTrajectoryFollowers<JsonObject, JsonObject> read(
      AdmissionDecision decision,
    ) => readForTrajectoryFollowers(
      _entry(decision),
      logbookId: logbookId,
      trajectoryMakeup: (json) => json,
      rulesTable: (json) => json,
    );

    final starts = read(
      SaidStartsTrajectory(
        event,
        by: DecidedBy.rules,
        translatedEvent: said,
        mission: const StartsMission(),
        trajectoryMakeup: makeup,
      ),
    ) as TrajectoryStarts;
    expect(starts.trajectory, TrajectoryId.startedBy(id));
    expect(starts.mission, MissionId.startedBy(id));
    // The id is the logbook id's own digest, the sha256 of the bytes the
    // logbook stored, as ids recorded before is_shapes 0.7 were.
    const sha256OfOther =
        'd9298a10d1b0735837dc4bd85dac641b0f3cef27a47e5d53a54f2f3f5b2fcffa';
    expect(starts.trajectory.hex, sha256OfOther);
    expect(starts.mission.hex, sha256OfOther);

    final joins = read(
      JoinStartsMission(
        event,
        by: DecidedBy.rules,
        translatedEvent: joined,
        trajectoryMakeup: makeup,
      ),
    ) as EventJoinsMission;
    expect(joins.mission, MissionId.startedBy(id));
  });

  test('a kind the docking station never writes is not a decision', () {
    for (final kind in ['teams-event', 'rules-table', 'x']) {
      expect(
        _read(_raw(kind, {})),
        isA<NotADecision<JsonObject, JsonObject>>(),
      );
    }
  });

  test('anything else is unreadable', () {
    final saidAt = <String, Object?>{
      'case': 'message-said',
      'addressInExternalSystem': 'teams:19:x/1',
      'node': 'never decoded',
    };
    final good = {
      'event': 'a' * 64,
      'by': 'rules',
      'translatedEvent': saidAt,
      'startsTrajectory': true,
      'startsMission': true,
      'trajectoryMakeup': {'tools': 'all'},
      'startsTurn': true,
    };
    expect(
      _read(_decision('event-admitted-to-mission', good)),
      isA<TrajectoryStarts<JsonObject, JsonObject>>()
          .having((s) => s.address.value, 'address', 'teams:19:x/1')
          .having((s) => s.containingAddress, 'containingAddress', isNull),
    );
    expect(
      _read(
        _decision('event-admitted-to-mission', {
          ...good,
          'translatedEvent': {...saidAt, 'containingAddress': 'teams:19:x'},
        }),
      ),
      isA<TrajectoryStarts<JsonObject, JsonObject>>().having(
        (s) => s.containingAddress?.value,
        'containingAddress',
        'teams:19:x',
      ),
    );
    final under = {...good, 'trajectory': _c}
      ..remove('startsTrajectory')
      ..remove('startsMission')
      ..remove('trajectoryMakeup');
    expect(
      _read(_decision('event-admitted-to-mission', under)),
      isA<EventGoesOnTrajectory<JsonObject, JsonObject>>(),
    );
    // A join that starts a mission: something starts, so its endpoint is
    // read, though no trajectory starts.
    final joinedAt = <String, Object?>{
      'case': 'actors-joined-address',
      'addressInExternalSystem': 'teams:19:x',
    };
    final startsMission = {
      ...{...good}
        ..remove('startsTrajectory')
        ..remove('startsTurn'),
      'translatedEvent': joinedAt,
    };
    expect(
      _read(_decision('event-admitted-to-mission', startsMission)),
      isA<EventJoinsMission<JsonObject, JsonObject>>(),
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
      _read(_decision('trajectory-closed', closed)),
      isA<TrajectoryClosedRead<JsonObject, JsonObject>>(),
    );
    expect(
      _read(_decision('trajectory-closed', closedByOperator)),
      isA<TrajectoryClosedRead<JsonObject, JsonObject>>(),
    );

    final bad = <Uint8List>[
      Uint8List.fromList(utf8.encode('event-admitted-to-mission')),
      _decision('event-admitted-to-mission', {...good, 'extra': 1}),
      _decision('event-admitted-to-mission', {...good, 'event': 'x'}),
      _decision('event-admitted-to-mission', {...good, 'by': 'nobody'}),
      _decision('event-admitted-to-mission', {
        ...good,
        'translatedEvent': 'message-said',
      }),
      _decision('event-admitted-to-mission', {
        ...good,
        'translatedEvent': <String, Object?>{},
      }),
      _decision(
        'event-admitted-to-mission',
        {...good}..remove('trajectoryMakeup'),
      ),
      _decision('event-admitted-to-mission', {
        ...good,
        'trajectoryMakeup': 'all',
      }),
      _decision('event-admitted-to-mission', {
        ...under,
        'trajectoryMakeup': {'tools': 'all'},
      }),
      // The field's name before 0.15.0.
      _decision('event-admitted-to-mission', {
        ...{...good}..remove('trajectoryMakeup'),
        'rules': {'tools': 'all'},
      }),
      // The second copy of the endpoint format 1 wrote beside the event.
      _decision('event-admitted-to-mission', {
        ...good,
        'postEndpoint': encodePostEndpoint(pinned('slack', {'channel': 'C1'}))
            .asUncheckedMap(),
      }),
      // The one copy, inside the event, that isn't an endpoint: on a start,
      // and on a join that starts a mission, which decodeDecision refuses
      // the same way.
      _decision('event-admitted-to-mission', {
        ...good,
        'translatedEvent': {...saidAt, 'postEndpoint': 'https://x.example/'},
      }),
      _decision('event-admitted-to-mission', {
        ...startsMission,
        'translatedEvent': {...joinedAt, 'postEndpoint': 'https://x.example/'},
      }),
      // A start must say where it was said.
      _decision('event-admitted-to-mission', {
        ...good,
        'translatedEvent': {...saidAt}..remove('addressInExternalSystem'),
      }),
      _decision('event-admitted-to-mission', {
        ...good,
        'translatedEvent': {...saidAt, 'addressInExternalSystem': 'no colon'},
      }),
      _decision('event-admitted-to-mission', {
        ...good,
        'translatedEvent': {...saidAt, 'containingAddress': null},
      }),
      _decision('event-admitted-to-mission', {...good}..remove('startsTurn')),
      _decision('event-admitted-to-mission', {...good, 'startsTurn': 'yes'}),
      _decision('event-admitted-to-mission', {...good, 'startsTurn': false}),
      _decision('event-admitted-to-mission', {...good, 'mission': _b}),
      _decision('event-admitted-to-mission', {...good, 'startsTrajectory': 1}),
      _decision('event-admitted-to-mission', {...under, 'trajectory': 'x'}),
      Uint8List.fromList([
        ...utf8.encode('event-admitted-to-mission\n-\n'),
        0xff,
      ]),
      _decision('event-not-admitted-to-mission', {...good, 'event': 'x'}),
      _decision('mission-ended', {...ended, 'extra': 1}),
      _decision('mission-ended', {...ended, 'mission': 'x'}),
      _decision('mission-ended', {...ended}..remove('mission')),
      _decision('trajectory-closed', {...closed, 'extra': 1}),
      _decision('trajectory-closed', {...closed, 'trajectory': 'x'}),
      _decision('trajectory-closed', {
        ...closed,
        'translatedEvent': {'case': 'message-said'},
      }),
      _decision('trajectory-closed', {...closedByOperator, 'by': 'rules'}),
      _decision('trajectory-closed', {...closedByOperator, 'reason': ' '}),
      _decision('trajectory-closed', {
        ...closedByOperator,
        'operator': 'Nick!',
      }),
      _decision('trajectory-closed', {...closedByOperator, 'extra': 1}),
    ];
    for (final entry in bad) {
      expect(
        _read(entry),
        isA<UnreadableForTrajectoryFollowers<JsonObject, JsonObject>>(),
        reason: utf8.decode(entry, allowMalformed: true),
      );
    }

    // Only something said starts a trajectory, so each other event, written
    // the way a start is and complete apart from that, is refused for it.
    final changedAt = <String, Object?>{
      'case': 'message-changed',
      'addressInExternalSystem': 'teams:19:x/1',
    };
    final judgedAt = <String, Object?>{
      'case': 'shown-message-judged',
      'addressInExternalSystem': 'teams:19:x/1',
    };
    final choseAt = <String, Object?>{
      'case': 'person-chose-call-settings',
      'addressInExternalSystem': 'teams:19:x/1',
    };
    final startNotSaid = {...good}..remove('startsTurn');
    final refusedFor = <Map<String, Object?>, String>{
      {...startNotSaid, 'translatedEvent': joinedAt}:
          'a join never starts or goes on a trajectory',
      {...under, 'translatedEvent': joinedAt}..remove('startsTurn'):
          'a join never starts or goes on a trajectory',
      {...startNotSaid, 'translatedEvent': changedAt}:
          'a change, a verdict or a settings choice never starts a trajectory',
      {...startNotSaid, 'translatedEvent': judgedAt}:
          'a change, a verdict or a settings choice never starts a trajectory',
      {...startNotSaid, 'translatedEvent': choseAt}:
          'a change, a verdict or a settings choice never starts a trajectory',
      {...startsMission, 'translatedEvent': changedAt}:
          'a change, a verdict or a settings choice not on a trajectory',
      {...startsMission, 'translatedEvent': choseAt}:
          'a change, a verdict or a settings choice not on a trajectory',
      {...good}..remove('startsTrajectory'):
          'something said that neither goes on a trajectory nor starts one',
      {
        ...good,
        'translatedEvent': {...saidAt, 'case': 'message-unsaid'},
      }: 'names no case this reads',
      {
        ...good,
        'translatedEvent': {'case': 'person-asked-to-close-trajectory'},
      }: 'a close is a `trajectory-closed` entry',
    };
    for (final MapEntry(key: json, value: why) in refusedFor.entries) {
      expect(
        _read(_decision('event-admitted-to-mission', json)),
        isA<UnreadableForTrajectoryFollowers<JsonObject, JsonObject>>().having(
          (u) => u.why.message,
          'why',
          contains(why),
        ),
        reason: '$json',
      );
    }
  });

  group('a rules version', () {
    final table = {
      'format': 'v5',
      'startingModel': {'account': 'claude-team', 'model': 'claude-opus-5-5'},
      'people': <String, Object?>{},
      'rules': <Object?>[],
      'askWhetherToGoOn': 'That took {rounds} rounds. Shall I go on?',
    };

    test('reads as its table, named by the id the logbook gave it', () {
      final entry = _raw('rules-version', table);
      final read = _read(entry) as RulesVersionRead<JsonObject, JsonObject>;
      expect(read.version.hex, ObjectId.of(entry).hex);
      expect(read.table.asUncheckedMap(), table);
      // The header is in the hash, so the same table written again is a
      // version of its own.
      final again = Uint8List.fromList(
        utf8.encode('rules-version\n$_b\n${jsonEncode(table)}'),
      );
      expect((_read(again) as RulesVersionRead).version, isNot(read.version));
    });

    test('is never read as a decision: it has no `by`, `event` or format', () {
      expect(
        _read(_raw('rules-version', {...table, 'decisionFormat': 7})),
        isA<RulesVersionRead<JsonObject, JsonObject>>(),
        reason: 'the table parser, not the decision format, judges the body',
      );
    });

    test('is unreadable when the table parser refuses it, and never repeats '
        'the parser\'s words', () {
      final rulesEntry = _raw('rules-version', table);
      final read = readForTrajectoryFollowers<JsonObject, JsonObject>(
        rulesEntry,
        logbookId: ObjectId.of(rulesEntry),
        trajectoryMakeup: (json) => json,
        rulesTable: (json) => throw const FormatException('no `who`'),
      );
      expect(
        read,
        isA<UnreadableRulesVersion<JsonObject, JsonObject>>().having(
          (u) => u.why.message,
          'why',
          allOf(equals('not a rules table'), isNot(contains('who'))),
        ),
      );
      expect(
        _read(Uint8List.fromList(utf8.encode('rules-version\n-\n[1]'))),
        isA<UnreadableRulesVersion<JsonObject, JsonObject>>(),
      );
    });
  });

  test('a join with no joiners is read by the follower, which never decodes '
      'the joiners, and refused by decodeDecision', () {
    final decision = JoinStartsMission(
      event,
      by: DecidedBy.rules,
      translatedEvent: joined,
      trajectoryMakeup: makeup,
    );
    final (kind, body) = encodeDecision(decision);
    final json = JsonObject.decode(utf8.decode(body));
    // The same entry with its joiners decodes, and `joiners` is the
    // translated event's own key, so the refusal below is the empty list's.
    expect(decodeDecision(kind, body), isA<JoinStartsMission>());
    expect(json.object('translatedEvent').has('joiners'), isTrue);
    final noJoiners = jsonEncode(
      json.withFields({
        'translatedEvent': json.object('translatedEvent').withFields({
          'joiners': <String>[],
        }),
      }),
    );

    expect(
      decodeDecision(kind, Uint8List.fromList(utf8.encode(noJoiners))),
      isNull,
    );
    expect(
      _read(Uint8List.fromList(utf8.encode('$kind\n-\n$noJoiners'))),
      isA<EventJoinsMission<JsonObject, JsonObject>>(),
    );
  });

  test('a start whose makeup the parser refuses is unreadable, and never '
      'repeats the parser\'s words', () {
    final decision = SaidStartsTrajectory(
      event,
      by: DecidedBy.rules,
      translatedEvent: said,
      mission: const StartsMission(),
      trajectoryMakeup: makeup,
    );
    final startEntry = _entry(decision);
    final read = readForTrajectoryFollowers<JsonObject, JsonObject>(
      startEntry,
      logbookId: ObjectId.of(startEntry),
      trajectoryMakeup: (json) => throw const FormatException('givenTools'),
      rulesTable: (json) => json,
    );
    expect(
      read,
      isA<UnreadableTrajectoryStart<JsonObject, JsonObject>>()
          .having(
            (u) => u.why.message,
            'why',
            allOf(
              equals('`trajectoryMakeup` is not a makeup'),
              isNot(contains('givenTools')),
            ),
          )
          .having(
            (u) => u.trajectory.hex,
            'trajectory',
            ObjectId.of(startEntry).hex,
          ),
    );
  });

  test('an unreadable entry names a trajectory only when it is exactly a '
      'start, and is a rules version only by its kind', () {
    final written = {
      for (final decision in everyDecision(DecidedBy.rules))
        if (encodeDecision(decision) case (final kind, final body))
          decision: (
            kind.name,
            jsonDecode(utf8.decode(body))
                as Map<String, Object?>, // cast-ok: test
          ),
    };
    final (startKind, start) = written.entries
        .firstWhere((e) => e.key is SaidStartsTrajectory)
        .value;
    final translated =
        start['translatedEvent'] as Map<String, Object?>; // cast-ok: test

    final startInMission = {...start, 'mission': _b}..remove('startsMission');
    final startingMission = {...start, 'startsMission': true}
      ..remove('mission');

    // What only the started trajectory needs, in a mission already begun and
    // in one this entry begins.
    for (final broken in <Map<String, Object?>>[
      {...startInMission, 'trajectoryMakeup': 'not an object'},
      {...startingMission, 'trajectoryMakeup': 'not an object'},
      {
        ...start,
        'translatedEvent': {...translated, 'postEndpoint': 'nowhere'},
      },
      {
        ...start,
        'translatedEvent': {...translated, 'addressInExternalSystem': 'x'},
      },
    ]) {
      final entry = _raw(startKind, broken);
      expect(
        _read(entry),
        isA<UnreadableTrajectoryStart<JsonObject, JsonObject>>()
            .having(
              (u) => u.trajectory.hex,
              'trajectory',
              ObjectId.of(entry).hex,
            )
            .having(
              (u) => u.mission.hex,
              'mission',
              broken['mission'] ?? ObjectId.of(entry).hex,
            ),
        reason: '$broken',
      );
    }

    // A start that is unreadable for any other reason isn't known to be one.
    for (final broken in <Map<String, Object?>>[
      {...start, 'extra': 1},
      {...start, 'decisionFormat': 6},
      {...start, 'by': 'nobody'},
      {...start, 'event': 'x'},
      {...start, 'trajectory': _c},
    ]) {
      expect(
        _read(_raw(startKind, broken)),
        isA<OtherEntryUnreadable<JsonObject, JsonObject>>().having(
          (u) => u.kind,
          'kind',
          DecisionKindForTrajectoryFollowers.eventAdmittedToMission,
        ),
        reason: '$broken',
      );
    }

    // Every kind whose body is not JSON, but a rules version.
    for (final kind in DecisionKindForTrajectoryFollowers.values) {
      final read = _read(
        Uint8List.fromList(utf8.encode('${kind.wire}\n-\nnot json')),
      );
      expect(
        read,
        kind == DecisionKindForTrajectoryFollowers.rulesVersion
            ? isA<UnreadableRulesVersion<JsonObject, JsonObject>>()
            : isA<OtherEntryUnreadable<JsonObject, JsonObject>>().having(
                (u) => u.kind,
                'kind',
                kind,
              ),
        reason: kind.wire,
      );
    }
    expect(
      _read(Uint8List.fromList(utf8.encode('no header'))),
      isA<OtherEntryUnreadable<JsonObject, JsonObject>>().having(
        (u) => u.kind,
        'kind',
        isNull,
      ),
    );
  });

  group('an unreadable entry that still names its trajectory or mission', () {
    // Each decision the docking station writes, with its fields.
    final written = [
      for (final by in DecidedBy.values)
        for (final decision in everyDecision(by))
          if (encodeDecision(decision) case (final kind, final body))
            (
              decision,
              kind.name,
              jsonDecode(utf8.decode(body))
                  as Map<String, Object?>, // cast-ok: test
            ),
    ];

    // What an unreadable form of [decision] reads as: what it names.
    Matcher namedBy(AdmissionDecision decision) => switch (decision) {
      SaidOnTrajectory(:final trajectory) ||
      EventAboutEarlierMessageOnTrajectory(:final trajectory) ||
      ShownMessageJudgedOnTrajectory(
        :final trajectory,
      ) => isA<UnreadableEventOnTrajectory<JsonObject, JsonObject>>().having(
        (u) => u.trajectory,
        'trajectory',
        trajectory,
      ),
      TrajectoryClosed(:final trajectory) =>
        isA<UnreadableTrajectoryClose<JsonObject, JsonObject>>().having(
          (u) => u.trajectory,
          'trajectory',
          trajectory,
        ),
      MissionEnded(:final mission) =>
        isA<UnreadableMissionEnd<JsonObject, JsonObject>>().having(
          (u) => u.mission,
          'mission',
          mission,
        ),
      SaidStartsTrajectory() || JoinAdmitted() || EventNotAdmittedToMission() =>
        isA<OtherEntryUnreadable<JsonObject, JsonObject>>(),
    };

    for (final (what, broken) in <(String, Map<String, Object?>)>[
      ('a format this does not read', {'decisionFormat': 6}),
      ('no one this reads as deciding', {'by': 'nobody'}),
      ('an event that is no entry', {'event': 'x'}),
    ]) {
      test('names it, with $what', () {
        for (final (decision, kind, json) in written) {
          expect(
            _read(_raw(kind, {...json, ...broken})),
            namedBy(decision),
            reason: '$json',
          );
        }
      });
    }

    test('names it, with a field too many', () {
      for (final (decision, kind, json) in written) {
        // No field but `event` and `by` is checked in one not admitted.
        if (decision is EventNotAdmittedToMission) continue;
        expect(
          _read(_raw(kind, {...json, 'extra': 1})),
          namedBy(decision),
          reason: '$json',
        );
      }
    });

    test('names it, with a translated event this does not read', () {
      for (final (decision, kind, json) in written) {
        if (decision is EventNotAdmittedToMission ||
            !json.containsKey('translatedEvent')) {
          continue;
        }
        expect(
          _read(
            _raw(kind, {
              ...json,
              'translatedEvent': {'case': 'message-unsaid'},
            }),
          ),
          namedBy(decision),
          reason: '$json',
        );
      }
    });

    test('names a close whose mission is no id', () {
      for (final (decision, kind, json) in written) {
        if (decision is! TrajectoryClosed) continue;
        expect(
          _read(_raw(kind, {...json, 'mission': 'x'})),
          namedBy(decision),
          reason: '$json',
        );
      }
    });

    test('is any other entry when that id is no id', () {
      for (final (decision, kind, json) in written) {
        final id = decision is MissionEnded ? 'mission' : 'trajectory';
        if (!json.containsKey(id)) continue;
        for (final broken in [
          {...json, id: 'x'},
          {...json, id: 1},
          {...json}..remove(id),
        ]) {
          expect(
            _read(_raw(kind, broken)),
            isA<OtherEntryUnreadable<JsonObject, JsonObject>>().having(
              (u) => u.kind?.wire,
              'kind',
              kind,
            ),
            reason: '$broken',
          );
        }
      }
    });

    test('is any other entry when an admission also has a field of a start '
        'or a join', () {
      for (final (decision, kind, json) in written) {
        if (decision is! SaidOnTrajectory) continue;
        for (final starts in <String, Object?>{
          'startsTrajectory': true,
          'startsMission': true,
          'mission': _b,
          'trajectoryMakeup': <String, Object?>{},
        }.entries) {
          expect(
            _read(_raw(kind, {...json, starts.key: starts.value})),
            isA<OtherEntryUnreadable<JsonObject, JsonObject>>(),
            reason: starts.key,
          );
        }
      }
    });
  });

  test('a join is read whatever its makeup, which is never parsed', () {
    final entry = _entry(
      JoinStartsMission(
        event,
        by: DecidedBy.rules,
        translatedEvent: joined,
        trajectoryMakeup: makeup,
      ),
    );
    expect(
      readForTrajectoryFollowers<JsonObject, JsonObject>(
        entry,
        logbookId: ObjectId.of(entry),
        trajectoryMakeup: (json) => fail('parsed a join\'s makeup'),
        rulesTable: (json) => json,
      ),
      isA<EventJoinsMission<JsonObject, JsonObject>>(),
    );
  });

  group('a close of what the deck chief stopped or refused', () {
    final closed = TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt(
      trajectory: everyDecisionTrajectory,
      mission: everyDecisionMission,
      deckChiefEntry: event,
    );
    final (kind, body) = encodeDecision(closed);
    final written =
        jsonDecode(utf8.decode(body)) as Map<String, Object?>; // cast-ok: test

    test('is written with the deck chief\'s entry and no event', () {
      expect(written, {
        'decisionFormat': 5,
        'by': 'rules',
        'trajectory': everyDecisionTrajectory.hex,
        'mission': everyDecisionMission.hex,
        'deckChiefEntry': event.hex,
      });
      final back = decodeDecision(kind, body);
      expect(
        back,
        isA<TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt>().having(
          (c) => c.deckChiefEntry,
          'deckChiefEntry',
          event,
        ),
      );
    });

    for (final (what, broken) in <(String, Map<String, Object?>)>[
      ('decided by a person', {...written, 'by': 'person'}),
      ('naming no entry', {...written, 'deckChiefEntry': 'x'}),
      ('also naming an event', {...written, 'event': event.hex}),
      (
        'also an operator\'s',
        {...written, 'operator': 'nick', 'reason': 'stuck'},
      ),
      ('with a mission that is no id', {...written, 'mission': 'x'}),
    ]) {
      test('$what is refused by both readers, and still names its '
          'trajectory', () {
        expect(
          decodeDecision(
            kind,
            Uint8List.fromList(utf8.encode(jsonEncode(broken))),
          ),
          isNull,
        );
        expect(
          _read(_raw(kind.name, broken)),
          isA<UnreadableTrajectoryClose<JsonObject, JsonObject>>().having(
            (u) => u.trajectory,
            'trajectory',
            everyDecisionTrajectory,
          ),
        );
      });
    }
  });

  test('a verdict kind is what each approval card button says, and no '
      'other', () {
    expect(
      {for (final kind in ShownMessageVerdictKind.values) kind.shape},
      {
        for (final button in CardButton.values)
          judged(button).verdict.toJson().raw('shape'),
      },
    );
  });

  test('a verdict whose `from`, `to`, secret hash or verdict is not one this '
      'reads '
      'is refused by both readers', () {
    final verdicts = [
      for (final decision in everyDecision(DecidedBy.rules))
        if (decision is ShownMessageJudgedOnTrajectory) decision,
    ];
    expect(verdicts, hasLength(CardButton.values.length));
    final (kind, body) = encodeDecision(verdicts.first);
    final written =
        jsonDecode(utf8.decode(body)) as Map<String, Object?>; // cast-ok: test
    final translated =
        written['translatedEvent'] as Map<String, Object?>; // cast-ok: test
    for (final broken in <Map<String, Object?>>[
      {...translated, 'from': 'not an actor'},
      {...translated, 'to': ''},
      {...translated}..remove('approvalCardSecretSha256'),
      {...translated, 'approvalCardSecretSha256': '5E' * 32},
      {...translated, 'approvalCardSecretSha256': '5e' * 31},
      {
        ...translated,
        'verdict': {'shape': 'ShrugVerdict'},
      },
      {
        ...translated,
        'verdict': {'shape': 'ApprovedVerdict', 'inputs': <String, Object?>{}},
      },
      {
        ...translated,
        'verdict': {
          'shape': 'ProposedCorrectionVerdict',
          'inputs': <String, Object?>{},
        },
      },
    ]) {
      final json = {...written, 'translatedEvent': broken};
      expect(
        decodeDecision(kind, Uint8List.fromList(utf8.encode(jsonEncode(json)))),
        isNull,
        reason: '$broken',
      );
      expect(
        _read(_raw(kind.name, json)),
        isA<UnreadableForTrajectoryFollowers<JsonObject, JsonObject>>(),
        reason: '$broken',
      );
    }
  });
}
