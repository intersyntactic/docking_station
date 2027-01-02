# docking_station

The docking station is the core piece that lets the outside world into
trajectories. Something outside, such as Teams, sends bytes unasked. Its
relay translates each delivery and records one entry in the logbook for
each event it found: the translated event and the hash of the bytes it came
from, never the bytes. The docking station reads those entries in order and
decides, for each event, whether it comes in and where it goes.

It is the flight director's opposite. The flight director decides what leaves a trajectory
for the world. The docking station decides what comes into one. On the way
back, it only says which address an answer goes to: sending the answer is an
effect, so the flight director decides that.

## This repo and its contract

This package is `is_docking_station_service`, never published: how the
docking station decides, the rules it runs under, and its commands. The
entries it writes, what other repos import (the decisions
recorded, the settings choices, and their logbook encoding), is
`is_docking_station_entries`, published to pub.dev from `packages/entries`
beside it. The events a relay translates, and the translator interface, are
is_relayed_event_vocabulary's.

The repo is a pub workspace of the two, under one `pubspec.lock` at the
root, so the service always builds against `packages/entries` at the same
commit. Every other reader takes the entries package from pub.dev, so a service
version is tagged only on a commit whose `packages/entries` version is
already published with the same contents. Each command is a function that
returns an exit code (`runDockingStationCommand`, `printSubscribedKinds`,
`runCloseTrajectoryCommand`, `runWriteRulesVersionCommand`), and each is a
program in `bin/`: `docking_station`, `subscribed_kinds`, `close_trajectory`
and `write_rules_version`. infra builds them from an
`is_docking_station_service-vX.Y.Z` tag, from `packages/service`, with the
lock at the root. Every tag is `<package>-v<version>`, named for the
package's pubspec name: `docking_station_service-vX.Y.Z` for the service's
versions up to 0.15.4, built from the `service/` folder, and
`is_docking_station-v0.1.0` to `v0.3.0` for the library this repo published
before the engine moved into the service.

The sources whose deliveries it reads are named in its config file, beside
the addresses it lets in:

    {"sources": ["teams", ...], "addressesLetIn": ["teams:19:...", ...]}

Adding a source is a line there, a sender-table line for its relay and a
`reads:` grant for the docking station, and no release.

A platform can be let in whole instead, so that nobody lists its addresses:

    {"sources": ["xflow"], "addressesLetIn": [], "platformsLetInWhole": ["xflow"]}

Each address on it is still its own mission. Whoever can get a message through
that platform's relay can then start a mission at any address there, so let in
whole only a platform whose relay takes messages from nobody but the people or
devices you enrolled, as xflow's does. A webhook's signature is not enough: it
proves which platform sent the delivery, not who wrote the message.

The makeup file may still name an address there. It must be the containing
address where there is one (xflow's book, not a conversation in it). A mistyped
one is not refused, and its mission gets the default makeup, so the docking
station names each at start for you to check.

`addressesLetIn` stays in the file, empty or naming addresses on other
platforms: one on a platform let in whole is refused, since it reads as if
only that address were let in.

## How a relay takes part: it translates, and decides nothing

A relay, such as the Teams relay, runs its source's translator
(`TranslatesRelayedEvents`) on each delivery and records an entry for each
translated event. What it found nothing in, or couldn't read, leaves no
entry. The docking station decides each entry, named by its hash, and the
relay never learns where anything went. The cases a translated event names are in
is_relayed_event_vocabulary.

A translator keeps nothing from one delivery to the next: bytes in,
translations out. A relay's entry holds no clock and no stranger's bytes,
so the same delivery translated again writes the same entries. A decision that needs an earlier event, such
as naming a quoted person, is the docking station's to make from what it
has read in logbook order.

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
second, `TurnRule`. What a rule
answered is kept in the decision, so a rule can change between restarts
without changing anything already decided.

Every event is decided exactly once and recorded as one entry, on one chain:

| Entry kind | When |
|---|---|
| `event-admitted-to-mission` | The event comes in, on a trajectory or into a mission |
| `event-not-admitted-to-mission` | It stays out; `why` says which case |
| `trajectory-closed` | A person at the address asked to close a trajectory, an operator closed it, or the deck chief had stopped or refused it; the logbook closes its chains |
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

The docking station itself closes a trajectory no agent runs on, which the deck
chief records as one of two entries:

- `trajectory-stopped-at-unreadable-entry`: it stopped the agent at an event it
  couldn't read. The docking station closes the trajectory 30 seconds later,
  since nothing can be posted on a closed one and the conversation is told
  first. It doesn't check that anyone was told. The config file's
  `secondsBeforeClosingStoppedTrajectory` changes the wait, and a restart
  begins it again. A message that would start a new trajectory there closes the
  old one at once and starts it. Any other message changes nothing.
- `refused-at-start`: it never started one. Nothing can be posted there, so the
  trajectory is closed at once.

Either way, the next message for the agent starts a new trajectory in the same
mission. Two cases stay open until a person or an operator closes them: the deck
chief never got its entry into the logbook (it gives up after about six minutes
of refusals), or the docking station can't read the entry, which it notes as an
`ERROR`.

Deploy every reader of `trajectory-closed` entries before this docking station,
and the deck chief with them. The logbook must let the docking station read both
of the deck chief's kinds, or it refuses the whole subscription;
`subscribed_kinds` prints them.

What may leave the machine is the newest `rules-version` entry, a version
of flight_rules' rules table, which the flight director reads. An operator writes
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
