# Translators in the relays: the station's side

Each relay runs its own source's translator and records the translation in the logbook beside
the event it came from. The station stops running translators and reads translations. Nick's
direction: "translators in the relays, I'm thinking that's the way forward." This is the
station's half; the relay half is is_relay's.

Status: proposal, not built. Not tempered. The relay half has no lead yet (§9).

## 1. Why: hostile bytes are parsed at the edge

A translator reads bytes an outsider wrote: a Slack payload, a Teams activity, a WhatsApp
webhook. Today that parsing runs inside the station, the one program that decides for every
source. A translator that throws, loops or eats memory on crafted input stops the station, and
every source's admissions wait behind one bad payload.

In the relay, the same failure stops that one source's relay: the process that already faces
that input and holds that source's one secret. Hostile bytes never reach the program that
decides for all of them.

What this does not change is authority. A compromised relay can already write any event it
likes, since the relay is what checks the platform's signature and the station believes the
logbook. Moving the translator doesn't make a forged event harder or easier. The gain is where
a parser's failure lands, nothing more.

## 2. Why the earlier translator-as-a-program design doesn't apply

A translator once ran as a program of its own, writing answer entries back to the logbook. It
was retired for its cost, not for being wrong: a runner per translator, an answer kind, a
deploy chain per translator with its own image store, its own users and its own sender lines
(https://github.com/intersyntactic/infra/pull/66, retired in
https://github.com/intersyntactic/whatsapp_module/pull/44). Passing translators to the station
as a parameter was nearly free by comparison.

A relay is already a deployed program with its own user, its own sender line and its own
deploy. Running the translator inside it adds no program, no deploy chain and no user. So the
cost that retired the old design isn't paid here, and the benefit it was after (translation
recorded once, in the logbook) comes with it.

## 3. One entry per delivery

The relay records **one** entry per delivery, holding both the evidence (the bytes as received,
or their projection) and the translation. Its format is is_relayed_event_vocabulary's (Nick: no
separate translation vocabulary), owned by relayed-event-vocabulary-0a. The station decodes only
the translation part.

Two entries, one for the event and one for its translation, would bring back the state the old
design had to handle: an event recorded with no translation yet. The station would have to
decide what to do with it (wait, or refuse it, the retired `EventBeforeModuleStarted`
decision, removed in is_docking_station_api 0.27.0), and the two entries could land out of
order across a relay restart. One entry makes "every translation is checkable against what it
came from" hold by construction, and leaves nothing to wait for.

## 4. What the station reads

The station reads its relays' kinds for the sources it admits, and decodes the translation from
each entry. Its other kinds are unchanged: its decisions, the rules versions, the settings
choices and its start entry.

Which sources it admits is configuration, a list of source names in the service's config file,
not code. `RelayedEventSource` is already an open set, and each source's kind is derived in one
place (`RelayedEventSource.kind`, `<source>-event`), so the station and every relay name it the
same way. Adding a source means a config line, a sender-table line for the relay's user and a
`reads:` grant for the station. It takes no station release.

The subscribed-kinds command (`printSubscribedKinds`) keeps printing exactly the kinds the
station subscribes to, now from the config file rather than from a translator list, so infra's
deploy check still holds.

**Unreadable input.** When a translator can't read a delivery, the relay records that in the
entry, and the station still decides `RelayedEventUnreadable` from it. Refusing at the webhook
(a 4xx or 5xx) is not the place: the platform retries and then gives up, and nothing records
what was sent.

## 5. What the station deletes

- `TranslatorWithState` (`lib/src/translator_with_state.dart`) and the per-source stepping in
  `lib/src/run.dart`.
- The `translators:` parameter on `runDockingStationCommand`, `printSubscribedKinds` and
  `runTranslateRecordedEventsCommand`.
- `recordedEventOutcomes` (`lib/src/recorded_event_outcomes.dart`) and the replay command
  (`runTranslateRecordedEventsCommand`). A recorded translation is final within a logbook
  lifetime, as a station translator's answers already had to be, so there is nothing to
  replay.
- infra's `station_with_translators` package, which exists only to pass a translator list in.

## 6. What carries over unchanged

The decisions, the turn rule (a message starts a turn only when its translation says it is for
the agent), missions, trajectories and makeups. The hop count's stamps
(`doc/hops-left-between-agents.md` §2) need the platform's message id and `byAPerson` in the
translation, as they need them today.

## 7. The relay's memory

Some translators remember earlier events:

| Translator | Remembers |
|---|---|
| Teams | Teams id to Entra id (quotes and joins carry only the Teams id) |
| Slack | the bot's own messages and the threads it posted in (reaction verdicts, unmentioned replies in bot threads) |
| WhatsApp | message id to author (quoted authors) |
| GitHub, WhatsApp linked | nothing |

A relay rebuilds this on start by replaying its own kind, and catches up before it opens its
port. Slack allows about 3 s for an answer and GitHub about 10 s, so the port must not open
first. Measured on enspyr-syd: one lifetime of 190 entries and 835 KB of bodies, and one of 131
entries and 67 KB. Replaying either takes milliseconds.

A relay reading its own kind needs a `reads:` grant on that kind only (logbook-3a's sender
table).

## 8. Versions

The relays and the station both depend on is_relayed_event_vocabulary, which depends on
is_conversation_vocabulary. They move together only when one of those breaks. The station's
own format (its decisions, the settings entry), in is_docking_station_format, no longer touches
any relay.

**is_docking_station_format.** is_docking_station_api becomes is_docking_station_format, a
second package in this repo (Nick). The repo becomes a pub workspace: the root pubspec is the
workspace only, with `packages/service` (is_docking_station_service) and `packages/format`
(is_docking_station_format), and one lock at the root.

1. A pure rename: is_docking_station_format with is_docking_station_api 0.30.0's contents, so
   a dependent changes only its pubspec name and its imports.
2. The split: the translated event and its parts move to is_relayed_event_vocabulary
   (https://github.com/intersyntactic/relayed_event_vocabulary/pull/9), and the format keeps
   only what the station writes.

The workspace builds the service against `packages/format` at the same commit, published or
not, while every other reader takes the format from pub.dev. So a service tag goes only on a
commit whose `packages/format` version is already published with identical contents; release
CI checks it.

## 9. Who's in it

- relay-a2: is_relay runs the translator, the catch-up before opening the port, the entry's
  shape.
- slack-relay-b7, github-relay-71: their relays.
- teams-module-7e, slack-module-14, whatsapp-module-f8, whatsapp-linked-device-cf: each
  translator's memory and how it is rebuilt.
- relayed-event-vocabulary-0a: the entry's format.
- logbook-3a: a relay reading its own kind; the sender lines.
- infra-57: the deploys, and the end of `station_with_translators`.

Not the airlock or agent_loop: neither reads relayed events.

## Open

- **Slack's reads.** If the Slack translator learns the threads the bot posted in from another
  program's posted-message records rather than from the bot's own echoes arriving at its relay,
  the Slack relay needs a `reads:` grant on that program's kind, not just its own. For
  slack-module-14.
- **Who leads the relay half.** relay-a2 is proposed.
- **Where the catch-up rule lives.** Whether is_relay owns "replay before opening the port"
  for every relay, or each relay does it itself.
