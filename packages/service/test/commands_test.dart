// The commands' answers to arguments they refuse, the kinds
// printSubscribedKinds prints for the sources a config names, and how the
// config's sources are read.
import 'dart:convert' show jsonEncode;
import 'dart:io';

import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('commands_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// A config file naming [sources], with one address let in.
  String config(List<String> sources) {
    final file = File('${dir.path}/config.json')
      ..writeAsStringSync(
        '{"sources": [${[for (final s in sources) '"$s"'].join(', ')}], '
        '"addressesLetIn": ["teams:19:x"]}',
      );
    return file.path;
  }

  group('relayedEventSourcesIn', () {
    test('reads each source named', () {
      expect(
        [
          for (final source in relayedEventSourcesIn(
            '{"sources": ["teams", "slack"], "addressesLetIn": []}',
          ))
            source.value,
        ],
        ['teams', 'slack'],
      );
    });

    test('refuses an empty list, a source named twice, a name that is no '
        'source\'s, a missing list and an unknown key', () {
      for (final bad in [
        '{"sources": []}',
        '{"sources": ["teams", "teams"]}',
        '{"sources": ["Teams!"]}',
        '{"sources": [""]}',
        '{"addressesLetIn": ["teams:19:x"]}',
        '{"sources": ["teams"], "extra": 1}',
      ]) {
        expect(
          () => relayedEventSourcesIn(bad),
          throwsA(isA<RefusalOfOperatorFile>()),
          reason: bad,
        );
      }
    });
  });

  group('waitBeforeClosingStoppedTrajectoryIn', () {
    String withWait(Object? seconds) => jsonEncode({
      'sources': ['teams'],
      'addressesLetIn': ['teams:c'],
      'secondsBeforeClosingStoppedTrajectory': seconds,
    });

    test('is 30 seconds when the config has none', () {
      expect(
        waitBeforeClosingStoppedTrajectoryIn(
          '{"sources": ["teams"], "addressesLetIn": ["teams:c"]}',
        ),
        const Duration(seconds: 30),
      );
    });

    test('is the seconds the config says, 0 included', () {
      for (final seconds in [0, 5, 120]) {
        expect(
          waitBeforeClosingStoppedTrajectoryIn(withWait(seconds)),
          Duration(seconds: seconds),
        );
        expect(relayedEventSourcesIn(withWait(seconds)), hasLength(1));
      }
    });

    test('refuses anything but a whole number of 0 or more', () {
      for (final bad in [-1, 1.5, '30', null]) {
        expect(
          () => waitBeforeClosingStoppedTrajectoryIn(withWait(bad)),
          throwsA(isA<RefusalOfOperatorFile>()),
          reason: '$bad',
        );
      }
    });
  });

  group('printSubscribedKinds', () {
    test('prints each command\'s kinds, the station\'s with its config\'s '
        'sources', () async {
      final out = StringBuffer();
      final code = await printSubscribedKinds([
        '--start-kind=station-start',
        '--config=${config(['test'])}',
      ], standardOutput: out);
      expect(code, 0);
      final lines = out.toString().split('\n');
      expect(lines.last, '');
      expect(lines, hasLength(4));
      expect(lines[0], startsWith('docking_station '));
      expect(lines[0].split(' '), contains('test-event'));
      expect(
        lines[0].split(' '),
        containsAll([
          'station-start',
          'trajectory-stopped-at-unreadable-entry',
          'refused-at-start',
        ]),
      );
      expect(lines[1], startsWith('close_trajectory '));
      expect(lines[2], startsWith('write_rules_version '));
    });

    test('a source not in the config is not read', () async {
      final out = StringBuffer();
      await printSubscribedKinds([
        '--start-kind=station-start',
        '--config=${config(['slack'])}',
      ], standardOutput: out);
      final kinds = out.toString().split('\n')[0].split(' ');
      expect(kinds, contains('slack-event'));
      expect(kinds, isNot(contains('test-event')));
    });

    test('refuses a repeated option or a missing one with 64', () async {
      for (final arguments in [
        ['--start-kind=a', '--start-kind=b', '--config=c'],
        ['--start-kind=a'],
        ['--config=c'],
      ]) {
        final err = StringBuffer();
        final code = await printSubscribedKinds(arguments, standardError: err);
        expect(code, 64, reason: '$arguments');
        expect(
          '$err',
          'usage: subscribed_kinds --start-kind=KIND --config=PATH\n',
        );
      }
    });

    test('stops with 78 on a config it can\'t read', () async {
      final err = StringBuffer();
      final code = await printSubscribedKinds([
        '--start-kind=station-start',
        '--config=${config([])}',
      ], standardError: err);
      expect(code, 78);
      expect('$err', startsWith('abort: the config is not one this reads: '));
    });
  });

  group('runDockingStationCommand', () {
    Future<(int, String)> run(List<String> arguments) async {
      final err = StringBuffer();
      final code = await runDockingStationCommand(
        arguments,
        standardError: err,
      );
      return (code, '$err');
    }

    test('refuses an unknown argument with 64', () async {
      expect(await run(['--nope=1']), (
        64,
        'abort: unknown argument: --nope=1\n',
      ));
    });

    test('refuses a missing option with 64', () async {
      expect(await run(['--read-socket=r']), (
        64,
        'abort: --write-socket is required\n',
      ));
    });

    test('stops with 78 on a makeup file it can\'t read', () async {
      final missing = '${dir.path}/no-such-makeup-file.json';
      final (code, err) = await run([
        '--read-socket=r',
        '--write-socket=w',
        '--config=c',
        '--trajectory-makeup=$missing',
        '--start-kind=station-start',
      ]);
      expect(code, 78);
      expect(err, startsWith('abort: the makeup file could not be read: '));
    });
  });

  test('runCloseTrajectoryCommand refuses a blank reason with 64', () async {
    final err = StringBuffer();
    final code = await runCloseTrajectoryCommand([
      '--read-socket=r',
      '--write-socket=w',
      '--start-kind=station-start',
      '--trajectory=${'ab' * 32}',
      '--operator=nick',
      '--reason= ',
    ], standardError: err);
    expect((code, '$err'), (64, 'close_trajectory: --reason is blank\n'));
  });

  test(
    'runWriteRulesVersionCommand refuses a bad --resend-after with 64',
    () async {
      final err = StringBuffer();
      final code = await runWriteRulesVersionCommand([
        '--read-socket=r',
        '--write-socket=w',
        '--rules-table=t',
        '--resend-after=zz',
      ], standardError: err);
      expect(
        (code, '$err'),
        (
          64,
          'write_rules_version: --resend-after "zz" is not an entry id or '
              '"first"\n',
        ),
      );
    },
  );
}
