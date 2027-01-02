Each version is tagged `is_docking_station_entries-vX.Y.Z` on the commit it is
published from. Versions 0.31.0 to 0.33.0 were published as
`is_docking_station_format` and are tagged `is_docking_station_format-vX.Y.Z`.
Versions 0.3.0 to 0.30.0 were published as
`is_docking_station_api` and are tagged `is_docking_station_api-vX.Y.Z` in
the docking_station_api repo; versions up to 0.3.0 were published as
`is_admission_vocabulary` and are tagged `is_admission_vocabulary-vX.Y.Z`.

## 0.38.0

Breaking, for r5, on is_conversation_vocabulary ^0.17.0,
is_relayed_event_vocabulary ^0.13.0, is_refusal_vocabulary ^0.2.0,
is_logbook_vocabulary ^0.12.0 and is_model_vocabulary ^0.11.1:
- A relay records one entry for each event it translated, so a decision,
  an admission and a settings choice name their event by that entry's hash
  alone, `"event": <hex>`, an `ObjectId`. `DeliveryItem` and the
  `position` field are gone, as is the `eventNotADeliveryItem` reason
  (now `eventNotAnEntry`).
- Decision format 5 and settings-choice format 3. Each reader refuses
  every earlier format, and an entry with a `position`.
- `TranslatorFoundNothing` and its `translator-found-nothing` reason are
  gone: a relay writes no entry for a delivery it found nothing in.
  `RelayedEventUnreadable` is an entry of the relay's that the docking
  station can't read.
- Refusals are is_refusal_vocabulary's sealed `Refusal`, made only from
  this package's fixed words. `UnreadableForTrajectoryFollowers.why` is a
  `Refusal`, not a `String`, and `RefusalHoldingNoSentText` is gone.
- Platforms are names, not a closed set, and a post endpoint is a platform
  and its pins.
- A person's verdict on a post the agent showed them is its own admission,
  `ShownMessageJudgedOnTrajectory`, since a verdict now names the post by
  the id its server gave it (`ServerAssignedMessageId`), not a message said
  earlier. Its wire is unchanged: the translated event and `trajectory`.
- For followers of trajectories, a verdict reads as
  `VerdictGoesOnTrajectory`: the trajectory, `from`, `to` (the post's
  server-given id), `approvalCardSecretSha256` (the sha256 of the secret
  the pressed button brought back) and the verdict's kind
  (`ShownMessageVerdictKind`: approved or held off). Both readers refuse a verdict
  whose `from`, `to`, secret hash or verdict shape is not one they read,
  or whose verdict holds other fields than its shape has.
- For followers of trajectories, an entry that can't be read says what it
  was. `UnreadableForTrajectoryFollowers` is sealed:
  `UnreadableTrajectoryStart` names the one trajectory whose makeup, post
  endpoint or addresses can't be read, and its mission, `UnreadableRulesVersion` is a rules
  table that can't be, `UnreadableEventOnTrajectory` and
  `UnreadableTrajectoryClose` name the one trajectory an event was going on or
  a close closed, `UnreadableMissionEnd` names the mission ended, and
  `OtherEntryUnreadable` is any other entry, by its `kind`. A follower can
  refuse, stop or close one trajectory, end one mission, or start none, rather
  than stop.
- A new close, `TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt`, of a
  trajectory the deck chief stopped or refused at start. It is decided by
  the rules and names the deck chief's entry in `deckChiefEntry`, with no
  `event`. Followers of trajectories read it as `TrajectoryClosedRead`, like
  any close. Every reader of a `trajectory-closed` entry moves to this
  version before a docking station writes one.
- For followers of trajectories, a join's makeup is no longer parsed, so one
  that can't be read doesn't make the join unreadable.

## 0.37.0

Breaking, on is_model_vocabulary ^0.10.0, is_conversation_vocabulary
^0.14.0 and is_relayed_event_vocabulary ^0.12.0: a sign-in is now an
account. A settings choice's settings are a `ModelAndAccount`, and in a
`call-settings-chosen` entry the field `settings.signIn` is now
`settings.account`; an entry still naming `signIn` is refused. The account
is an `Account` from is_account_vocabulary, which a package naming it
depends on itself.

## 0.36.0

Breaking, on is_relayed_event_vocabulary ^0.11.0 and
is_conversation_vocabulary ^0.13.0, in the checked_json 0.7 generation:
- The translated event an admission carries names where the agent posts
  as `postEndpoint`, not `conversationEndpoint`, matching its type.
- Decision format 4: a reader of format 3 refuses a 0.36.0 decision, and
  this one refuses a format-3 decision, rather than read a start as
  naming nowhere to post.
- `TrajectoryStarts.conversationEndpoint` is `postEndpoint`, and the
  refusal part `translatedEventConversationEndpoint` is
  `translatedEventPostEndpoint`, whose path is
  `translatedEvent.postEndpoint`.
- The endpoint's type is is_conversation_vocabulary's `PostEndpoint`, which
  was `ReplyEndpoint`.
- On checked_json ^0.7.6: a decision's translated event and makeup are
  written with their keys sorted, so a decision's bytes differ from
  0.35.0's for the same decision. A message's text is
  is_conversation_vocabulary's `ReceivedText`.
- On is_node_vocabulary ^0.1.0 in place of is_shapes, is_logbook_vocabulary
  ^0.11.0 in place of is_logbook_format, and is_model_vocabulary ^0.8.0.
  The types this package names from them keep their names.

## 0.35.0

Breaking, on is_relayed_event_vocabulary ^0.10.0:
- The translated event an admission carries names where the agent posts
  as `conversationEndpoint`, not `replyEndpoint`, and its
  `WhetherForTheAgent` has `quotesAPostOfTheAgents` and `notForTheAgent`
  where it had `repliesToTheAgent` and
  `neitherMentionsNorRepliesToTheAgent`.
- `TrajectoryStarts.replyEndpoint` is `conversationEndpoint`, and the
  refusal part `translatedEventReplyEndpoint` is
  `translatedEventConversationEndpoint`. The type is still
  is_conversation_vocabulary's `ReplyEndpoint` until that package renames
  it.

## 0.34.0

`is_docking_station_format` renamed to `is_docking_station_entries`, in
`packages/entries`: a package of the entries one program writes is named for
the entries, since a format is a shape anyone may write. The same code as
0.33.0. A dependent changes its pubspec name to
`is_docking_station_entries: ^0.34.0` and its imports from
`package:is_docking_station_format/is_docking_station_format.dart` to
`package:is_docking_station_entries/is_docking_station_entries.dart`;
`package:is_docking_station_entries/trajectory_followers.dart` keeps its
name.

## 0.33.0

Breaking: a relay now records one entry per delivery, with a list of
translations, one for each event the delivery held
(is_relayed_event_vocabulary ^0.9.0, on is_logbook_format ^0.9.0). So an
event the docking station decides is named by its entry and its position in
that list.

- `DeliveryItem`: an entry's hash and a position from 0.
  `DeliveryItem(entry, position)` throws for a negative position,
  `DeliveryItem.first(entry)` is position 0, and `fromJson` and
  `readFields` return null for anything else.
- Every decision at an event (`DecidedAtEvent` and its cases),
  `DuplicateEvent.of`, `CallSettingsChosen.event`, and the follower
  reader's `TrajectoryStarts`, `EventGoesOnTrajectory` and
  `EventJoinsMission` name a `DeliveryItem` where they named an `ObjectId`.
  On the wire a decision writes `"event": <hex>, "position": <n>`, and
  `DuplicateEvent`'s `of` is `{"event": <hex>, "position": <n>}`.
- Decision format 3 and settings-choice format 2: both readers refuse the
  earlier formats, as a fresh logbook lifetime holds none of them.
- `encodeDecision` returns the entry's kind as a `SenderWritableKind`, as
  is_logbook_client 0.14's writer takes it.
- `DockingStationPart.choiceFields` and `choiceEvent` name `position`.

## 0.32.0

Breaking: the translated event leaves this package for
is_relayed_event_vocabulary ^0.8.0, since the docking station doesn't write
it; a relay's module does. This package now holds only what the station
writes. A dependent imports the moved names from
`package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart`,
with no change to any name, type or wire:

- `TranslatesRelayedEvents`, `StepTaken` and its cases, `TranslatedEvent`
  and every case of it, `encodeTranslatedEvent`, `decodeTranslatedEvent`,
  `TranslatedEventCase`, `WhetherForTheAgent` and `WhetherSaidByAPerson`.
- `HowCallSettingsWereChosen` and its cases, `encodeCallSettings` and
  `decodeCallSettings`; `CallSettingsChosen` stays here.
- `RefusalHoldingNoSentText`. Its `part` is now a `RefusablePart`, an
  interface only an enum can implement: this package's own parts are
  `DockingStationPart`, which replaces `RefusedPart`, and the translated
  event's are the vocabulary's `TranslatedEventPart`. The unused
  `answer…` parts of the retired translator answer are gone.

`trajectory_followers.dart` reaches the vocabulary only through its narrow
libraries (`translated_event_case.dart`, `call_settings.dart`,
`refusal.dart`), none of which decodes the translated event, and its import
test now holds that too. A follower that catches `RefusalHoldingNoSentText`
imports it from `package:is_relayed_event_vocabulary/refusal.dart`.
is_annotation_shapes becomes a dev dependency.

## 0.31.0

`is_docking_station_api` renamed to `is_docking_station_format`, and moved
into the docking_station repo as `packages/format`. The code is 0.30.0's:
no type, name or wire changed. A dependent changes the package name in its
pubspec and `package:is_docking_station_api/` to
`package:is_docking_station_format/` in its imports, with the main library
now `is_docking_station_format.dart`.

## 0.30.0

On is_conversation_vocabulary ^0.11.0 (from ^0.10.0). It can be held only
beside packages that are on conversation ^0.11.0.

- Breaking only in that range: this package's types and wire are
  unchanged. Reply endpoints are now read by literal key and handed to
  `decodeReplyEndpoint` as a `JsonValue`, so the vocabulary's refusal path
  starts at a key this package chose. Every refusal from the vocabulary is
  still replaced by this package's own, which names no sent text.
- An `AddressInExternalSystem` whose source isn't `teams`, `slack`,
  `whatsapp`, `whatsapp-linked` or `github` no longer parses, so an
  event or decision holding one is refused.

## 0.29.0

On is_conversation_vocabulary ^0.10.0 (from ^0.9.0), is_logbook_format
^0.6.0 (from ^0.5.0) and is_relayed_event_vocabulary ^0.7.0 (from ^0.6.0),
for the window after r2. It can be held only beside packages that are on
the same three ranges.

- Breaking only in those ranges: no type or wire of this package changed.
  This package builds no `GrantedReplyKey` and reads no decision head, the
  parts conversation 0.10 and format 0.6 changed.

## 0.28.0

Something said says whether a person or a bot said it. A docking station
on 0.28 deploys onto a new logbook: it refuses an admission written under
0.27.

- Breaking: `MessageSaid` takes a required `byAPerson`, a
  `WhetherSaidByAPerson` (`saidByAPerson`, `saidByABot`, `notKnown`), which
  the translator sets from the external system's own flag, such as Slack's
  `bot_id` or Teams' `from.role`. On the wire it is `"byAPerson"`, with the
  value `said-by-a-person`, `said-by-a-bot` or `not-known`. Each reader
  decides what `notKnown` counts as: whether an agent may stay silent
  treats it as a person, and the hop count treats it as a bot.
- Breaking: a `message-said` without `"conversationKind"` or
  `"forTheAgent"` is now refused, where it used to read as `not-known`.
  Every translator already writes both.

## 0.27.0

Translators run inside the docking station, so nothing writes or reads a
translator program's answers.

- Breaking: removed `TranslationAnswer` and its cases,
  `encodeTranslationAnswer`, `decodeTranslationAnswer` and
  `TranslatorEntryKinds` (`translatedKind`, `translatorStartedKind`,
  `translatorDeployedKind`).
- Breaking: removed the decisions `EventBeforeModuleStarted`
  (`event-before-module-started`) and `AnswerUnreadable`
  (`answer-unreadable`). A decision entry with either `why` no longer
  decodes.
- Unchanged: `StepTaken` with `EventTranslated`, `EventUnreadable` and
  `TranslatorBehindRelay`, and `RelayedEventUnreadable`.

## 0.26.0

On is_conversation_vocabulary ^0.9.0 (from ^0.8.0), for the checked_json
0.6 window's pin list. It can be held only beside packages that are also on
conversation ^0.9.0.

- Breaking only in that range: this package names no type whose printing
  changed (`ReplyText` and `GrantedReplyKey` now print their length, not
  their text), and no wire changed.

## 0.25.0

The api half of running a module's translator as its own program, from the
station's runtime-module design (docking_station
`doc/runtime-module-station.md`, section 7) and whatsapp_module's
`doc/runtime-module.md`, section 1. On is_content_id ^0.2.1, for `BuildId`.

- Breaking: `TranslatesRelayedEvents.step` returns a `StepTaken<S>`:
  `EventTranslated(state, event)`, `EventUnreadable()` for a body no
  version of the translator reads, or `TranslatorBehindRelay` for an event
  on a newer version of its source's wire than the translator reads. A throw
  is no longer how a translator says it can't read an event. Every module
  changes its `step`.
- New: `TranslationAnswer`, a translator program's answer to one relayed
  event, with `encodeTranslationAnswer` and `decodeTranslationAnswer`:
  `{"build": "sha256:<hex>", "translated": <translated event>}` or
  `{"build": ..., "case": "nothing-to-admit" | "event-unreadable" |
  "before-module-started"}`.
- New: `translatedKind`, `translatorStartedKind` and
  `translatorDeployedKind` on `RelayedEventSource`, naming
  `<source>-translated`, `<source>-translator-started` and
  `<source>-translator-deployed`.
- New not-admitted decisions: `RelayedEventUnreadable`
  (`relayed-event-unreadable`), `EventBeforeModuleStarted`
  (`event-before-module-started`) and `AnswerUnreadable`
  (`answer-unreadable`), whose `event` names the answer's entry.
- Breaking: `NoTranslatorForSource` and its `no-translator-for-source` wire
  are gone. A relayed event whose envelope can't be read is
  `RelayedEventUnreadable`.
- Not yet: `DecidedAtEvent.event` and `CallSettingsChosen.event` keep their
  names until the station reads answers, when they become `answer`.

## 0.24.0

On checked_json ^0.6.0 (from ^0.5.0), with the vocabularies that moved to
it: is_shapes ^0.8.0, is_annotation_shapes ^0.8.0,
is_conversation_vocabulary ^0.8.0, is_model_vocabulary ^0.7.0 and
is_relayed_event_vocabulary ^0.6.0. It can be held only beside packages
that are also on checked_json ^0.6.0.

- Breaking: every type this package takes from those vocabularies now
  comes from their new versions. A package that names them moves with
  this one.
- Breaking: an `EventKey` is 1 to 600 printable ASCII characters other
  than space. An event or decision naming one outside that is refused.
- A refusal from checked_json names the whole path to the field it
  refuses. This package builds no `JsonFieldException` itself.
- No change to any wire this package writes.

## 0.23.0

On is_logbook_format ^0.5.0 (from ^0.4.0) and is_relayed_event_vocabulary
^0.4.0 (from ^0.3.0), for the cutover onto format 0.5.0. It can be held
only beside packages that are also on format ^0.5.0.

- Breaking: `RelayedEventSource`, `RelayedEvent` and `EventKey` now come
  from is_relayed_event_vocabulary 0.4.0. A package that names them moves
  to ^0.4.0 with this one. Nothing those types do changed.
- is_logbook_format 0.5.0 renames the driver pool vocabulary to driver
  vocabulary and drops the data the kind-may-not-follow and once-kind-again
  refusals carried. This package imports only `Kind` and uses none of the
  renamed kinds.
- No change to any wire this package writes.

## 0.22.0

On is_conversation_vocabulary ^0.6.0 (from ^0.5.0), is_logbook_format
^0.4.0 (from ^0.3.0) and is_relayed_event_vocabulary ^0.3.0 (from ^0.2.0).
is_airlock_api 0.33 is on is_logbook_format ^0.3.0, so it can't be held
beside this version. Deploy together:
modules and the airlock on conversation 0.6.0 go out in one window, on a
new logbook.

- Breaking: every reply endpoint this package reads or writes comes from
  conversation 0.6.0. A pinned-body endpoint always has a text field, so a
  decision recording a pinned endpoint with `"textField": null` (which
  0.5.x wrote for a conversation pinned only, such as WhatsApp Cloud's) is
  refused. A module whose text goes in a nested field emits no reply
  endpoint instead.
- Breaking: a source message id is 1 to 512 printable ASCII characters
  other than space. An event or decision naming one outside that is
  refused, as any unreadable id already was.
- Breaking: `RelayedEventSource`, `RelayedEvent` and `EventKey` now come
  from is_relayed_event_vocabulary 0.3.0. A package that names them moves
  to ^0.3.0 with this one. Nothing those types do changed.
- is_logbook_format 0.4.0 renames `driverReleaseExpected` and
  `wrongRelease`, drops `dispatchThroughLogbookStarted`, and adds two write
  refusals and a `RefusalWithoutDetail` case. This package uses none of
  them.
- The package's repository is now
  https://github.com/intersyntactic/docking_station_api.

## 0.21.0

On is_logbook_format ^0.3.0 (from ^0.2.0) and is_relayed_event_vocabulary
^0.2.0 (from ^0.1.0), so a package can depend on this one and on
is_airlock_api 0.31 together.

- Breaking: `RelayedEventSource`, `RelayedEvent` and `EventKey`, which this
  package uses in its own signatures, now come from
  is_relayed_event_vocabulary 0.2.0. A package that names them moves to
  ^0.2.0 with this one. Nothing those types do changed.
- is_logbook_format 0.3.0 adds two `RefusalWithoutDetail` cases. Nothing
  here switches over them.
- No change to any wire: events, decisions and choices read and write the
  same bytes.
- Docs name trajectory_runner, the loop launcher's new name.

## 0.20.0

On is_conversation_vocabulary ^0.5.0 (from ^0.3.3), taking 0.4.0's move to
is_web_address_vocabulary ^0.2.0 and 0.5.0's reply-body change in one
release, and on is_model_vocabulary ^0.6.0 (from ^0.5.0), which moves to
is_outcome_vocabulary ^0.2.0 and changes no code. Together these match
is_flight_rules 0.19.0's vocabulary set, so a package can depend on both.

- Breaking: a decision's reply endpoint, written once inside its
  translated event and read through the decision's `replyEndpoint`, is
  0.5.0's type. A package that names these types moves to
  is_conversation_vocabulary ^0.5.0 with this one.
- Breaking, on the wire: a decision is read only with its endpoint in the
  form 0.5.0 writes, pinned fields always carrying `textField`. A decision
  with an earlier form (`in-slack-conversation`, `mustBeAbsent`, or pinned
  fields with no `textField` key) is refused by `decodeDecision`, and by
  the trajectory followers wherever they read the endpoint (where something
  starts). A logbook written before this
  version can't be read by it; the upgrade starts a new logbook.
- An endpoint's `Origin` comes from is_web_address_vocabulary 0.2.0 through
  is_conversation_vocabulary, and compares as a site, so two spellings of
  one origin are equal. A package that names `Origin` itself depends on
  is_web_address_vocabulary ^0.2.0.

## 0.19.0

The relay wire moves out: `RelayedEventSource`, `RelayedEvent`,
`encodeRelayedEvent` and `EventKey` now live in is_relayed_event_vocabulary
^0.1.0 (https://pub.dev/packages/is_relayed_event_vocabulary), which this
package depends on and uses in its own signatures (`TranslatesRelayedEvents`,
every event's and decision's `key`), but does not export.

- Breaking: a package that names any of the four adds a direct dependency
  on is_relayed_event_vocabulary and imports them from there. Because both
  packages now name the same types, one `RelayedEventSource` value serves
  is_relay's delivery checks and a module's translator alike.
- `RelayedEvent.bytes` is now a view no one can write through, so what a
  relay recorded can't be changed under the entry that names it.
- No change to any wire: events, decisions and choices read and write the
  same bytes.

## 0.18.1

On is_logbook_format ^0.2.0, which no longer re-exports is_content_id;
`ObjectId` now comes from is_content_id, already a direct dependency. No
change to any type, wire or behaviour.

## 0.18.0

On is_shapes ^0.7.0, is_annotation_shapes ^0.7.0 and
is_conversation_vocabulary ^0.3.3. The same entries and translated events
are read, written and refused as in 0.17.

- Breaking: is_shapes types (`MissionId`, `TrajectoryId`, `EntryId`,
  `ActorId` and the rest) appear in this package's types, so a package that
  uses both must also be on is_shapes ^0.7.0. That is the one change
  needed to resolve with is_airlock_api 0.29.
- `readForTrajectoryFollowers` names a mission or trajectory an entry
  starts by `MissionId.startedBy` and `TrajectoryId.startedBy`, given the
  logbook's id for the entry, instead of hashing the entry's bytes itself.
  The digest is the same, so ids already recorded are unchanged.

## 0.17.0

On checked_json ^0.5.0 and is_annotation_shapes ^0.6.0. The same entries and
translated events are read and refused as in 0.16; only what a refusal says,
and its type, change.

- No refusal repeats what an entry or a module holds. A refusal is a
  `RefusalHoldingNoSentText`, a `FormatException` made from a `RefusedPart`:
  an enum value naming a field and what it should have been. Enum values are
  constants, so a refusal's words are fixed when the package is compiled, and
  no value read at run time can become part of them. A format value, an
  object's keys, a `case` name or a raw `how` no longer appears in a message,
  since an exception's message ends up in logs.
- Other packages' refusals no longer leave this one. Where
  is_conversation_vocabulary, is_annotation_shapes, is_model_vocabulary or
  checked_json refuses a part (`node`, `change`, `verdict`, `replyEndpoint`,
  `settings`, `joiners`), `decodeTranslatedEvent` and
  `CallSettingsChosen.fromJson` throw a refusal of that part instead. Some of
  those packages' messages repeat the sender's text.
- Breaking for a caller that catches `JsonFieldException`: a missing or
  malformed field of a translated event (`addressInExternalSystem`, `key`,
  `from`, `case`, `joiners`, `conversationKind`, `forTheAgent` and the rest)
  was a `JsonFieldException` and is now a `RefusalHoldingNoSentText`. Both
  are `FormatException`s, so a caller that catches `FormatException` is
  unaffected. Its message names the part and what it should have been, as
  before, with wording that changed for some parts.
- `UnreadableForTrajectoryFollowers.why` passes on this package's refusals
  and nothing else. Where a makeup parser, a rules table parser or
  `JsonObject.decode` refuses, `why` says which part
  (`` `trajectoryMakeup` is not a makeup ``, `not a rules table`) without
  their words. A caller that matched a parser's reason in `why` gets only the
  part now.
- `RefusalHoldingNoSentText` and `RefusedPart` are exported, so a caller can
  pass on a refusal's message only when it is one, or switch on its part.
- Tests hold it: nothing in `lib/` builds a `FormatException` or
  `JsonFieldException` or declares another `FormatException` subclass, and no
  `catch` binds an exception other than a `RefusalHoldingNoSentText`. Another
  test plants a marker in 21 places a sender writes, and finds it in no
  refusal.

## 0.16.0

Breaking for an exhaustive switch over `DecisionReadForTrajectoryFollowers`,
`TranslatedEvent`, `EventAboutEarlierMessage` or `EventNotAdmittedToMission`,
each of which has a new case. A follower on 0.15 reads an admission with
the new translated event case as unreadable, and stops, so every follower
is deployed on 0.16 before any module writes one. The new `why` needs no
such order: a follower never reads `why`, and only the docking station
decodes it. A follower on 0.15 that reads a `call-settings-chosen` entry
(the loop launcher reads every entry) knows no such kind, so reads it as
`NotADecision` and skips it: no choice is applied, so
its trajectories' calls keep going out as they did, never as something no
one chose.

- A person's choice of settings, as a module translates it,
  `PersonChoseCallSettings` (`person-chose-call-settings`): who chose, the
  message they chose it `on`, the sign-in, model and effort (always a
  level), and `how`. It is an `EventAboutEarlierMessage`, so it goes on the
  trajectory open at its address as `EventAboutEarlierMessageOnTrajectory`,
  starting no turn and never a trajectory, and a follower reads it as
  `EventGoesOnTrajectory`, so the trajectory's loop sees it. Where no
  trajectory is open it is `SettingsChoiceHasNoTrajectory`
  (`settings-choice-has-no-trajectory`). The docking station then writes
  the `CallSettingsChosen` below naming this event.
- `readForTrajectoryFollowers` takes `logbookId:`, the id the logbook gave
  the entry (the client's `Entry.id`), and names a rules version and a
  settings choice by it. It no longer hashes the entry's bytes into an
  `EntryId`, since only the logbook makes an entry's id; is_shapes 0.7.0
  removes `EntryId.of`. Every caller passes the id it already has.
- `HowCallSettingsWereChosen.toJson`/`fromJson`, and `encodeCallSettings`/
  `decodeCallSettings` for the `settings` field, shared by the event and the
  choice entry.

- A person's choice of a trajectory's call settings, `CallSettingsChosen`,
  recorded as a `call-settings-chosen` entry
  (`DockingStationEntryKind.callSettingsChosen`, not one of `decisions`).
  It holds the relayed entry the person acted in (`event`), the
  `chooser`'s `ActorId`, the sign-in and model, and an effort that is
  always a level, never null: the one the dialog or the effort menu showed
  when the person changed nothing. It names no trajectory: a follower takes
  it from the docking station's admission of `event`, so a choice can't
  name another trajectory than the one its event went on, and a follower
  that saw no such admission acts on nothing. `how` records
  `ChosenInDialog` (Teams), `ChosenFromMenuInMessage` (Slack's menus after
  its message shortcut) or `AcceptedProposal(proposal)`. It names its own format,
  `"choiceFormat": 1`, and is read strictly. Only the service's user may
  write it; the airlock judges each choice against the newest rules.
- `readForTrajectoryFollowers` reads it as `CallSettingsChosenRead(entry,
  choice)`, `entry` being the entry's own hash, which the airlock's
  decision on it records, and anything else of that kind as unreadable.
  `trajectory_followers.dart` now reaches is_model_vocabulary and the
  is_outcome_vocabulary under it, neither of which decodes what people
  said, and the import test allows those two.
- Docs: an admission goes to a mission, on a trajectory or not; and the
  follower refuses what `decodeDecision` refuses only in the fields it
  reads. A join whose joiners are empty is read by the follower and
  refused by `decodeDecision`, and a test now holds that.

## 0.15.0

Breaking, for the rules-table batch (live rules, in a fresh logbook): a
trajectory's start carries its makeup, and what may leave the machine is
the newest rules version's.

- Decision format 2, and only 2. An entry in format 1, or with no format,
  is refused for its format by both readers, as format 2 is by an older
  one, so a logbook holding both shapes says why.
- `EventAdmittedToMission` is sealed, with one case for each place an
  admission may go, each holding only the events that may go there, so a
  join, a change or a verdict can't be built as starting a trajectory:
  `SaidOnTrajectory(trajectory, startsTurn)` and
  `SaidStartsTrajectory(mission, trajectoryMakeup)`, under
  `MessageSaidAdmitted`, whose `startsTurn` is always true on a start;
  `EventAboutEarlierMessageOnTrajectory(trajectory)`; and
  `JoinIntoMission(mission)` and `JoinStartsMission(trajectoryMakeup)`,
  under `JoinAdmitted`. `AdmittedPlacement`, `OnTrajectory`,
  `StartsTrajectory`, `IntoMission` and `EventAdmittedToMission.starts` are
  gone, and so are the constructor's checks, which the cases replace. The
  wire is unchanged: `decodeDecision` reads each shape as exactly one case
  and refuses every other combination.
- A new sealed `EventAboutEarlierMessage`, with `earlierMessage`, over
  `MessageChanged` and `ShownMessageJudged`.
- The follower refuses an admission whose event may not go where it says,
  such as a join that starts a trajectory, which it used to read as a
  start. It now refuses an event case it doesn't know, as
  `decodeDecision` does.
- `DecisionEntryKind` is `DockingStationEntryKind`, since it holds the
  rules version too, and its `all` is `decisions`.
- An admission that starts something holds `trajectoryMakeup` where it
  held `rules`: flight_rules' `TrajectoryMakeup`, passed through unread as
  before.
- The reply endpoint is written once, as the translated event's own
  `replyEndpoint`. The copy beside it is gone, with the check that the two
  agreed, so the follower and `decodeDecision` can't read different
  destinations. The follower reads that one field without decoding the
  rest of the event.
- A `rules-version` entry, `DockingStationEntryKind.rulesVersion`, is a version
  of the rules table: its body is the table as `RulesTable.toJson` writes
  it, and the version is the entry's own hash, as an `EntryId` so
  flight_rules' `RulesVersion` takes it as it is. An operator command
  writes it as a user of its own, never the service, version 1 before any
  admission. It is not a decision, so `DockingStationEntryKind.decisions`
  leaves it out.
- `readForTrajectoryFollowers<M, T>` takes `trajectoryMakeup:` and
  `rulesTable:`, each a parser that throws a `FormatException` for JSON
  that isn't one, as `TrajectoryMakeup.fromJson` and `RulesTable.fromJson`
  do, so either can be passed as it is. The reason a parser gives is the
  `UnreadableForTrajectoryFollowers` reason. Every case takes the two type
  parameters.
- A new case, `RulesVersionRead(version, table)`.
- `TrajectoryStarts` has `trajectoryMakeup` for `rules`, and the start's
  `address` and `containingAddress`, read from the translated event's two
  plain address strings without decoding the rest. `missionAddress` of the
  two is what a rules row's `where` is matched against. A start whose
  translated event has no valid address is unreadable.
- The reader's library states the guarantee followers rely on: in logbook
  order, every trajectory's start comes after some rules version.

## 0.14.0

Breaking: on is_conversation_vocabulary ^0.3.0, whose types this package's
own types carry.

- Depends on is_conversation_vocabulary ^0.3.0. Its `ReplyEndpoint` has a
  third case, `RepliesThroughDriverToAddress`, and `origin`,
  `admitsAddress` and `redirectsStayUnder` move onto its new
  `WebReplyEndpoint`. A decision now reads and writes an endpoint of any of
  the three cases. A reader on an older version refuses an entry with the
  new case, so every reader moves before any module writes it.
- For a package coming from 0.12.x: this release includes 0.13.0, so
  `path_start.dart` is gone. Read with `trajectory_followers.dart`, which
  0.12.2 also has.
- `trajectory_followers.dart` may reach the four vocabulary files its
  reply endpoint now exports: an address, a driver's send, the reply's own
  text and the granted reply key. None of them reads what people said, and
  the import-graph test holds that.

## 0.13.0

Breaking for readers of `path_start.dart`; the wire doesn't change.

- `path_start.dart` is now `trajectory_followers.dart`, and
  `readTrajectoryStart` is now `readForTrajectoryFollowers`. It reads any
  logbook entry for what a follower of trajectories acts on, so the loop
  launcher can follow trajectories the way the airlock does, without
  decoding what people said. It returns one case of the sealed
  `DecisionReadForTrajectoryFollowers`:
  - `TrajectoryStarts`, which was `EntryStartsTrajectory`;
  - `EventGoesOnTrajectory`, carrying the trajectory the event goes on, and
    `EventJoinsMission`, carrying the mission. These were both the bare
    `EntryStartsNoTrajectory`;
  - `MissionEndedRead` and `TrajectoryClosedRead`, for both close cases;
  - `EventNotAdmittedRead`, whose body is checked only for its format,
    `event` and `by`;
  - `NotADecision`, for a kind the docking station never writes;
  - `UnreadableForTrajectoryFollowers`, which was `UnreadableTrajectoryEntry`.
    It now means only a decision kind not written as the docking station
    writes it.
- `DecisionKindForTrajectoryFollowers` names the four decision kinds
  without loading the main library. A test holds it equal to
  `DecisionEntryKind.all`.
- `OperatorName` is in a file of its own, which imports nothing, so both
  readers share its rule. The main library still exports it.

## 0.12.2

Published from the `release/api-0.12` branch, after 0.13.0: 0.13.0's reader,
added beside `path_start.dart`, so a package that never imported
`path_start.dart` needs no move to 0.13. The wire doesn't change.

- `trajectory_followers.dart` and everything 0.13.0 lists above, unchanged.
- `path_start.dart` and `readTrajectoryStart` are kept, unchanged, and
  documented as superseded by `trajectory_followers.dart`.

## 0.12.1

- `RelayedEvent.at`'s doc no longer says a relay must never use its own
  clock. 0.12.0 said it must, and that was wrong: nothing in the docking
  station orders or deduplicates by `at`, and a redelivery that becomes a
  new entry is decided once by its `EventKey`. `at` is whatever time its
  relay records, its own clock or one the source gave. Documentation only.

## 0.12.0

Breaking for imports only; the wire doesn't change.

- `AddressInExternalSystem` now comes from is_conversation_vocabulary
  (^0.2.1), which declares it once for every package. This package no
  longer declares or re-exports it: import it from
  `package:is_conversation_vocabulary/is_conversation_vocabulary.dart`.
  It parses exactly the addresses it did before.
- `RelayedEvent.at` is documented as when the event happened, as its source
  reports it. It is hashed with the rest of the entry, so a relay that
  stamped its own clock would turn every redelivery into a new entry.

## 0.11.0

Breaking. Every entry already in a logbook still reads, but a 0.10 reader
refuses an entry 0.11 writes, since it doesn't know `"forTheAgent"`.

- Every decision entry names its format: `"decisionFormat": 1`. An entry
  with none is one written before the field existed, and reads as before.
  Both readers (`decodeDecision` and path_start's `readTrajectoryStart`)
  refuse any other format. This lets the next field land reader first:
  readers learn format 2, and only once every live reader knows it does the
  docking station write it, so no more all-readers windows for a new field
  or value.
- `MessageSaid` takes a required `forTheAgent`, a `WhetherForTheAgent`:
  every message where it was said is for the agent (a one-to-one chat, or
  a place that delivers only what is for the agent, as Teams delivers only
  @mentions), it mentions the agent, it replies to the agent (to a message
  of the agent's, or in a thread the agent has posted in), it does none of
  these, or not known. It is what
  decides whether a message starts a turn, and only the module can tell
  it: one kind of conversation delivers differently in different external
  systems, as a Teams group chat delivers only @mentions while a WhatsApp
  group delivers everything. On the wire it is `"forTheAgent"` inside a
  `message-said` translated event. An entry written before it existed
  reads as not known, as a missing `conversationKind` does. A value it
  doesn't know is refused.
- `TranslatesRelayedEvents` documents that the docking station discards
  the state a translator returns for a redelivered event (an address and
  key already translated).

## 0.10.0

Breaking. Every entry already in a logbook still reads.

- `MessageSaid` takes a required `conversationKind`, a `ConversationKind`
  from is_conversation_vocabulary: one-to-one, group chat, public channel,
  private channel, or not known. An agent answers only where its owner can
  see, so every translator states the place, and "not known" is a case,
  never a silent default. On the wire it is `"conversationKind"` inside a
  `message-said` translated event. An entry written before the field
  existed has none, and reads as not known (Nick, 28 Nov). Such an entry
  is only ever history, never decided again. A kind it doesn't know is
  refused.

- On is_conversation_vocabulary ^0.2.0. A reply endpoint is now one of two
  general cases, named for how a reply is kept to its conversation:
  `RepliesUnderWebAddress` (by where it is sent) or
  `RepliesWithPinnedBodyFields` (by fields its body must equal, may not
  carry, or alone may carry). The Slack-specific `RepliesInSlackConversation`
  is gone. A decision recorded with the old `in-slack-conversation` endpoint
  still reads, as the pinned fields it meant: a threaded one pins its
  `thread_ts`, and an unthreaded one requires `thread_ts` to be absent. A
  test holds that for both readers.
- On checked_json ^0.4.0, where a `JsonObject` can't be changed at any depth
  and `JsonObject.of` copies its map, so it is never `const`.
- On is_annotation_shapes ^0.5.0, its release on checked_json ^0.4.0.
- A test holds `readTrajectoryStart` and `decodeDecision` to the same
  pinned-fields endpoint. `path_start.dart` reaches the vocabulary's
  renamed `reply_endpoint_case.dart`, allowed by name.

## 0.9.0

Breaking in code only. The logbook's JSON is unchanged.

- Depends on is_conversation_vocabulary ^0.1.1 in place of both
  is_conversation_shapes and is_conversation_reply_vocabulary, which it
  merges. `UserSaid`, `WhatChanged`, `SourceMessageId` and `ReplyEndpoint`
  now come from it, as different Dart types from the old packages' ones, so
  a program that builds a `TranslatedEvent` moves to is_conversation_vocabulary
  in the same change.
- On checked_json ^0.3.0. Every entry is decoded refusing an object that
  names a field twice, where `jsonDecode` kept the last value without a
  word. Such an entry now reads as one this package does not write.
- On is_annotation_shapes ^0.4.0, its release on checked_json ^0.3.0.
  `VerdictOnShownMessage` is unchanged.
- `path_start.dart`, which the airlock imports, takes `ReplyEndpoint` from
  is_conversation_vocabulary's `reply_endpoint.dart` alone, and a test holds
  that it reaches none of that package's stranger-facing files (`UserSaid`,
  `Quote`, `WhatChanged`).
- `RelayedEventSource`, `encodeRelayedEvent`, `RelayedEvent` and the
  relayed entry's `{"at","bytes"}` are unchanged.
- Loads the is_lint_rules analyzer plugin. Each decoder reads its entry
  through a `JsonObject` instead of a map. A not-admitted decision's `why`
  and a translated event's `case` are now enums, each parsed once, and every
  switch on a sealed decision names each of its cases. The wire is unchanged.
  `readTrajectoryStart` still accepts a `case` it doesn't know, as before.

## 0.8.0

Breaking in code only. The logbook's JSON is unchanged.

- Depends on is_conversation_reply_vocabulary ^0.1.0, is_reply_vocabulary's
  new name, instead of the old name. `ReplyEndpoint` and the other reply
  types now come from the new package. Dart treats them as different
  types from is_reply_vocabulary's, so a program that still reaches
  is_reply_vocabulary, directly or through another package, must move
  to is_conversation_reply_vocabulary as well.
- No longer re-exports the reply types. `ReplyEndpoint`,
  `RepliesUnderWebAddress`, `RepliesInSlackConversation`, `SlackChannelId`,
  `SlackMessageTimestamp`, `encodeReplyEndpoint` and `decodeReplyEndpoint`
  are imported from is_conversation_reply_vocabulary, which a consumer
  depends on directly.

## 0.7.0

Breaking in code only. The logbook's JSON is unchanged.

- On is_reply_vocabulary ^0.2.0, so the re-exported `encodeReplyEndpoint`
  returns a checked_json `JsonObject` instead of a `Map`.
- path_start may reach checked_json, which is trusted: it reads fields of
  a value already decoded as JSON and decodes nothing a stranger shaped.

## 0.6.0

Breaking in code only. The logbook's JSON is unchanged, so 0.5.0 and
0.6.0 read each other's entries.

- `ReplyEndpoint`, its cases, `SlackChannelId` and
  `encodeReplyEndpoint` / `decodeReplyEndpoint` are now declared in
  [is_reply_vocabulary](https://pub.dev/packages/is_reply_vocabulary)
  and re-exported from both libraries here, so drivers and the airlock
  share one type without depending on this package. A package that also
  imports is_reply_vocabulary needs this version: 0.5.0 declares its own
  copy, which is a different type.
- `SlackThreadTimestamp` is now `SlackMessageTimestamp`, since a Slack
  timestamp names any message. The field is still `thread`.
- `RelayedEvent.bytes` is what the source's relay recorded: the bytes as
  they came, or only the fields its translator reads, where the rest can
  carry credentials.

## 0.5.0

Breaking, in code and in the logbook: a start entry's reply endpoint
changes shape, so 0.5.0 goes live only while the logbook holds no start
entries.

- Where replies go is `ReplyEndpoint`, sealed, one case for each way an
  external system takes replies:
  - `RepliesUnderWebAddress(prefix)`: replies go under a web address that
    names the conversation, as Teams' Bot Connector takes them. This is
    0.4.0's `AddressPrefix`, wrapped.
  - `RepliesInSlackConversation(origin, channel, thread?)`: Slack takes
    every reply at one address and names the conversation in the
    request's body, so the reply is confined by `channel` and `thread`, and
    `origin` is what a trajectory's rules allow it to reply through.
    `SlackChannelId` and `SlackThreadTimestamp` parse Slack's forms.
- `AddressedEvent.replyEndpoint`, `EventAdmittedToMission.replyEndpoint`
  and path_start's `EntryStartsTrajectory.replyEndpoint` are
  `ReplyEndpoint?`. path_start exports the type.
- In the entries it is
  `{"case": "under-web-address", "addressPrefix": {...}}` or
  `{"case": "in-slack-conversation", "origin", "channel", "thread"?}`,
  read strictly by `decodeReplyEndpoint`.

## 0.4.0

Breaking, in code and in the logbook. Published only into a fresh logbook:
a reader on 0.4.0 refuses 0.3.0's entries, and a reader on 0.3.0 refuses
0.4.0's.

- A module's "reading" is its translator, since it turns each of its
  relay's events into the docking station's terms, carrying state from one
  event to the next:
  - `ModuleReading<S>` is `TranslatesRelayedEvents<S>`.
  - `EventReading` is `TranslatedEvent`.
  - `encodeReading` and `decodeReading` are `encodeTranslatedEvent` and
    `decodeTranslatedEvent`; `readingNodeShapes` is
    `translatedEventNodeShapes`.
  - `NoReadingForSource` is `NoTranslatorForSource`, and
    `ReadingFoundNothing` is `TranslatorFoundNothing`.
  - `EventAdmittedToMission.reading` and
    `TrajectoryClosedBecausePersonAsked.reading` are `.translatedEvent`.
- A relayed event's source is its entry's kind, never its body, so the
  logbook's sender table vouches for it: each relay records its events as
  `<source>-event` (`teams-event`), and only that relay's user may write
  the kind. `RelayedEventSource` is the source, with its `kind` and
  `ofKind`. `RelayedEvent.read` takes the entry's kind, and the body is
  `{"at", "bytes"}` alone; a body that names a source is refused.
  `encodeRelayedEvent` writes one, for a relay. The kinds `event` and
  `arrived` are gone. `TranslatesRelayedEvents.source` is a
  `RelayedEventSource`.
- A close names the trajectory it closes:
  `PersonAskedToCloseTrajectory.trajectory`, the one the pressed reply was
  sent in, as the reply carries it (`"trajectory"` on the wire). So a close
  on an old reply closes that reply's trajectory, never whichever is open
  at the address now. It closes only the trajectory open at its address;
  any other is `CloseAskedForTrajectoryNotOpenAtAddress`
  (`close-asked-for-trajectory-not-open-at-address`), which replaces
  `CloseAskedAtAddressWithNoTrajectory`.
- Every translated event names where replies to it go:
  `AddressedEvent.replyEndpoint`, an `AddressPrefix` from
  is_web_address_vocabulary ^0.1.1, null when the module can't name one. It
  travels inside `translatedEvent` as `replyEndpoint`, written by
  `encodeAddressPrefix`. An admission that starts a mission or a trajectory
  copies it to the entry's top level beside `rules`
  (`EventAdmittedToMission.replyEndpoint`), and path_start reads it there
  (`EntryStartsTrajectory.replyEndpoint`), so the airlock has it without
  decoding the translated event. A copy that differs from the translated
  event's, or one on an entry that starts nothing, makes the entry
  unreadable.
- In the entries: the `reading` field of `event-admitted-to-mission` and
  `trajectory-closed` is `translatedEvent`, and the `why`s
  `no-reading-for-source` and `reading-found-nothing` are
  `no-translator-for-source` and `translator-found-nothing`.

## 0.3.0

- Published as `is_docking_station_api`, the same code as
  `is_admission_vocabulary` 0.3.0. Imports become
  `package:is_docking_station_api/is_docking_station_api.dart` and
  `package:is_docking_station_api/path_start.dart`.

- A trajectory can be closed by an operator, from outside its
  conversation: `TrajectoryClosedByOperator`, with the operator's
  `OperatorName` and a reason, decided by a person and at no event. Its entry
  is a `trajectory-closed`, so the logbook closes the trajectory's chains as
  for any close:
  `{"by": "person", "trajectory", "mission", "operator", "reason"}`.
- `TrajectoryClosed` is sealed, holding `trajectory` and `mission`; a close a
  person asked for at the address is `TrajectoryClosedBecausePersonAsked`,
  whose entry is unchanged. A reader matching `TrajectoryClosed(:trajectory)`
  takes both cases with no change.
- Breaking: `event` moved off `AdmissionDecision` to the new sealed
  `DecidedAtEvent`, which every decision but the operator's close is. Read
  it with `if (d case DecidedAtEvent(:final event))`. A reader on 0.2.x reads
  an operator's close as no decision at all, so move to 0.3.0 before one is
  written.

## 0.2.0

- Depends on the logbook's formats alone: `Kind` from is_logbook_format
  ^0.1.0 and `ObjectId` from is_content_id ^0.2.0. It no longer depends on
  is_logbook or is_logbook_client, so nothing that imports it carries the
  logbook's writer or its socket client. `path_start.dart` now reaches no
  logbook package at all, and its import-graph test holds that.
- `DecisionEntryKind.trajectoryClosed` is the logbook's own
  `Kind.trajectoryClosed`.
- Breaking only in that `Kind` is now is_logbook_format's class: move to
  is_logbook_client ^0.3.0 (or is_logbook ^0.3.1), which share it.

## 0.1.1

- Docs only: the logbook is called the logbook throughout, never "the
  record", and `PersonAskedToCloseTrajectory` names both ways a close is
  asked: the "Close trajectory" action on any message, and the Close button
  on the agent's card. Comments say what the code does, with no dated
  rulings or attributions. One test is renamed to "the logbook words are
  the ones promised to their readers". No type, name or wire change.

## 0.1.0

- The vocabulary other repos import to speak with the docking station, split
  out of is_docking_station 0.3.0 with no change to any type or to the wire:
  readings (`ModuleReading`, `EventReading` and its cases, `RelayedEvent`),
  decisions (`AdmissionDecision` and its cases), their logbook encoding
  (`encodeReading`, `decodeReading`, `encodeDecision`, `decodeDecision`,
  `DecisionEntryKind`), and `path_start.dart` for the airlock.
- How the docking station decides (`decide`, `DecidedSoFar`, its rules and
  `runDockingStation`) is not here: it lives in the docking station service,
  which nothing else imports.
