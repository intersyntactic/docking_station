/// The docking station as a service: it reads the logbook through its read
/// socket, decides each event, and sends each decision through its write
/// socket.
///
///   docking_station
///     --read-socket=PATH                   the logbook's read socket
///     --write-socket=PATH                  the logbook's write socket
///     --config=/etc/.../config.json        the sources read and the
///                                          addresses let in, and the
///                                          wait before closing what the
///                                          deck chief stopped, as
///                                          [relayedEventSourcesIn],
///                                          [AddressesLetIn] and
///                                          [waitBeforeClosingStoppedTrajectoryIn]
///                                          read them
///     --trajectory-makeup=/etc/.../trajectory-makeup.json
///                                          the trajectory makeup each
///                                          mission starts with, read as
///                                          [TrajectoryMakeupByMissionAddress]
///     --start-kind=KIND                    the kind of the start entry,
///                                          written once at setup
///
/// It decides nothing until the logbook holds a `rules-version` entry,
/// which [runWriteRulesVersionCommand] writes.
library;

import 'dart:io';

import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;

import '../../is_docking_station_service.dart'
    show
        AddressesLetIn,
        RefusalOfOperatorFile,
        StartsATurnWhenForTheAgent,
        TrajectoryMakeupByMissionAddress,
        relayedEventSourcesIn,
        waitBeforeClosingStoppedTrajectoryIn;
import '../run.dart';

const _options = {
  'read-socket',
  'write-socket',
  'config',
  'trajectory-makeup',
  'start-kind',
};

/// Runs the docking station under [arguments], and returns the exit code it
/// stops with; it writes what it says to [standardError], stderr unless
/// given.
///
/// It returns non-zero whenever the docking station stops: it should run
/// for as long as the logbook does, so the service manager starts it again,
/// and it reads back whatever got in. Except for what a restart can't
/// change: 64 for bad arguments, 78 for a config or makeup file it can't
/// read, 65 for a logbook it can't go on from (a second start entry, a
/// decision before the first or one it can't read, a refused decision), and
/// 69 for a relay's delivery whose head is in a format newer than this build
/// reads, which only a deploy of a newer build gets past. The service
/// manager is told not to restart on 65 or 69.
///
/// Anything else it throws, to be left uncaught so the program exits 255
/// with it printed and is started again: a [StateError] for a decision that
/// may or may not be in, a [ReadFailure] for the read socket gone.
Future<int> runDockingStationCommand(
  List<String> arguments, {
  StringSink? standardError,
}) async {
  final err = standardError ?? stderr;
  int abort(String why, int code) {
    err.writeln('abort: $why');
    return code;
  }

  final given = <String, String>{};
  for (final argument in arguments) {
    final match = RegExp(r'^--([a-z-]+)=(.+)$').firstMatch(argument);
    final name = match?.group(1);
    if (match == null || name == null || !_options.contains(name)) {
      return abort('unknown argument: $argument', 64);
    }
    if (given.containsKey(name)) return abort('--$name given twice', 64);
    given[name] = match.group(2)!;
  }
  for (final name in _options) {
    if (!given.containsKey(name)) return abort('--$name is required', 64);
  }

  final startKind = Kind.parse(given['start-kind']!);
  if (startKind == null) {
    return abort('--start-kind "${given['start-kind']}" is not a kind', 64);
  }
  final makeups = await _read(
    given['trajectory-makeup']!,
    'the makeup file',
    TrajectoryMakeupByMissionAddress.parse,
    abort,
  );
  if (makeups == null) return 78;
  final sources = await _read(
    given['config']!,
    'the config',
    relayedEventSourcesIn,
    abort,
  );
  if (sources == null) return 78;
  final addressesLetIn = await _read(
    given['config']!,
    'the config',
    (text) => AddressesLetIn.parse(text, sources: sources, makeups: makeups),
    abort,
  );
  if (addressesLetIn == null) return 78;

  final waitBeforeClosingStopped = await _read(
    given['config']!,
    'the config',
    waitBeforeClosingStoppedTrajectoryIn,
    abort,
  );
  if (waitBeforeClosingStopped == null) return 78;

  final reader = LogbookReader(given['read-socket']!);
  final writer = LogbookWriter(given['write-socket']!);
  err.writeln(
    'docking station: reading ${sources.map((s) => s.value).join(', ')}; '
    '${addressesLetIn.addresses.length} addresses let in, '
    '${_letInWhole(addressesLetIn)}'
    'start entry of kind $startKind',
  );
  for (final address in addressesLetIn.makeupAddressesNotListed) {
    err.writeln(
      'docking station: check this address in the makeup file, since its '
      'platform is let in whole and a mistyped one is not refused: $address',
    );
  }
  try {
    await runDockingStation(
      subscribe: (kinds) => reader.subscribe(kinds: kinds),
      send: writer.write,
      startKind: startKind,
      sources: sources,
      missions: addressesLetIn,
      turns: const StartsATurnWhenForTheAgent(),
      waitBeforeClosingStopped: waitBeforeClosingStopped,
    );
  } on LogbookNoRestartChanges catch (e) {
    return abort(e.why, 65);
  } on RelayedTranslationNewerThanThisReads catch (e) {
    return abort('stopped until a newer build is deployed: $e', 69);
  }
  return abort('stopped: the logbook\'s subscription ended', 1);
}

/// The platforms [letIn] lets in whole, for the line said at start; nothing
/// when there are none.
String _letInWhole(AddressesLetIn letIn) => letIn.platformsLetInWhole.isEmpty
    ? ''
    : 'every address on '
          '${letIn.platformsLetInWhole.map((p) => p.value).join(', ')} let in, ';

/// [path]'s contents as [read] reads them, or null once [abort] has said
/// why, naming [what].
Future<T?> _read<T extends Object>(
  String path,
  String what,
  T Function(String) read,
  int Function(String why, int code) abort,
) async {
  final String text;
  try {
    text = await File(path).readAsString();
  } on FileSystemException catch (e) {
    abort('$what could not be read: ${e.message}', 78);
    return null;
  }
  try {
    return read(text);
  } on RefusalOfOperatorFile catch (e) {
    abort('$what is not one this reads: ${e.why}', 78);
    return null;
  }
}
