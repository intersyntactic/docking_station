# is_docking_station_format

The format of the logbook entries the docking station writes, and what other
parts of intersyntactic import to read them. Nothing of how it decides.

Formerly `is_docking_station_api`; its 0.30.0 and this package's 0.31.0 are
the same code. Move a dependency by changing the package name in
`pubspec.yaml` to `is_docking_station_format: ^0.31.0`, and
`package:is_docking_station_api/` to `package:is_docking_station_format/` in
imports, with `is_docking_station_api.dart` becoming
`is_docking_station_format.dart`. `trajectory_followers.dart` keeps its name.

It lives in the docking_station repo, in `packages/format`, beside the
service that writes these entries.

The docking station reads events from the logbook in order and decides, for
each, whether it comes into a mission and on which trajectory. Two sides
need its words without needing its engine:

- **A module**, such as the Teams module, describes each event its relay
  recorded. It implements `TranslatesRelayedEvents`, which turns each
  `RelayedEvent` into a `TranslatedEvent` in the docking station's terms.
  `RelayedEvent`, `RelayedEventSource` and `EventKey` come from
  is_relayed_event_vocabulary, which a module depends on directly; this
  package uses them but does not export them.
- **A reader of the logbook**, such as trajectory_runner, agent_loop or the
  airlock, reads the decisions the docking station recorded.

So this package holds exactly those words and their encoding in the logbook.
How the docking station decides (`decide`, what it has decided so far, its
rules, and the loop that runs it) lives in the docking station service,
which nothing else imports.

## Translated events in

For each event a module's translator names the address it belongs to, what that
address sits within (the channel a thread is in, or nothing), who it comes
from, the bot it was sent to as the external system verified it
(`addressedTo`), its event key (what "never decided twice" compares), and
what it is:

| Case | What it is |
|---|---|
| `MessageSaid` | Something said, with the `UserSaid` node the trajectory appends |
| `MessageChanged` | An edit, delete or restore of an earlier message |
| `ActorsJoinedAddress` | People or the agent joined an address |
| `ShownMessageJudged` | A person's verdict on something the agent showed them |
| `PersonChoseCallSettings` | A person's choice of the sign-in, model and effort the trajectory's model calls go out as, made on a message |
| `PersonAskedToCloseTrajectory` | A person asked to close the trajectory at an address |
| `NothingToAdmit` | Anything the module doesn't carry |

`encodeTranslatedEvent` and `decodeTranslatedEvent` write and read a
translated event as the decision entries carry it, under `translatedEvent`,
strictly.

A translator's `step` gives one `StepTaken` per event:

| Case | What it means |
|---|---|
| `EventTranslated` | The event as a translated event above, and the state after it |
| `EventUnreadable` | A body this translator's version of the wire doesn't read; decided once, not admitted, with the state unchanged and no reason kept |
| `TranslatorBehindRelay` | The event is a newer version of the wire than this translator reads; nothing decides it until a translator that reads it is deployed |

A throw from `step` is a bug, never how a translator says it can't read
something.

## Decisions out

The docking station records one entry per event, each of a kind in
`DockingStationEntryKind.decisions`. An operator's close is the one decision
at no event:

| Entry kind | Decision |
|---|---|
| `event-admitted-to-mission` | One of `EventAdmittedToMission`'s cases, each holding only the events that may go where it says: something said on a trajectory (`SaidOnTrajectory`) or starting one (`SaidStartsTrajectory`), a change or verdict on a trajectory (`EventAboutEarlierMessageOnTrajectory`), a join into a mission (`JoinIntoMission`) or starting one (`JoinStartsMission`). Only something said that starts a turn starts a trajectory |
| `event-not-admitted-to-mission` | One of `EventNotAdmittedToMission`'s cases; `why` says which |
| `trajectory-closed` | One of `TrajectoryClosed`'s cases: a person at the address asked (`TrajectoryClosedBecausePersonAsked`), or an operator closed it from outside the conversation (`TrajectoryClosedByOperator`) |
| `mission-ended` | `MissionEnded`: a mission is over |

`decodeDecision` reads any of them back, strictly: an entry it doesn't
recognise, an extra field included, is null.

A `call-settings-chosen` entry is not a decision: it is a person's choice of
the sign-in, model and effort a trajectory's model calls go out as,
`CallSettingsChosen`, with its own `toJson` and `fromJson`. The effort is
always a level. It names the relayed `event` the person acted in and no
trajectory: a follower takes the trajectory from the docking station's
admission of that event. Only the service's user may write it, and the
airlock judges it against the newest rules version.

## For followers of trajectories: `trajectory_followers.dart`

`package:is_docking_station_format/trajectory_followers.dart` reads any logbook
entry for what a follower of trajectories acts on, as one case of
`DecisionReadForTrajectoryFollowers`:

| Case | The entry |
|---|---|
| `RulesVersionRead` | is a version of the rules table, named by the entry's hash |
| `CallSettingsChosenRead` | is a person's choice of a trajectory's sign-in, model and effort (`CallSettingsChosen`), named by the entry's hash, for the airlock to judge |
| `TrajectoryStarts` | admits an event and starts a trajectory with it: its mission, address, makeup and reply endpoint |
| `EventGoesOnTrajectory` | admits an event onto a trajectory already started |
| `EventJoinsMission` | admits an event into a mission and starts no trajectory: a join |
| `EventNotAdmittedRead` | admits nothing |
| `MissionEndedRead` | ends a mission |
| `TrajectoryClosedRead` | closes a trajectory, whoever asked |
| `NotADecision` | is of a kind the docking station never writes |
| `UnreadableForTrajectoryFollowers` | is of a decision kind, but not as the docking station writes it |

The airlock and the trajectory runner read with it. It never decodes the
translated event, which is what strangers sent, and a test walks its import
graph to hold that. A reader that enforces rules stops on
`UnreadableForTrajectoryFollowers`. The operator writes rules version 1
before the docking station admits anything, so a start met before any rules
version is one to stop on too.

## Versions

Each release is tagged `is_docking_station_format-vX.Y.Z` on the commit it is
published from; see `CHANGELOG.md`. Versions up to 0.30.0 were published as
`is_docking_station_api` and are tagged `is_docking_station_api-vX.Y.Z` in
the docking_station_api repo.
