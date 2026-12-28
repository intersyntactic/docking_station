# Translators in the relays: the station's side

Each relay runs its own source's translator and records the translation in the logbook beside
the event it came from. The station stops running translators and reads translations. Nick's
direction: "translators in the relays, I'm thinking that's the way forward." This is the
station's half; the relay half is is_relay's.

Status: proposal, not built. Not tempered. relay-a2 leads the relay half; docking-station leads the design.

Superseded in part: in r5 (is_relayed_event_vocabulary 0.13.0) a relay records one entry for each
translated event, with no head, evidence or receivedAt, and a decision names the event by that entry
alone, with no `position`. The one-entry-per-delivery shape below is the older design.

Superseded in part: relays keep no state (Nick, 16 Dec). A delivery entry is the head and then the
evidence, with no learnt line, at head format 2 (is_relayed_event_vocabulary 0.11.0), and
`TranslatesRelayedEvents` has no state, `remember` or learnt line. Section 7 (the relay's memory)
and section 3's learnt line no longer hold; the rest does.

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

**A throw is recorded, not refused.** A translator that throws on a delivery makes the relay
record it as `unreadable`, with its evidence, and answer the platform as for any recorded
delivery. Answering 500 instead would have the platform retry the same bytes, which would never
be recorded.

**Known limit: a loop or a memory blow-up.** A translator that loops or eats memory kills its
relay, the platform retries the same bytes after the restart, and the relay dies again: a crash
loop with nothing recorded, confined to that one source. A time limit is possible later, by
translating in a separate isolate and killing it before the platform's answer deadline. A memory
limit isn't, since Dart has no per-isolate heap cap. Neither is in r4.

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

The proposed wire (is_relayed_event_vocabulary 0.9.0): the kind stays `<source>-event`, and the
body is one strict JSON head line, a second line holding what the translator learnt (§7), then
the evidence bytes unparsed:

```
{"headFormat":1,"receivedAt":"<the relay's clock>","translations":[<translated event> | "nothing-to-admit" | "unreadable", ...]}
{<what the translator learnt>}
<evidence bytes>
```

The station splits at the first newline (compact JSON never holds a raw one) and never parses
the evidence. It reads `headFormat` first. A head in a format newer than the station reads may
be good, so the station decides nothing from it: it stops with exit 69 until a build that reads
that format is deployed, which is why the station deploys before its relays. Under a format it
reads, a head with an unknown or missing key, a raw newline inside it, or a second value on its
line is refused, and decided as `RelayedEventUnreadable`. Any change to what a head may hold
takes a new `headFormat`, and a reader reads every format of its lifetime. `receivedAt` is the relay's
own clock; the station never reads it and decides by logbook order.

**A list, because one delivery can hold several events.** WhatsApp's Cloud webhook delivers
several items in one POST and signs the whole POST. One entry per item would either copy the
whole evidence into each entry, or keep a projection the signature can't check, and several
writes per delivery are the some-recorded-some-not state this section exists to rule out. So
`translations` is a list: length 1 for Slack and GitHub, `["unreadable"]` when the envelope
can't be read. A station decision names the entry and the position in its list, so
is_docking_station_entries's decisions and settings choices gain a position. (Decided by Nick, 15 Dec:
one entry per delivery, with a list; https://github.com/intersyntactic/whatsapp_module/issues/26.)

How each translation is decided: a translated event is admitted or declined as now,
`nothing-to-admit` is `TranslatorFoundNothing`, and `unreadable` is `RelayedEventUnreadable`.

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
| GitHub | nothing |

WhatsApp is out of r4, so r4's relays are Slack, GitHub and Teams. Its linked route has no relay
today: the linked relay was deleted from whatsapp_linked_device
(https://github.com/intersyntactic/whatsapp_linked_device/pull/35), and
whatsapp_connector's own linked program isn't built. It joins this design only
once that program (client, entry writer and translator) exists.

**Memory is a fold over the log.** A translator's interface splits in two:
`translate(state, evidence)` gives the delivery's translations and what it learnt from the delivery, and
`remember(state, learnt)` gives the next state. is_relay owns the rest for every relay. It opens one
subscription to its own kind at start and keeps it for the process's life. It steps the memory
with `remember` only over the entries that subscription hands back, in logbook order, and opens
its port on the client's existing caught-up marker. Catching up and running live are then the
same code, and memory after a restart is what it was before it.

is_relay also owns the port. A relay's program asks is_relay to open it, and gets its server
only once catch-up is done and the port is bound, then prints its listening line. If a relay
bound its own port first, the kernel would queue requests during catch-up with nobody reading
them while the platform's clock ran, and a deploy rehearsal waiting for the listening line
would pass too early. A relay reads its subscription through `LOGBOOK_READ_SOCKET`.

Stepping memory on a write's own answer would break twice: many deliveries in flight would step
one state in an order the log needn't match, and a write answered "unknown" may or may not be in
the log. The cost of the fold: a delivery taken a few milliseconds after another may not yet see
its memory. Platforms promise no order anyway.

**Hostile bytes are parsed once, here too.** What a translator remembers is often not in its
translation: Slack learns from its bot's own echoes, which translate to `nothing-to-admit`, and
Teams likewise. If `remember` read the recorded evidence, every relay start would parse the
lifetime's hostile bytes again, and an entry that a later build's parser throws or loops on
would keep the relay from ever catching up, so its port would never open again in that lifetime.
That is worse than §1's crash loop, which ends when the platform stops retrying. So `translate`
also returns what it learnt, the relay records it as a translator-owned JSON line
of its own between the head and the evidence (which the station never reaches, since it stops at
the first newline), and `remember` reads only that, the relay's own
JSON, never the evidence. Each translator writes its facts' `toJson` and `fromJson`: Teams id to
Entra id, Slack bot message and thread, WhatsApp message id to author. (relay-a2's fix.)

The interface, in is_relayed_event_vocabulary: `TranslatesRelayedEvents<S, L>` with `source`,
`start`, `translate(S, evidence) -> (translations, L)`, `remember(S, L) -> S`,
`learntFromJson(JsonObject) -> L?` and `learntToJson(L)`. The learnt line is `{}` when nothing
was learnt, and is compact JSON read strictly, as the head is.

The same hazard moves to `learnt`'s own shape. A build that changes what a translator's
`learntFromJson` reads can't catch up on a lifetime the previous build wrote. So a change to a
translator's `learnt` shape deploys only into a fresh lifetime, as any wire change does here.
If one slips through anyway, is_relay doesn't skip the line it can't read, which would hide a
broken rule: during catch-up it exits non-zero naming the entry, before opening its port. A
deploy must treat a relay that exits before opening its port as failed, and keep the old build
running, never restart the new one forever.

Slack allows about 3 s for an answer and GitHub about 10 s, so the port opens only once caught
up. Measured on enspyr-syd: one lifetime of 190 entries and 835 KB of bodies, and one of 131
entries and 67 KB. Catching up on either takes milliseconds. WhatsApp's author map is copied once
per message today, so its catch-up is quadratic (whatsapp-module-f8's task 62): nothing at this
size, but it now runs on every relay start.

A relay reading its own kind needs a `reads:` grant on that kind (logbook-3a's sender table),
live before the relay starts, or it never catches up and never opens its port.

## 8. Versions

The relays and the station both depend on is_relayed_event_vocabulary, which depends on
is_conversation_vocabulary. They move together only when one of those breaks. The station's
own format (its decisions, the settings entry), in is_docking_station_entries, no longer touches
any relay.

**is_docking_station_entries.** is_docking_station_api becomes is_docking_station_entries, a
second package in this repo (Nick). The repo becomes a pub workspace: the root pubspec is the
workspace only, with `packages/service` (is_docking_station_service) and `packages/entries`
(is_docking_station_entries), and one lock at the root.

1. A pure rename: is_docking_station_entries with is_docking_station_api 0.30.0's contents, so
   a dependent changes only its pubspec name and its imports.
2. The split: the translated event and its parts move to is_relayed_event_vocabulary
   (https://github.com/intersyntactic/relayed_event_vocabulary/pull/9), and the format keeps
   only what the station writes.

The workspace builds the service against `packages/entries` at the same commit, published or
not, while every other reader takes the format from pub.dev. So a service tag goes only on a
commit whose `packages/entries` version is already published with identical contents; release
CI checks it.

## 9. Who's in it

- relay-a2: is_relay runs the translator, the catch-up before opening the port, the entry's
  shape.
- slack-relay-b7, github-relay-71: their relays. Each relay is the `packages/relay/` member of its
  platform's connector (is_slack_relay in slack_connector, is_teams_relay in teams_connector,
  is_github_relay in github_connector).
- teams-module-7e, slack-module-14, whatsapp-module-f8, whatsapp-linked-device-cf: each
  translator's memory and how it is rebuilt.
- relayed-event-vocabulary-0a: the entry's format.
- logbook-3a: a relay reading its own kind; the sender lines.
- infra-57: the deploys, and the end of `station_with_translators`.

Not the flight director or agent_loop: neither reads relayed events.

## Open

Nothing open.

Settled: WhatsApp is out of r4: its Cloud relay is hand-rolled, not on is_relay
(https://github.com/intersyntactic/whatsapp_module/issues/26), and its linked route has no relay
(§7). Each relay moves into its platform's connector, with no alias for an old name. relay-a2 leads the relay half, and is_relay owns the catch-up (§7). A relay reading its own kind
needs only the sender-table line `reads: <relay-user> <source>-event`, no is_logbook change; a
subscription naming an ungranted kind is refused whole, so the line goes live first (logbook-3a).
The isolate time limit (§1) is relay-a2's task 58, after r4. Slack learns the
threads its bot posted in from the bot's own echoes, so its relay reads only its own kind
(slack-module-14). A bot thread from before a fresh lifetime is known only once the bot posts
there again; closing that would need a `reads:` grant on the flight director's posted-message records.
