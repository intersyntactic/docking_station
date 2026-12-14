// The commands' answers to arguments they refuse, and the kinds
// printSubscribedKinds prints for the translators passed in.
import 'dart:io';

import 'package:is_docking_station_format/is_docking_station_format.dart';
import 'package:is_docking_station_service/is_docking_station_service.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEvent, RelayedEventSource;
import 'package:test/test.dart';

void main() {
  const translators = <TranslatesRelayedEvents<Object?>>[_Translator()];

  group('printSubscribedKinds', () {
    test('prints each command\'s kinds, the station\'s with its sources\'', () {
      final out = StringBuffer();
      final code = printSubscribedKinds(
        ['--start-kind=station-start'],
        translators: translators,
        standardOutput: out,
      );
      expect(code, 0);
      final lines = out.toString().split('\n');
      expect(lines.last, '');
      expect(lines, hasLength(4));
      expect(lines[0], startsWith('docking_station '));
      expect(lines[0].split(' '), contains('test-event'));
      expect(lines[0].split(' '), contains('station-start'));
      expect(lines[1], startsWith('close_trajectory '));
      expect(lines[2], startsWith('write_rules_version '));
    });

    test('without the translators, the station reads no source\'s kind', () {
      final out = StringBuffer();
      printSubscribedKinds(
        ['--start-kind=station-start'],
        translators: const [],
        standardOutput: out,
      );
      expect(
        out.toString().split('\n')[0].split(' '),
        isNot(contains('test-event')),
      );
    });

    test('refuses anything but one --start-kind with 64', () {
      final err = StringBuffer();
      final code = printSubscribedKinds(
        ['--start-kind=a', '--start-kind=b'],
        translators: translators,
        standardError: err,
      );
      expect(code, 64);
      expect('$err', 'usage: subscribed_kinds --start-kind=KIND\n');
    });
  });

  group('runDockingStationCommand', () {
    Future<(int, String)> run(List<String> arguments) async {
      final err = StringBuffer();
      final code = await runDockingStationCommand(
        arguments,
        translators: translators,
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
      final missing = '${Directory.systemTemp.path}/no-such-makeup-file.json';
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

  test(
    'runTranslateRecordedEventsCommand takes only translated sources',
    () async {
      final err = StringBuffer();
      final code = await runTranslateRecordedEventsCommand(
        ['--expect-source=teams'],
        translators: translators,
        standardError: err,
      );
      expect(
        (code, '$err'),
        (
          64,
          'translate_recorded_events: --expect-source=teams is not one of the '
              'translated sources: test\n',
        ),
      );
    },
  );
}

/// Finds nothing to admit in any event of source `test`.
final class _Translator implements TranslatesRelayedEvents<int> {
  const _Translator();

  @override
  RelayedEventSource get source => RelayedEventSource.parse('test')!;

  @override
  int get start => 0;

  @override
  StepTaken<int> step(int state, RelayedEvent event) =>
      EventTranslated(state, const NothingToAdmit());
}
