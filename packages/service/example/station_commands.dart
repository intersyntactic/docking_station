/// How a program runs the service's commands, here with no translators, so
/// the docking station reads no relayed events. The deployed programs are
/// built in infra's docking_station_with_translators with its list of
/// translators. CI compiles this one, which catches a dependency that
/// breaks the build but not the analyzer.
///
/// ```
/// dart run example/station_commands.dart <command> [--option=value ...]
/// ```
library;

import 'dart:io';

import 'package:is_docking_station_format/is_docking_station_format.dart'
    show TranslatesRelayedEvents;
import 'package:is_docking_station_service/is_docking_station_service.dart';

/// The commands, by the name each is run as.
enum StationCommand {
  dockingStation('docking_station'),
  subscribedKinds('subscribed_kinds'),
  closeTrajectory('close_trajectory'),
  writeRulesVersion('write_rules_version'),
  translateRecordedEvents('translate_recorded_events');

  const StationCommand(this.commandName);

  /// The name the command is run as.
  final String commandName;

  /// The command named [name], or null when none is.
  static StationCommand? parse(String name) {
    for (final command in values) {
      if (command.commandName == name) return command;
    }
    return null;
  }
}

const _translators = <TranslatesRelayedEvents<Object?>>[];

Future<void> main(List<String> arguments) async {
  final command = arguments.isEmpty ? null : StationCommand.parse(arguments[0]);
  if (command == null) {
    stderr.writeln(
      'usage: station_commands '
      '<${[for (final c in StationCommand.values) c.commandName].join('|')}> '
      '[--option=value ...]',
    );
    exit(64);
  }
  final rest = arguments.sublist(1);
  exit(switch (command) {
    StationCommand.dockingStation => await runDockingStationCommand(
      rest,
      translators: _translators,
    ),
    StationCommand.subscribedKinds => printSubscribedKinds(
      rest,
      translators: _translators,
    ),
    StationCommand.closeTrajectory => await runCloseTrajectoryCommand(rest),
    StationCommand.writeRulesVersion => await runWriteRulesVersionCommand(rest),
    StationCommand.translateRecordedEvents =>
      await runTranslateRecordedEventsCommand(rest, translators: _translators),
  });
}
