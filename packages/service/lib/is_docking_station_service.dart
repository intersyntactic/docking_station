/// The docking station: how it decides each event ([decide], under the rules
/// passed in, [DecidesWhichAddressStartsAMission] and [TurnRule];
/// [DecidedSoFar], what its decisions add up to when read back;
/// [runDockingStation], which reads the logbook and sends each decision to
/// it), and the rules it runs under for now: a list of the addresses in
/// external systems let in and of the platforms let in whole, the trajectory
/// makeup each mission they start begins with, and a message starting a turn
/// when it is for the agent.
///
/// The list and the turn rule stand in for calls still open, where a new
/// chat or channel comes in by a rule rather than by a person's yes. Which
/// makeup a mission gets is chosen by the address it is: a channel or a
/// chat. What may leave the machine is not here: it is the newest
/// `rules-version` entry's, which the flight director reads.
///
/// Its commands are functions that return an exit code, each run by a
/// program in `bin/`. It runs no translator: each relay translates what it
/// receives and records the translations, which the docking station reads.
/// The entries it writes are is_docking_station_entries's.
library;

import 'package:checked_json/checked_json.dart'
    show JsonFieldException, JsonObject, VouchedJsonValue, WantedPhrase;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, PlatformName, missionAddress;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_flight_rules/is_flight_rules.dart' show TrajectoryMakeup;

import 'src/proposes_an_action.dart';
import 'src/refusal_of_operator_file.dart';
import 'src/rules.dart';

export 'src/close_by_operator.dart';
export 'src/commands/close_trajectory_command.dart';
export 'src/commands/docking_station_command.dart';
export 'src/commands/subscribed_kinds_command.dart';
export 'src/commands/write_rules_version_command.dart';
export 'src/decide.dart';
export 'src/decided.dart';
export 'src/refusal_of_operator_file.dart';
export 'src/rules.dart';
export 'src/run.dart';
export 'src/write_rules_version.dart';

/// The addresses in external systems whose missions come in, each under the
/// trajectory makeup [makeups] gives its address. A channel on the list lets
/// in each of its threads, as the mission they sit in; a chat on the list
/// lets itself in. A platform let in whole lets in every address on it, each
/// still its own mission. Anything else is not taken in.
///
/// The list is read from the service's config file, a JSON object:
///
///     {"sources": ["teams", ...],
///      "addressesLetIn": ["teams:19:abc@thread.tacv2", ...],
///      "platformsLetInWhole": ["xflow", ...]}
///
/// whose `sources` [relayedEventSourcesIn] reads. `platformsLetInWhole` may
/// be left out, and `addressesLetIn` may be empty only beside it. Whoever can
/// get a message through a platform's relay can start a mission on a platform
/// let in whole, so its relay must take messages only from people or devices
/// the operator enrolled.
///
/// Read strictly: an unknown key, an address or platform that isn't one or is
/// named twice, or a file that lets nothing in refuses the whole file, since
/// a service that started with half a list would turn away missions nobody
/// meant to.
final class AddressesLetIn implements DecidesWhichAddressStartsAMission {
  AddressesLetIn._(this.addresses, this.platformsLetInWhole, this.makeups);

  /// The list in [config], the config file's contents, with [makeups] for
  /// the missions it lets in, checked against [sources], the config's
  /// sources as [relayedEventSourcesIn] read them. Throws a
  /// [RefusalOfOperatorFile] naming what is wrong, including an address on a
  /// platform none of [sources] is, or such a platform let in whole, which no
  /// delivery could ever name; an address on a platform let in whole, which
  /// reads as if only that address were let in; and a makeup given for an
  /// address not let in, which no mission could ever start with.
  factory AddressesLetIn.parse(
    String config, {
    required Set<RelayedEventSource> sources,
    required TrajectoryMakeupByMissionAddress makeups,
  }) => readingOperatorFile(() {
    final json = operatorFileAsObject(config);
    _onlyKeys(json, _configKeys, 'the config');
    final addresses = <AddressInExternalSystem>{};
    for (final (i, text) in json.strings('addressesLetIn').indexed) {
      final address =
          AddressInExternalSystem.parse(text) ??
          (throw JsonFieldException.at(
            json.path.named('addressesLetIn').element(i),
            const WantedPhrase(
              'addresses: a system, a colon and its id, such as '
              'teams:19:abc@thread.v2',
            ),
          ));
      if (!addresses.add(address)) {
        throw RefusalOfOperatorFile('$address is named twice');
      }
    }
    final platformsLetInWhole = <PlatformName>{};
    if (json.keys.contains('platformsLetInWhole')) {
      for (final (i, text) in json.strings('platformsLetInWhole').indexed) {
        final platform =
            PlatformName.parse(text) ??
            (throw JsonFieldException.at(
              json.path.named('platformsLetInWhole').element(i),
              const WantedPhrase(
                'a platform: lower-case letters, digits and dashes, such as '
                'xflow',
              ),
            ));
        if (!platformsLetInWhole.add(platform)) {
          throw RefusalOfOperatorFile(
            'the platform ${platform.value} is named twice',
          );
        }
      }
      if (platformsLetInWhole.isEmpty) {
        throw const RefusalOfOperatorFile(
          'platformsLetInWhole names no platform',
        );
      }
    }
    if (addresses.isEmpty && platformsLetInWhole.isEmpty) {
      throw const RefusalOfOperatorFile('addressesLetIn names no address');
    }
    // A relay may name only addresses on its own platform, so an address on
    // a platform no source is could never arrive.
    final platforms = {for (final source in sources) source.platform};
    for (final address in addresses) {
      if (!platforms.contains(address.platform)) {
        throw RefusalOfOperatorFile(
          '$address is on the platform ${address.platform.value}, which no '
          'source in sources is',
        );
      }
      if (platformsLetInWhole.contains(address.platform)) {
        throw RefusalOfOperatorFile(
          'addressesLetIn names $address, but platformsLetInWhole already '
          'lets in every address on ${address.platform.value}',
        );
      }
    }
    for (final platform in platformsLetInWhole) {
      if (!platforms.contains(platform)) {
        throw RefusalOfOperatorFile(
          'platformsLetInWhole names ${platform.value}, which no source in '
          'sources is',
        );
      }
    }
    final letIn = AddressesLetIn._(
      Set.unmodifiable(addresses),
      Set.unmodifiable(platformsLetInWhole),
      makeups,
    );
    for (final address in makeups.byMissionAddress.keys) {
      if (!letIn._letsIn(address)) {
        throw RefusalOfOperatorFile(
          'the makeup file gives a makeup for $address, which the config '
          'does not let in',
        );
      }
    }
    return letIn;
  });

  /// The addresses on the list.
  final Set<AddressInExternalSystem> addresses;

  /// The platforms whose every address is let in, as well as [addresses].
  final Set<PlatformName> platformsLetInWhole;

  /// The trajectory makeup each mission taken in starts with.
  final TrajectoryMakeupByMissionAddress makeups;

  /// The addresses the makeup file names that are let in only because their
  /// platform is let in whole. No list says these are the addresses meant, so
  /// a mistyped one can't be refused: its mission gets the default makeup.
  /// The docking station names them at start for the operator to check.
  List<AddressInExternalSystem> get makeupAddressesNotListed => [
    for (final address in makeups.byMissionAddress.keys)
      if (!addresses.contains(address)) address,
  ];

  @override
  TrajectoryMakeup? takeIn(AdmissibleEvent first) {
    final mission = missionAddress(
      address: first.addressInExternalSystem,
      containingAddress: first.containingAddress,
    );
    return _letsIn(mission) ? makeups.forMission(mission) : null;
  }

  bool _letsIn(AddressInExternalSystem mission) =>
      addresses.contains(mission) ||
      platformsLetInWhole.contains(mission.platform);
}

/// The makeup file: the trajectory makeup a mission starts with, by the
/// address it is, and the one every other mission gets.
///
///     {"default": <makeup>,
///      "byMissionAddress": {"teams:...": <makeup>, ...}}
///
/// `<makeup>` is what flight_rules' [TrajectoryMakeup.fromJson] reads. Read
/// strictly: an unknown key at the top, a missing default, a key that isn't
/// an address or is named twice, a makeup that isn't one, or a given tool
/// that proposes nothing the flight director reads, throws a
/// [RefusalOfOperatorFile] naming the part, so a typo stops the service before
/// any mission starts with it.
final class TrajectoryMakeupByMissionAddress {
  TrajectoryMakeupByMissionAddress._(this.defaultMakeup, this.byMissionAddress);

  /// The makeup file's contents, [text], read strictly.
  factory TrajectoryMakeupByMissionAddress.parse(
    String text,
  ) => readingOperatorFile(() {
    final json = operatorFileAsObject(text);
    _onlyKeys(json, const {'default', 'byMissionAddress'}, 'the makeup file');
    // The operator wrote the whole makeup file; no sender shapes any of it.
    final defaultMakeup = TrajectoryMakeup.fromJson(
      VouchedJsonValue.notWrittenBySender(json.value('default')),
      check: proposesAnActionTheFlightDirectorReads,
    );
    final byMissionAddress = <AddressInExternalSystem, TrajectoryMakeup>{};
    for (final (:where, :key, value: makeup)
        in json.object('byMissionAddress').decodedFields((value) => value)) {
      final address =
          AddressInExternalSystem.parse(key) ??
          (throw JsonFieldException.at(
            where,
            const WantedPhrase(
              'keyed by an address: a system, a colon and its id',
            ),
          ));
      if (byMissionAddress.containsKey(address)) {
        throw JsonFieldException.at(
          where,
          const WantedPhrase('an address not named before'),
        );
      }
      byMissionAddress[address] = TrajectoryMakeup.fromJson(
        VouchedJsonValue.notWrittenBySender(makeup),
        check: proposesAnActionTheFlightDirectorReads,
      );
    }
    return TrajectoryMakeupByMissionAddress._(
      defaultMakeup,
      Map.unmodifiable(byMissionAddress),
    );
  });

  /// The makeup for a mission the file names no address for.
  final TrajectoryMakeup defaultMakeup;

  /// The makeup for each mission address the file names.
  final Map<AddressInExternalSystem, TrajectoryMakeup> byMissionAddress;

  /// The makeup the mission [address] starts with.
  TrajectoryMakeup forMission(AddressInExternalSystem address) =>
      byMissionAddress[address] ?? defaultMakeup;
}

/// A message starts a turn when it is for the agent. Its module says so
/// from the platform: said where every message is, mentioning the agent,
/// or quoting one of the agent's posts. Otherwise the docking station says
/// so from what it holds: said by a person at an address whose trajectory
/// is open, which continues that conversation. A bot's message there, the
/// agent's own post among them, or one whose author its module can't tell,
/// goes on the trajectory and starts no turn, so the agent never answers
/// itself. With no trajectory open, only the module's word starts one.
final class StartsATurnWhenForTheAgent implements TurnRule {
  const StartsATurnWhenForTheAgent();

  @override
  bool startsTurn(MessageSaid said, WhereSaidGoes where) =>
      switch (said.forTheAgent) {
        WhetherForTheAgent.everyMessageHereIsForTheAgent ||
        WhetherForTheAgent.mentionsTheAgent ||
        WhetherForTheAgent.quotesAPostOfTheAgents => true,
        WhetherForTheAgent.notForTheAgent ||
        WhetherForTheAgent.notKnown => switch ((where, said.byAPerson)) {
          (SaidGoesOnTrajectory(), WhetherSaidByAPerson.saidByAPerson) => true,
          _ => false,
        },
      };
}

/// The keys the config file may have: [relayedEventSourcesIn] reads the first,
/// [waitBeforeClosingStoppedTrajectoryIn] the last, and [AddressesLetIn.parse]
/// the others.
const _configKeys = {
  'sources',
  'addressesLetIn',
  'platformsLetInWhole',
  'secondsBeforeClosingStoppedTrajectory',
};

/// How long the docking station leaves a trajectory the deck chief stopped
/// open, so that its conversation can be told, before closing it: [config]'s
/// `secondsBeforeClosingStoppedTrajectory`, a whole number of seconds, or 30
/// when it has none. Nothing can be posted on a closed trajectory.
///
/// Read strictly: an unknown key, or anything but a whole number of 0 or more,
/// throws a [RefusalOfOperatorFile].
Duration waitBeforeClosingStoppedTrajectoryIn(String config) =>
    readingOperatorFile(() {
      final json = operatorFileAsObject(config);
      _onlyKeys(json, _configKeys, 'the config');
      if (!json.has('secondsBeforeClosingStoppedTrajectory')) {
        return const Duration(seconds: 30);
      }
      final seconds = json.integer('secondsBeforeClosingStoppedTrajectory');
      if (seconds < 0) {
        throw const RefusalOfOperatorFile(
          'secondsBeforeClosingStoppedTrajectory is less than 0',
        );
      }
      return Duration(seconds: seconds);
    });

/// The sources whose relayed deliveries the docking station reads, from
/// [config], the config file's contents: its `sources`, a list of source
/// names such as `teams`. Adding a source is this line, a sender-table line
/// for its relay and a `reads:` grant for the docking station, and no
/// release of it.
///
/// Read strictly: an unknown key, a name that isn't a source's, a source
/// named twice, or an empty list throws a [RefusalOfOperatorFile] naming what
/// is wrong, since a docking station reading no source decides nothing.
Set<RelayedEventSource> relayedEventSourcesIn(
  String config,
) => readingOperatorFile(() {
  final json = operatorFileAsObject(config);
  _onlyKeys(json, _configKeys, 'the config');
  final sources = <RelayedEventSource>{};
  for (final (i, text) in json.strings('sources').indexed) {
    final source =
        RelayedEventSource.parse(text) ??
        (throw JsonFieldException.at(
          json.path.named('sources').element(i),
          const WantedPhrase(
            'a source: lower-case letters, digits and dashes, such as teams',
          ),
        ));
    if (!sources.add(source)) {
      throw RefusalOfOperatorFile('the source ${source.value} is named twice');
    }
  }
  if (sources.isEmpty) {
    throw const RefusalOfOperatorFile('sources names no source');
  }
  return Set.unmodifiable(sources);
});

void _onlyKeys(JsonObject json, Set<String> allowed, String what) {
  for (final key in json.keys) {
    if (!allowed.contains(key)) {
      throw RefusalOfOperatorFile('$what has a key it does not take: $key');
    }
  }
}
