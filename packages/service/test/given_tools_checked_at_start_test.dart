import 'dart:convert';

import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:test/test.dart';

/// A makeup file whose default makeup gives one tool, taking [parameters]
/// and proposing [steps].
String _givingTool(
  List<Object?> steps, {
  Map<String, Object?> parameters = const {},
}) => jsonEncode({
  'default': {
    'programsNetwork': 'noNetworkOfTheirOwn',
    'programsItMayRun': ['docx_to_text'],
    'programsItNeeds': <Object?>[],
    'givenTools': [
      {
        'name': 'the_tool',
        'description': 'A tool.',
        'inputSchema': {
          'type': 'object',
          'properties': parameters,
          'required': [...parameters.keys],
          'additionalProperties': false,
        },
        'steps': steps,
      },
    ],
  },
  'byMissionAddress': <String, Object?>{},
});

Map<String, Object?> _record(Map<String, Object?> entries) => {
  'recordOf': {'entries': entries},
};

Map<String, Object?> _fetch({
  String origin = 'https://graph.microsoft.com',
  Object? path = '/v1.0/me',
}) => _record({
  'account': 'a-reader',
  'keep': 'text',
  'origin': origin,
  'path': path,
});

List<Object?> _run(Map<String, Object?> input) => [
  'propose',
  'run',
  'docx_to_text',
  _record(input),
];

const _name = {
  'name': {'type': 'string', 'description': 'A name.'},
};

void main() {
  test('a tool whose fixed proposal is an action is read', () {
    for (final steps in <List<Object?>>[
      ['propose', 'fetch', _fetch()],
      _run({
        'args': {
          'listOf': {'items': <Object?>[]},
        },
        'inFolder': '',
        'stdin': _record({'kind': 'text', 'text': 'hello'}),
      }),
    ]) {
      final file = TrajectoryMakeupByMissionAddress.parse(_givingTool(steps));
      expect(file.defaultMakeup.givenTools, hasLength(1), reason: '$steps');
    }
  });

  test('a tool whose fixed proposal the flight director would refuse on '
      'every call refuses the whole file', () {
    for (final steps in <List<Object?>>[
      ['propose', 'fetch', _fetch(origin: 'graph.microsoft.com')],
      ['propose', 'fetch', _fetch(path: 'no-leading-slash')],
      ['propose', 'no-such-action', _fetch()],
      // TEL refuses to work it out: `lower` takes text.
      [
        'propose',
        'fetch',
        _fetch(
          path: {
            'lower': {'text': 1},
          },
        ),
      ],
      _run({'args': 'not a list', 'inFolder': ''}),
    ]) {
      expect(
        () => TrajectoryMakeupByMissionAddress.parse(_givingTool(steps)),
        throwsA(
          isA<RefusalOfOperatorFile>().having(
            (r) => r.why,
            'why',
            '`default.givenTools[0]` is not a one-action tool',
          ),
        ),
        reason: '$steps',
      );
    }
  });

  test('a tool whose proposal takes the model\'s input is read unchecked', () {
    final steps = [
      'propose',
      'fetch',
      _fetch(
        origin: 'graph.microsoft.com',
        path: {
          'parameterReference': {'parameter': 'name'},
        },
      ),
    ];
    final file = TrajectoryMakeupByMissionAddress.parse(
      _givingTool(steps, parameters: _name),
    );
    expect(file.defaultMakeup.givenTools, hasLength(1));
  });
}
