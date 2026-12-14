# docking_station

The docking station is the core piece that lets the outside world into
trajectories. Something outside, such as Teams, sends bytes unasked. Its
relay records them in the logbook as an *event*: as they came, or, where
they can carry credentials, only the fields its translator reads. Which one
is the source's own choice, and only its translator reads them. The
docking station reads events from the logbook in order and decides, for each
one, whether it comes in and where it goes.

It is the airlock's opposite. The airlock decides what leaves a trajectory
for the world. The docking station decides what comes into one. On the way
back, it only says which address an answer goes to: sending the answer is an
effect, so the airlock decides that.

## This repo and its contract

This package is `is_docking_station_service`, never published: how the
docking station decides, the rules it runs under, and its commands. The
format of the entries it writes, what other repos import (the decisions
recorded, the settings choices, and their logbook encoding), is
`is_docking_station_format`, published to pub.dev from `packages/format`
beside it. The events a module translates for it, and the translator
interface, are is_relayed_event_vocabulary's.

The repo is a pub workspace of the two, under one `pubspec.lock` at the
root, so the service always builds against `packages/format` at the same
commit. Every other reader takes the format from pub.dev, so a service
version is tagged only on a commit whose `packages/format` version is
already published with the same contents. Each command is a
function that returns an exit code (`runDockingStationCommand`,
`printSubscribedKinds`, `runCloseTrajectoryCommand`,
`runWriteRulesVersionCommand`, `runTranslateRecordedEventsCommand`), and the
ones that read relayed events take the list of translators to read them
with. The programs are built in infra, by the package
`docking_station_with_translators`
(`intersyntactic-docking-station/station_with_translators/`), which chooses
the translators, depends on this repo by git at an
`is_docking_station_service-vX.Y.Z` tag (with `path: packages/service`), and is the only thing that imports
it. This repo has no `bin/`: `example/station_commands.dart` shows the
wiring, and CI compiles it. Every tag is `<package>-v<version>`, named for the package's pubspec
name: `docking_station_service-vX.Y.Z` for the service's versions up to
0.15.4, built from the `service/` folder, and `is_docking_station-v0.1.0`
to `v0.3.0` for the library this repo published before the engine moved
into the service.

## How a module takes part: it describes, and decides nothing

A module, such as the Teams module, takes part only by giving the docking
station a *translator* (`TranslatesRelayedEvents`). The docking station hands
the translator every event from the module's relay, in the logbook's order.
For each one, the translator says what it is in the docking station's terms.
The docking station never reads a module's bytes itself, and the module never
learns where anything went. The cases a translated event names are in
is_relayed_event_vocabulary.

A translator gives one answer per event and carries state from one event to
the next, which the docking station never looks inside, because some events
can only be translated with what came before. A quoted message's author is
known from earlier events, and an edit has to be matched to the message it
edits. On every start the docking station steps it again from the logbook's
beginning, so a translator must give the same answer for the same events in
the same order.

## Missions and trajectories

An address in an external system that holds threads, such as a Teams
channel, is a *mission*, and each of its threads is one of that mission's
*trajectories*. An address with no threads, such as a chat, is a mission
with one trajectory. A mission holds the people working in it and its
trajectories, and a trajectory is one agent's line of turns.

Whether an address with no mission yet starts one is the docking station's
first rule, `DecidesWhichAddressStartsAMission`. It is asked about the
outermost address, a channel or a chat, on its first event, and its answer
(the mission's trajectory makeup, or none) is recorded. Every thread within then joins
the mission without asking. Whether something said starts a turn is the
second, `TurnRule`. Each rule is asked at most once per event, and what it
answered is kept in the decision, so a rule can change between restarts
without changing anything already decided.

Every event is decided exactly once and recorded as one entry, on one chain:

| Entry kind | When |
|---|---|
| `event-admitted-to-mission` | The event comes in, on a trajectory or into a mission |
| `event-not-admitted-to-mission` | It stays out; `why` says which case |
| `trajectory-closed` | A person at the address asked to close a trajectory, or an operator closed it; the logbook closes its chains |
| `mission-ended` | A mission is over; the logbook closes its chains |

The start entry, `docking-station-set-up`, is written once at setup by
infra's `logbook-setup` user, never by the docking station.

An operator closes a trajectory from outside its conversation with
`close_trajectory` (`runCloseTrajectoryCommand`), a command that runs once on the
docking station's machine. It reads the docking station's decisions, takes
the trajectory's mission from them, and adds the close to the same chain,
naming no event. It runs as its own user, which the logbook's sender table
lets send `trajectory-closed` and nothing else, so no request into the
running docking station can close anything. The running docking station
need not stop: whichever of the two sends second is told it is not the
chain's tip, reads the other's entry, and goes on.

What may leave the machine is the newest `rules-version` entry, a version
of flight_rules' rules table, which the airlock reads. An operator writes
each with `write_rules_version --rules-table=PATH`, as its
own user, `sets-rules-for-operator`, the only one the sender table lets send
that kind. Each version names the one before as previous, so the versions
are one chain. When a send's answer is lost, it is settled by resending
after the same version (`--resend-after`), never by publishing again: a
resend can't land after a version written since, so it can't undo one. The
docking station decides nothing until the first version is in, and never
reads what a version says.

## What a module never does

A module never composes trajectories, never keeps which address is under
which trajectory, and never runs an agent loop. Working with many
trajectories is the core's job, so every module that brings addresses in
uses the same one.
