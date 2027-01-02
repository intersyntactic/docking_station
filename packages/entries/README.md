# is_docking_station_entries

The logbook entries the docking station writes, and what other
parts of intersyntactic import to read them. Nothing of how it decides.

Formerly `is_docking_station_format`; its 0.33.0 and this package's 0.34.0
are the same code. Move a dependency by changing the package name in
`pubspec.yaml` to `is_docking_station_entries: ^0.34.0`, and
`package:is_docking_station_format/` to `package:is_docking_station_entries/`
in imports, with `is_docking_station_format.dart` becoming
`is_docking_station_entries.dart`. `trajectory_followers.dart` keeps its name.

It lives in the docking_station repo, in `packages/entries`, beside the
service that writes these entries.

The docking station reads events from the logbook in order and decides, for
each, whether it comes into a mission and on which trajectory. A reader of
the logbook, such as trajectory_runner, agent_loop or the flight director, reads the
decisions it recorded, without needing its engine. So this package holds
exactly what the station writes and its encoding in the logbook. How the
docking station decides (`decide`, what it has decided so far, its rules,
and the loop that runs it) lives in the docking station service, which
nothing else imports.

The translated event an admission carries, the cases it can be, and the
`TranslatesRelayedEvents` interface a module implements to make one, are
is_relayed_event_vocabulary's: a module writes them, not the station.
This package uses them but does not export them.

## Decisions out

The docking station records one entry per event, each of a kind in
`DockingStationEntryKind.decisions`. A relay records one entry for each
event it translated, so a decision names its event by that entry's hash,
written `"event": <hex>`. A close by an operator, or of a trajectory the
deck chief stopped or refused, is at no event:

| Entry kind | Decision |
|---|---|
| `event-admitted-to-mission` | One of `EventAdmittedToMission`'s cases, each holding only the events that may go where it says: something said on a trajectory (`SaidOnTrajectory`) or starting one (`SaidStartsTrajectory`), a change or verdict on a trajectory (`EventAboutEarlierMessageOnTrajectory`), a join into a mission (`JoinIntoMission`) or starting one (`JoinStartsMission`). Only something said that starts a turn starts a trajectory |
| `event-not-admitted-to-mission` | One of `EventNotAdmittedToMission`'s cases; `why` says which |
| `trajectory-closed` | One of `TrajectoryClosed`'s cases: a person at the address asked (`TrajectoryClosedBecausePersonAsked`), an operator closed it from outside the conversation (`TrajectoryClosedByOperator`), or the deck chief had stopped it or refused it at start, so no agent runs on it (`TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt`, which names the deck chief's entry) |
| `mission-ended` | `MissionEnded`: a mission is over |

`decodeDecision` reads any of them back, strictly: an entry it doesn't
recognise, an extra field included, is null.

A `call-settings-chosen` entry is not a decision: it is a person's choice of
the account, model and effort a trajectory's model calls go out as,
`CallSettingsChosen`, with its own `toJson` and `fromJson`. The effort is
always a level. It names the event the person acted in, by its relay's
entry, and no trajectory: a follower takes the trajectory from the docking station's
admission of that event. Only the service's user may write it, and the
flight director judges it against the newest rules version.

## For followers of trajectories: `trajectory_followers.dart`

`package:is_docking_station_entries/trajectory_followers.dart` reads any logbook
entry for what a follower of trajectories acts on, as one case of
`DecisionReadForTrajectoryFollowers`:

| Case | The entry |
|---|---|
| `RulesVersionRead` | is a version of the rules table, named by the entry's hash |
| `CallSettingsChosenRead` | is a person's choice of a trajectory's account, model and effort (`CallSettingsChosen`), named by the entry's hash, for the flight director to judge |
| `TrajectoryStarts` | admits an event and starts a trajectory with it: its mission, address, makeup and post endpoint |
| `EventGoesOnTrajectory` | admits an event onto a trajectory already started |
| `EventJoinsMission` | admits an event into a mission and starts no trajectory: a join |
| `EventNotAdmittedRead` | admits nothing |
| `MissionEndedRead` | ends a mission |
| `TrajectoryClosedRead` | closes a trajectory, whoever asked |
| `NotADecision` | is of a kind the docking station never writes |
| `UnreadableTrajectoryStart` | starts a trajectory, but its makeup, post endpoint or addresses can't be read: refuse that trajectory |
| `UnreadableEventOnTrajectory` | admits something onto a trajectory, but can't be read: stop that trajectory, and remember it, since more may follow |
| `UnreadableTrajectoryClose` | closes a trajectory, but the rest can't be read: take it as the close |
| `UnreadableMissionEnd` | ends a mission, but the rest can't be read: take it as the end of whatever is open in it |
| `UnreadableRulesVersion` | is a version of the rules table that can't be read: grant and start nothing until one that can |
| `OtherEntryUnreadable` | is of a kind the docking station writes, or has no header, and is none of the above: stop |

The flight director and the trajectory runner read with it. It never decodes the
translated event, which is what strangers sent, and a test walks its import
graph to hold that. The unreadable cases are all
`UnreadableForTrajectoryFollowers`, and none may be passed over. The operator writes rules version 1
before the docking station admits anything, so a start met before any rules
version is one to stop on too.

## Versions

Each release is tagged `is_docking_station_entries-vX.Y.Z` on the commit it is
published from; see `CHANGELOG.md`. Versions up to 0.30.0 were published as
`is_docking_station_api` and are tagged `is_docking_station_api-vX.Y.Z` in
the docking_station_api repo.
