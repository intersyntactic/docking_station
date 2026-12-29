// What the service's config file lets in, and the trajectory makeup each
// mission it lets in starts with: which files it reads, which it refuses to
// start with, and what the list then takes in.
import 'dart:convert';

import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        ReceivedText,
        SourceMessageId,
        UserSaid;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, TrajectoryId;
import 'package:test/test.dart';

const _channel = 'teams:19:channel@thread.tacv2';
const _chat = 'teams:19:chat@thread.v2';

/// A makeup whose programs have [network], that may run [mayRun] and needs
/// [needs], given no tools.
Map<String, Object?> _makeup(
  String network, {
  List<String> mayRun = const [],
  List<String> needs = const [],
}) => {
  'programsNetwork': network,
  'programsItMayRun': mayRun,
  'programsItNeeds': needs,
  'givenTools': <Object?>[],
};

final _closed = _makeup('noNetworkOfTheirOwn');
final _open = _makeup('sharesThisMachinesNetwork', mayRun: ['git']);

/// A makeup file: [_closed] by default, [_open] for [_chat].
final _makeupFile = {
  'default': _closed,
  'byMissionAddress': {_chat: _open},
};

TrajectoryMakeupByMissionAddress _readMakeups(Object? json) =>
    TrajectoryMakeupByMissionAddress.parse(jsonEncode(json));

final _makeups = _readMakeups(_makeupFile);

String _config(Object? addressesLetIn) =>
    jsonEncode({'addressesLetIn': addressesLetIn});

/// The sources [_parse] checks a list against: `teams` alone, the platform
/// every address here is on.
final _teams = {RelayedEventSource.parse('teams')!};

AddressesLetIn _parse(
  String config, {
  Set<RelayedEventSource>? sources,
  TrajectoryMakeupByMissionAddress? makeups,
}) => AddressesLetIn.parse(
  config,
  sources: sources ?? _teams,
  makeups: makeups ?? _makeups,
);

Set<RelayedEventSource> _sources(List<String> names) => {
  for (final name in names) RelayedEventSource.parse(name)!,
};

/// Something said at [address], in [containing], [forTheAgent] or not.
MessageSaid _said(
  String address, {
  String? containing,
  WhetherForTheAgent forTheAgent =
      WhetherForTheAgent.everyMessageHereIsForTheAgent,
  WhetherSaidByAPerson byAPerson = WhetherSaidByAPerson.saidByAPerson,
}) => MessageSaid(
  addressInExternalSystem: AddressInExternalSystem.parse(address)!,
  containingAddress: containing == null
      ? null
      : AddressInExternalSystem.parse(containing)!,
  addressedTo: null,
  postEndpoint: null,
  conversationKind: ConversationKind.notKnown,
  forTheAgent: forTheAgent,
  byAPerson: byAPerson,
  key: EventKey.parse('message:1')!,
  node: UserSaid(
    author: ActorId.parse('teams:t/p')!,
    source: SourceMessageId.parse('$address|1')!,
    text: ReceivedText.withBadCharactersReplaced('hello'),
  ),
);

/// [json] as it would read back from the logbook.
Object? _asWritten(Object? json) => jsonDecode(jsonEncode(json));

void main() {
  final list = _parse(_config([_channel, _chat]));

  group('takes in, with the makeup for its mission address', () {
    test('a thread of a channel the makeup file names no address for, with '
        'the default', () {
      expect(
        _asWritten(
          list.takeIn(_said('$_channel;messageid=1', containing: _channel)),
        ),
        _closed,
      );
    });

    test('a chat the makeup file names, with its own', () {
      expect(_asWritten(list.takeIn(_said(_chat))), _open);
    });

    test(
      'a thread of a channel the makeup file names, with the channel\'s',
      () {
        final byChannel = _parse(
          _config([_channel]),
          makeups: _readMakeups({
            'default': _closed,
            'byMissionAddress': {_channel: _open},
          }),
        );
        expect(
          _asWritten(
            byChannel.takeIn(
              _said('$_channel;messageid=1', containing: _channel),
            ),
          ),
          _open,
        );
      },
    );

    test('nothing off the list: another chat, or a thread of another '
        'channel', () {
      expect(list.takeIn(_said('teams:19:other@thread.v2')), isNull);
      expect(
        list.takeIn(
          _said(
            'teams:19:other@thread.tacv2;messageid=1',
            containing: 'teams:19:other@thread.tacv2',
          ),
        ),
        isNull,
      );
    });

    test('a thread by its own address alone, when its channel is not on '
        'the list', () {
      // Only the address a thread sits in is asked about.
      final threadOnly = _parse(
        _config(['$_channel;messageid=1']),
        makeups: _readMakeups({
          'default': _closed,
          'byMissionAddress': <String, Object?>{},
        }),
      );
      expect(
        threadOnly.takeIn(_said('$_channel;messageid=1', containing: _channel)),
        isNull,
      );
    });
  });

  group('refuses a config with', () {
    void refuses(String text) =>
        expect(() => _parse(text), throwsA(isA<RefusalOfOperatorFile>()));

    test('a key it does not take', () {
      refuses(
        jsonEncode({
          'addressesLetIn': [_chat],
          'extra': true,
        }),
      );
    });

    test('an address that is not one', () {
      for (final address in ['19:chat@thread.v2', 'Teams:x', 'teams:', '']) {
        refuses(_config([address]));
      }
      refuses(
        _config([
          {'addressInExternalSystem': _chat},
        ]),
      );
    });

    test('an address named twice', () {
      refuses(_config([_chat, _chat]));
    });

    test('a key named twice, even with the same value both times', () {
      final list = jsonEncode([_chat]);
      refuses('{"addressesLetIn": $list, "addressesLetIn": $list}');
    });

    test('no address at all', () {
      refuses(_config([]));
      refuses(jsonEncode(<String, Object?>{}));
    });

    test('something that is not a JSON object', () {
      refuses('[]');
      refuses('not json');
    });

    test('a makeup for an address it does not let in', () {
      // The makeup file names _chat; this list lets in only the channel.
      refuses(_config([_channel]));
    });

    test('an address on a platform no source is, naming it', () {
      for (final (address, platform) in [
        ('team:19:chat@thread.v2', 'team'),
        ('slack:C0123', 'slack'),
        ('whatsapp:chat:1', 'whatsapp'),
      ]) {
        expect(
          () => _parse(_config([_chat, address])),
          throwsA(
            isA<RefusalOfOperatorFile>().having(
              (e) => '$e',
              'message',
              allOf(contains(address), contains('platform $platform,')),
            ),
          ),
          reason: address,
        );
      }
    });
  });

  group('takes a list whose every address is on a source\'s platform', () {
    test('with sources no address is on, such as a relay feeding only '
        'files', () {
      final list = _parse(
        _config([_chat]),
        sources: _sources(['teams', 'slack', 'github']),
      );
      expect(list.addresses, {AddressInExternalSystem.parse(_chat)});
    });

    test('with addresses on several platforms, each a source', () {
      const whatsApp = 'whatsapp-business:chat:1502234819641860';
      final list = _parse(
        _config([_chat, whatsApp]),
        sources: _sources(['teams', 'whatsapp-business']),
      );
      expect(list.addresses, hasLength(2));
    });
  });

  group('a platform let in whole', () {
    const book = 'xflow:book:a';
    const otherBook = 'xflow:book:b';
    final noMakeupByAddress = _readMakeups({
      'default': _closed,
      'byMissionAddress': <String, Object?>{},
    });

    String config(
      Object? platformsLetInWhole, {
      List<String> addressesLetIn = const [],
    }) => jsonEncode({
      'sources': ['xflow', 'teams'],
      'addressesLetIn': addressesLetIn,
      'platformsLetInWhole': platformsLetInWhole,
    });

    AddressesLetIn parse(
      String config, {
      TrajectoryMakeupByMissionAddress? makeups,
    }) => _parse(
      config,
      sources: _sources(['xflow', 'teams']),
      makeups: makeups ?? noMakeupByAddress,
    );

    void refuses(String config, String why) => expect(
      () => parse(config),
      throwsA(
        isA<RefusalOfOperatorFile>().having((e) => e.why, 'why', contains(why)),
      ),
      reason: config,
    );

    test('takes in every address there, by the address a thread sits in', () {
      final letIn = parse(config(['xflow']));
      expect(_asWritten(letIn.takeIn(_said(book))), _closed);
      expect(_asWritten(letIn.takeIn(_said(otherBook))), _closed);
      expect(
        _asWritten(letIn.takeIn(_said('$book;passage=1', containing: book))),
        _closed,
      );
    });

    test('takes in nothing on another platform that is not listed, one '
        'whose name starts the same among them', () {
      final letIn = parse(config(['xflow'], addressesLetIn: [_channel]));
      expect(letIn.takeIn(_said(_chat)), isNull);
      expect(letIn.takeIn(_said('xflow-other:book:a')), isNull);
      expect(
        _asWritten(
          letIn.takeIn(_said('$_channel;messageid=1', containing: _channel)),
        ),
        _closed,
      );
    });

    test('lets the makeup file name one address there', () {
      final letIn = parse(
        config(['xflow']),
        makeups: _readMakeups({
          'default': _closed,
          'byMissionAddress': {book: _open},
        }),
      );
      expect(_asWritten(letIn.takeIn(_said(book))), _open);
      expect(_asWritten(letIn.takeIn(_said(otherBook))), _closed);
    });

    test('has the makeup file\'s addresses there named for checking, and no '
        'listed one', () {
      final letIn = parse(
        config(['xflow'], addressesLetIn: [_chat]),
        makeups: _readMakeups({
          'default': _closed,
          'byMissionAddress': {book: _open, _chat: _open},
        }),
      );
      expect(letIn.makeupAddressesNotListed, [
        AddressInExternalSystem.parse(book),
      ]);
    });

    test('is none when the config names none', () {
      final letIn = _parse(_config([_channel, _chat]));
      expect(letIn.platformsLetInWhole, isEmpty);
    });

    test('is refused when no source is it', () {
      refuses(config(['slack']), 'names slack, which no source');
    });

    test('is refused beside an address on it', () {
      refuses(
        config(['xflow'], addressesLetIn: [book]),
        'already lets in every address on xflow',
      );
    });

    test('is refused when it is no platform, is named twice, or the list is '
        'empty or no list', () {
      refuses(config(['xflow:*']), 'platformsLetInWhole');
      refuses(config(['*']), 'platformsLetInWhole');
      refuses(config(['']), 'platformsLetInWhole');
      refuses(config(['xflow', 'xflow']), 'named twice');
      refuses(config(<String>[]), 'names no platform');
      refuses(config('xflow'), 'platformsLetInWhole');
      refuses(config(null), 'platformsLetInWhole');
      refuses(config(true), 'platformsLetInWhole');
    });

    test('is what lets addressesLetIn be empty: without one, a config that '
        'lets in nothing is refused', () {
      refuses(
        jsonEncode({
          'sources': ['xflow'],
          'addressesLetIn': <String>[],
        }),
        'names no address',
      );
    });

    test('leaves addressesLetIn needed in the file, though it may be '
        'empty', () {
      refuses(
        jsonEncode({
          'platformsLetInWhole': ['xflow'],
        }),
        'addressesLetIn',
      );
    });
  });

  group('refuses a makeup file with', () {
    void refuses(Object? json) =>
        expect(() => _readMakeups(json), throwsA(isA<RefusalOfOperatorFile>()));

    test('a key it does not know, at the top or inside a makeup', () {
      refuses({..._makeupFile, 'note': 'x'});
      refuses({
        'default': {..._closed, 'note': 'x'},
        'byMissionAddress': <String, Object?>{},
      });
      refuses({
        'default': _closed,
        'byMissionAddress': {
          _chat: {..._open, 'note': 'x'},
        },
      });
    });

    test('no default, or no byMissionAddress', () {
      refuses({..._makeupFile}..remove('default'));
      refuses({..._makeupFile}..remove('byMissionAddress'));
    });

    test('a makeup that needs a program it may not run', () {
      refuses({
        'default': _makeup('noNetworkOfTheirOwn', needs: ['git']),
        'byMissionAddress': <String, Object?>{},
      });
    });

    test('a network that is not one', () {
      refuses({
        'default': _makeup('someNetwork'),
        'byMissionAddress': <String, Object?>{},
      });
    });

    test('a key that is not an address', () {
      refuses({
        'default': _closed,
        'byMissionAddress': {'19:chat@thread.v2': _open},
      });
    });

    test(
      'a key that is not an address, named by its position, not its text',
      () {
        expect(
          () => _readMakeups({
            'default': _closed,
            'byMissionAddress': {_chat: _open, 'not-an-address': _open},
          }),
          throwsA(
            isA<RefusalOfOperatorFile>().having(
              (e) => e.why,
              'why',
              allOf(contains('byMissionAddress{0}'), isNot(contains('not-an'))),
            ),
          ),
        );
      },
    );

    test('byMissionAddress as a list', () {
      refuses({
        'default': _closed,
        'byMissionAddress': [
          {'address': _chat, 'makeup': _open},
        ],
      });
    });

    test('something that is not a JSON object', () {
      refuses([_makeupFile]);
    });

    test('an address named twice, even with the same makeup both times', () {
      final makeup = jsonEncode(_open);
      expect(
        () => TrajectoryMakeupByMissionAddress.parse(
          '{"default": ${jsonEncode(_closed)}, "byMissionAddress": '
          '{"$_chat": $makeup, "$_chat": $makeup}}',
        ),
        throwsA(isA<RefusalOfOperatorFile>()),
      );
    });
  });

  group('a message starts a turn', () {
    final open = SaidGoesOnTrajectory(TrajectoryId.parse('ab' * 32)!);
    const none = SaidWouldStartTrajectory(StartsMission());
    bool startsTurn(
      WhetherForTheAgent forTheAgent,
      WhereSaidGoes where, [
      WhetherSaidByAPerson byAPerson = WhetherSaidByAPerson.saidByAPerson,
    ]) => const StartsATurnWhenForTheAgent().startsTurn(
      _said(_chat, forTheAgent: forTheAgent, byAPerson: byAPerson),
      where,
    );

    test('with no trajectory open, only when its module says it is for '
        'the agent', () {
      expect(
        {
          for (final forTheAgent in WhetherForTheAgent.values)
            forTheAgent: startsTurn(forTheAgent, none),
        },
        {
          WhetherForTheAgent.everyMessageHereIsForTheAgent: true,
          WhetherForTheAgent.mentionsTheAgent: true,
          WhetherForTheAgent.quotesAPostOfTheAgents: true,
          WhetherForTheAgent.notForTheAgent: false,
          WhetherForTheAgent.notKnown: false,
        },
      );
    });

    test(
      'on an open trajectory, whenever a person said it, mention or not',
      () {
        for (final forTheAgent in WhetherForTheAgent.values) {
          expect(startsTurn(forTheAgent, open), isTrue, reason: '$forTheAgent');
        }
      },
    );

    test('on an open trajectory, never for a bot or an author not known, '
        'unless its module says it is for the agent', () {
      for (final byAPerson in [
        WhetherSaidByAPerson.saidByABot,
        WhetherSaidByAPerson.notKnown,
      ]) {
        expect(
          {
            for (final forTheAgent in WhetherForTheAgent.values)
              forTheAgent: startsTurn(forTheAgent, open, byAPerson),
          },
          {
            WhetherForTheAgent.everyMessageHereIsForTheAgent: true,
            WhetherForTheAgent.mentionsTheAgent: true,
            WhetherForTheAgent.quotesAPostOfTheAgents: true,
            WhetherForTheAgent.notForTheAgent: false,
            WhetherForTheAgent.notKnown: false,
          },
          reason: '$byAPerson',
        );
      }
    });
  });
}
