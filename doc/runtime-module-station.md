# A translator as a program: the station side of the runtime-module wire

Status: proposal, not built; temper round 1 folded (RECAST). The station side of the runtime-module wire. The module side
is whatsapp_module's `doc/runtime-module.md`
(https://github.com/intersyntactic/whatsapp_module/pull/30); the two go to /design-temper
together, and nothing is built on this wire before that.

## What the station stops doing

Today the service compiles each module's translator in
(`lib/src/compiled_in_translators.dart`), reads every `<source>-event` entry, steps
each translator's state (`_TranslatorWithState`, `lib/src/run.dart`), and decides
what came out. After this change it does none of that. It reads no relayed event, holds no
translator state and imports no module. Translation is the boundary: everything the station
admits arrives as a module's answer, and a relayed event's body never reaches it.

## 1. What it reads

For each source it admits, the station reads `<source>-translated`, the module's answers,
and nothing of `<source>-event`. Its other kinds are unchanged: its decisions, the rules
versions, the settings choices and its start entry.

Which sources it admits is configuration, a list of source names in the service's config
file, not code. `RelayedEventSource` is already an open set (`parse` takes any
`[a-z][a-z0-9-]*`), so adding a module means a config line, a sender-table line for the
module's user, and a `reads:` grant for the station. It takes no station release.
`bin/subscribed_kinds.dart` keeps printing exactly the kinds the station subscribes to, now
from the config file, so infra's deploy check still holds.

The `<source>-translated` kind's name is fixed in one place, beside `RelayedEventSource.kind`
(`<source>-event`), so the station and every module derive it the same way.

## 2. What an answer is, to the station

An answer is a `<source>-translated` entry whose **previous is the relayed event it
answers**, and whose body is `{"translated": <translated event>}`, `{"case":
"nothing-to-admit"}`, `{"case": "event-unreadable"}` or `{"case":
"before-module-started"}`, read with the decoder docking_station_api already has for the
translated event an admission carries.

Chaining the answer to its event moves three things from belief into the logbook:

- **The event exists.** The logbook refuses an entry whose previous names no entry
  (`refused unknown`), before any other check. A module can't invent a hash.
- **One answer per event.** Every relayed event is a root (is_relay writes it with no
  previous, `relay/lib/src/relay_server.dart:414`), so it is a one-entry chain whose tip is
  itself, and the logbook adds an entry only at a chain's tip. The first answer becomes the
  tip. A retry with the same bytes is `refused duplicate <first>`; a different second answer
  is `refused not-tip <first>`. Neither is written.
- **Its source** is the answer's kind, which the sender table lets one user write.

What the station still takes on trust is **what the event translates to**, as it does today,
and **that the event is of the answer's source** (section 4).

`event-unreadable` is the module saying it could not read the relayed body. It is kept
apart from nothing-to-admit, which says the module read it and found nothing to admit, and
carries no part of the body or of why.

## 3. Which entry a decision names

Today each decision names the relayed event's entry (`DecidedAtEvent.event`). After this
change it names **the answer's entry**: the entry the station read, whose kind the sender
table vouches for. The decision names the answer in a body field, and the relayed event is
the answer's previous, so decision → answer → relayed event is still there to follow. That
is a field and a previous, not one logbook chain: a decision extends the station's own chain
(its previous is the station's last decision, or its start entry,
`lib/src/run.dart`), never the answer.

Two station-written fields name that entry, and both change together:
`DecidedAtEvent.event` and `CallSettingsChosen.event`. The airlock joins them: it maps each
admission's entry to its trajectory and looks a settings choice's entry up in that map
(`airlock/lib/src/airlock.dart`, `admittedEventOf`). The join holds as long as both name the
answer. Each is renamed `answer`, so no reader keeps the old meaning under the old name, and
the airlock's map is renamed with them. agent_loop and trajectory_runner read neither.

Mission and trajectory ids don't move: they are derived from the decision entry's own hash
(`MissionId.startedBy`, `TrajectoryId.startedBy` in
is_docking_station_api's `lib/src/trajectory_followers.dart`,
https://github.com/intersyntactic/docking_station_api), not from the event's.

## 4. One answer per event, and the one hole in it

Because the logbook writes one answer per event (section 2), the station needs no rule of
its own for a second answer: it can't meet one. There is no `AnswerRepeated`. The module's
crash race (PR 30, section 3), where it sends, dies before the acknowledgement, and sends
again, ends in `refused duplicate` or `refused not-tip`, which the runner takes as "already
answered".

The tip rule doesn't look at kinds. Any user the sender table lets write some kind may
extend a chain no trajectory owns, so a Teams module that can read WhatsApp events (only a
`reads:` grant gives it an event's id) could write a `teams-translated` entry whose previous
is a WhatsApp event. It would take the tip, and WhatsApp's answer would be refused not-tip.
The runner never writes after a tip that isn't its own: it stops, its unit stays failed and
Nick is alerted (section 6), and an answer's event is always its previous. The station
would decide the squatter as a Teams answer, and it can't tell, since it doesn't read the
event's kind.

The structural fix is in the logbook: an `extends: <kind> <previous kind…>` line in the
sender table, keyed on **the kind of the entry being extended**, with every other ordinary
kind refused on an untrajectoried chain. `extends: whatsapp-translated whatsapp-event` lets
an answer follow only an event, and since no line names `whatsapp-translated` as a kind that
may be extended, an answer is terminal. Keyed on the chain's root instead, event → answer →
second answer would pass, since its root is still the event, and the station would decide
the second answer as another admission. A kind named on the left of a line must also have a
previous of a listed kind, so a `whatsapp-translated` written as a root, with no event at
all, is refused too; a kind that may also be a root lists `-` among its previous kinds. It
is deny by default, so the station's own chains need lines. Each decision kind
(`event-admitted-to-mission`, `event-not-admitted-to-mission`, `mission-ended`,
`trajectory-closed`) and `call-settings-chosen` may follow the start entry or any of those
five, since whichever was written last is the tip the next names, and none may be a root.
`rules-version` is a chain of its own: `extends: rules-version - rules-version`. The
manifest (section 8) generates every line. logbook-87 sizes it as one
parser case and one check, inside its chain-ownership rework.

Nick ruled yes (6 Dec): keyed on the previous kind, `-` for "may be a root", deny by
default. It lands in is_logbook 0.10.0 and is a **prerequisite**: this wire ships only on a
logbook created with the rule, in the same breaking upgrade. The runner
still stops on a not-tip whose tip it can't read or whose body differs from what it
computed, but on such a logbook neither can happen without a bug.

## 5. Every answer is decided

The station decides every answer it reads, from the logbook's beginning. The start entry no
longer filters anything. A restart doesn't decide anything twice: the station rebuilds what
it has decided from its own decisions (`DecidedSoFar`, `lib/src/decided.dart`), and its
decisions chain, so a decision sent again is `AlreadyRecorded` and taken as written. That
stays as it is.

A filter by the answer's position would lose messages. A relay can write in the seconds
before setup writes the start entry, and the module can answer before it too; the station
would skip that answer, and the module, seeing it answered, would never write another. The
filter's two reasons are gone: translators learned state from events before the start, and
state now lives in the module; and a station could join a logbook with history, and every
breaking upgrade now starts a fresh logbook with the station's setup.

A source added to a logbook that is already running doesn't admit its backlog. Each source
has a `<source>-translator-started` root with a fixed body, written by setup, never by the
module (Nick, 6 Dec). For the sources a logbook starts with, setup writes them as the
logbook's first entries, beside the start entry. The logbook accepts writes before setup has
written them, so the order is a deploy rule: relay units start only after a one-shot setup
unit has written the start entry and markers (systemd `After=` and `Requires=`). That unit
reruns after every reboot against the same logbook, so every entry it writes must have
fixed bytes. The start entry does: infra's writer sends a `docking-station-set-up` root with
an empty body (`infra/intersyntactic-docking-station/start_entry/bin/start_entry.dart`), so
a rerun is `AlreadyRecorded`, never a second start entry (which would stop the station).
That writer exits 3 on `AlreadyRecorded`, so the setup unit counts 3 as success. A `once:`
line in the sender table (infra-a5's, ruled by Nick on 6 Dec, in is_logbook 0.10.0 beside
`extends:`), generated by the manifest, names `docking-station-set-up` and every
`<source>-translator-started`, so the logbook refuses a second entry of those kinds
(`refused once-kind-again`, with no id) whatever its bytes. Identical bytes still get
`refused duplicate <id>`. The station's stop on a second start entry (`lib/src/run.dart`) and the
runner's stop on a second marker are then unreachable on a correct logbook, kept only as
the alarm that it isn't one. For a source
added later, the add-source step writes the marker before that source's relay unit is
started. The module reads its marker and waits until it exists; waiting past a bound exits
with its own status (section 6), so a source with no marker fails its unit. Every event before the marker is answered
`{"case": "before-module-started"}` (PR 30), which the station decides not admitted. If the
module wrote the marker on its first run, every module on a fresh logbook would be on its
first run, and whatever a relay wrote before its module started would be dropped. The
station needs no start of its own per source: the marker is the line, and the answer says
which side of it the event was.

The marker's body carries the source's module version as a caret range (`is_whatsapp_module
^0.1.0`), so one setup-owned record says both where the source starts and which builds may
answer for it. A module program outside the range exits. Two marker entries for one source
(different bytes make a second root, not a duplicate) also stop the program. A change of what an event means
is a breaking release of the module, so semver's breaking bump is the signal, and a patch
(a relay-only fix, say) changes nothing in the logbook.

A breaking release of one translator is a **source upgrade**, not a new logbook (Nick,
7 Dec; PR 30, section 6). Setup writes a `<source>-translator-upgraded` entry carrying the
new caret range, chained on the source's marker or its last upgrade, and the runner takes its
range from that chain's tip. Replay reads in log order, so it meets an old build's answers
before the upgrade that excuses them: a mismatch only sets a flag, each range entry (the
marker or an upgrade) clears it, and a flag still set when replay catches up exits 11. Only
answers recorded since the latest range entry must agree with the current build.

The station reads none of this: setup and the modules own it. Its decisions on an old
build's answers stand, since `DecidedSoFar` takes each answer once and never re-reads it,
so an upgrade decides nothing twice and undoes nothing. The upgrade chain's `extends:` and
`once:` lines are the module's, generated by the manifest; the station's own lines
(section 4) don't change. Named tradeoff: this relies on a module treating any change of
meaning, including what it learns from events, as breaking. Replay's answer comparison
stays as the backstop.

## 6. Answers it can't read, and missing answers

An answer whose body the station can't decode gets a decision, `AnswerUnreadable(answer)`,
not admitted, and the service logs it at ERROR. It does not stop the station: one broken
module mustn't stop admission for every source.

The decision is final, so it must come only from a module bug, never from two programs
built on different wires. The station and every module program lock the same
docking_station_api minor, checked at deploy beside `bin/subscribed_kinds.dart`.

A relayed event with no answer is invisible to the station by design: it reads no events.
A module that is down is systemd's to see (Nick, 6 Dec). A crash restarts it; a deliberate
stop exits with a code in `RestartPreventExitStatus`, so the unit stays failed. The codes
(PR 30, section 4): 10 a gap, 11 a version outside its range, a replay that disagrees
with an answer recorded since the latest range entry (section 5), or a second marker, 12 a foreign tip, 13 a translator that threw, 14 an answer
the shared decoder can't read back, 15 no marker within the bound. A throw is a bug, not bad
input: it never becomes `event-unreadable`, so a translator that throws on everything fails
its unit instead of answering everything and admitting nothing. `WatchdogSec` catches a
hang; the runner signals it on every stepped event and every acknowledgement, so a long
healthy replay is never taken for one. A failed unit alerts Nick through infra's Telegram
bot.

Named tradeoff: `AnswerUnreadable` records and moves on rather than halting the station.
Decoding before send (14) and the deploy lock make it unreachable short of a bug, and
halting would stop every source for one module's fault. Its ERROR line takes the same alert
path. A watcher that reads both kinds (every
event answered, the unanswered events a young suffix, any unreadable answer paging) is a
later improvement, not a prerequisite.

## 7. What leaves docking_station_api, and what stays

- **Stays:** the translated-event wire, and every decision case except the next one.
- **Changes:** `TranslatesRelayedEvents` (modules implement it, the runner drives it): `step`
  gains a typed "body unreadable" outcome, which the runner answers `event-unreadable`,
  and `step` is a pure function of the old state and the event. A throw is no longer how a
  translator says it can't read something.
- **Goes:** `NoTranslatorForSource`. The station reads answers only from the sources it is
  configured for, so it never meets an event with no translator. With no backward
  compatibility, its wire case goes too.
- **New:** the answer's wire (`TranslationAnswer`: a translated event, nothing-to-admit,
  event-unreadable or before-module-started), `AnswerUnreadable`, not-admitted decisions for
  `event-unreadable` and `before-module-started`, and the `<source>-translated` and
  `<source>-translator-started` kinds.
- **Renamed:** `DecidedAtEvent.event` and `CallSettingsChosen.event` become `answer`
  (section 3).
- **The runner** is its own package, so docking_station_api doesn't take the logbook client.

## 8. Moving over

This is a breaking change on both sides, so it moves in one breaking-upgrade window, on a
new logbook: the station release that reads answers, the airlock release that reads the
renamed fields, and a module program for every source the station admits (Teams and
WhatsApp today). There is no step where the station reads both kinds. A station that
compiled translators in and a program writing answers must never both be deciding for one
source.

The set of sources lives in four places: the station's config, the module's sender line,
the station's `reads:` grant and the module's own `reads:` grant. One manifest, owned by
infra, generates all four, so they can't disagree (PR 30, section 4).

Only Teams and WhatsApp are compiled in today (`lib/src/compiled_in_translators.dart`),
so they are the two programs this window needs. Slack and GitHub arrive later as programs
(tasks 79 and 30), each a manifest entry.

## Temper record

Round 1 (6 Dec): RECAST from all four families, no DISSOLVE. The folds above are what came
of it: answers chain to their events (the logbook holds one answer per event), the start
filter is gone, `event-unreadable` is new, both `event` fields are renamed, the wire is
locked at deploy. Nick then ruled the three calls it left: the logbook's `extends:` rule
(section 4), a module's own started marker for a late source (section 5), and systemd for a
module that is down (section 6).

Round 2 (6 Dec): RECAST from all four families, no DISSOLVE. Folded: `extends:` keyed on
the previous entry's kind, as a prerequisite (section 4); setup writes the started markers
and records each module's caret version range (section 5); a throw exits 13 (section 6);
restart idempotency stated (section 5); one manifest for the source set (section 8). Nick
ruled all four calls it raised.

Round 3 (6 Dec, the last the temper allows): RECAST from all four families, no DISSOLVE,
so the design is provisional, not certified. Every finding was local. Folded: a translated
root is refused (section 4); the station's chain and its `extends:` lines are named
(sections 3 and 4); relays start after setup (section 5); the caret rides in the marker,
and a second marker or a missing one stops the module (sections 5 and 6); the watchdog is
signalled per step; `step` gains an unreadable outcome (section 7). It left one call open:
every translator fix that changed a recorded answer meant a new logbook for the whole
system. Nick took the source upgrade chain (7 Dec, section 5) instead.

## Open questions

1. github-relay-f9's task 26 is settling reader access. This design needs from it only that
   `reads:` can grant the station `<source>-translated` without `<source>-event`.
