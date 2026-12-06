# A translator as a program: the station side of the runtime-module wire

Status: proposal, not built. The station side of the runtime-module wire. The module side
is whatsapp_module's `doc/runtime-module.md`
(https://github.com/intersyntactic/whatsapp_module/pull/30); the two go to /design-temper
together, and nothing is built on this wire before that.

## What the station stops doing

Today the service compiles each module's translator in
(`service/lib/src/compiled_in_translators.dart`), reads every `<source>-event` entry, steps
each translator's state (`_TranslatorWithState`, `service/lib/src/run.dart`), and decides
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

An answer's body is `{"event": <hex hash>, "translated": <translated event> | {"case":
"nothing-to-admit"}}`, read with the decoder docking_station_api already has for the
translated event an admission carries. The station believes three things about an answer and
checks none of them against a relayed event, since it reads none:

- **Its source** is the answer's kind. The sender table lets one user write each
  `<source>-translated` kind, so the kind is vouched for, never the body.
- **The event it answers** is the module's claim. The station can't check that the hash
  names an entry, or one of the same source. That is within the trust the module already
  has: a module that invents a hash can cause only the admissions it could cause by
  translating.
- **What it translates to** is the module's, as it is today.

## 3. Which entry a decision names

Today each decision names the relayed event's entry (`DecidedAtEvent.event`). After this
change it names **the answer's entry**: the entry the station read, and whose source the
sender table vouches for. The relayed event stays reachable through the answer's `event`
field, so the chain decision → answer → relayed event is still there to follow.

This is the hole in naming the claimed hash instead. If decisions named the relayed event,
and the first answer per event were found by that hash alone, a WhatsApp module could write
an answer claiming a Teams event's hash; the station would decide it first and then treat
Teams' real answer as a duplicate. A module could suppress another source's events. Naming
the answer, and keying the first-answer rule by source, closes that.

Mission and trajectory ids don't move: they are derived from the decision entry's own hash
(`MissionId.startedBy`, `TrajectoryId.startedBy` in
`docking_station_api/lib/src/trajectory_followers.dart`), not from the event's.

## 4. The first answer per event

The station takes the first answer per **(source, claimed event hash)** and decides it. A
later answer with the same pair gets a decision that names it and the first:
`AnswerRepeated(answer, first: <first answer's entry>)`, not admitted. Recording it rather
than skipping it keeps the station's invariant: every entry it reads that could be decided
gets exactly one decision, so "read but not decided" always means "not yet".

The module's crash race (PR 30, section 3) is the case this is for, so the rule is
load-bearing. The second answer there is byte-identical, so today's (address, key) rule
(`DuplicateEvent`) would usually catch it too, but not for nothing-to-admit answers, which
have no address, and not if a module upgrade in the same logbook changed a translation.
One rule, keyed on what the answer says it answers, covers every case.

## 5. The start entry

The station decides every answer whose entry comes after its start entry, and none before.
The event's position doesn't enter into it; the station can't see it.

The old rule, "decide only events after start", served two things that are gone. Translators
learned state from events before the start; state now lives in the module. And a station
could be set up on a logbook that already had history; every breaking upgrade now starts a
fresh logbook, and setup writes the start entry (`service/bin/docking_station.dart`). The one
case left: a relay writes in the seconds before setup writes the start entry, and the module
answers after it. That message is then decided. It is a real message to the bot, so deciding
it is right, not a leak, and no ordering promise is asked of provisioning.

A source added to a running station is read from the logbook's beginning, and its answers
after the start entry are decided, backlog included, which is what happens today when a
translator is added. If a late-added source shouldn't answer its backlog, that is a
start-per-source rule, and nothing in this design needs one yet.

## 6. Answers it can't read, and missing answers

An answer whose body the station can't decode gets a decision, `AnswerUnreadable(answer)`,
not admitted, and the service logs it at ERROR. It does not stop the station. One broken
module mustn't stop admission for every source, and a restart would meet the same entry the
same way. It is kept apart from nothing-to-admit, which is a module saying it read the event
and found nothing in it.

A relayed event with no answer is invisible to the station by design. Whether a module is
down or stuck is the module's to report (it stops loudly on a gap, PR 30 section 2), or
monitoring's, by comparing the counts of `<source>-event` and `<source>-translated` with
access the station doesn't have.

## 7. What leaves docking_station_api, and what stays

- **Stays:** `TranslatesRelayedEvents` (modules implement it, the runner drives it), the
  translated-event wire, and every decision case except the next one.
- **Goes:** `NoTranslatorForSource`. The station reads answers only from the sources it is
  configured for, so it never meets an event with no translator. With no backward
  compatibility, its wire case goes too.
- **New:** the answer's wire (`TranslationAnswer`: the claimed event hash, and a translated
  event or nothing-to-admit), `AnswerRepeated`, `AnswerUnreadable`, and the
  `<source>-translated` kind.
- **Changes meaning:** `DecidedAtEvent.event` names the answer's entry. The field should be
  renamed to say so (`answer`), so no reader keeps the old meaning under the old name.
- **The runner** is its own package, so docking_station_api doesn't take the logbook client.

## 8. Moving over

This is a breaking change on both sides, so it moves in one breaking-upgrade window, on a
new logbook: the station release that reads answers, and a module program for every source
the station admits (Teams and WhatsApp today). There is no step where the station reads
both kinds. A station that compiled translators in and a program writing answers must never
both be deciding for one source.

## Open questions for the temper

1. Does anything downstream look up a decision's `event` id as a relayed event: agent_loop,
   the airlock, trajectory_runner? If so, it follows one more link, through the answer, or
   the decision also carries the claimed event hash.
2. `AnswerRepeated` and `AnswerUnreadable` are two new not-admitted cases. Should both be
   written, or is a log line enough for a repeat, since its first is decided?
3. Does an answer start its own chain or chain to its event (PR 30, open question 3)? The
   station doesn't care, as long as it can read the answer's kind and id.
4. github-relay-f9's task 26 is settling the entry format and reader access. This design
   needs from it only that `reads:` can grant the station `<source>-translated` without
   `<source>-event`.
5. With modules no longer compiled in, is a source the station isn't configured for a
   mistake worth noticing (answers no one reads), and whose job is that?
