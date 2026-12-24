Each version is tagged `is_docking_station_service-vX.Y.Z` on the commit it
is built from, and a deploy names the tag. Versions up to 0.15.4 were built
from the `service/` folder as `docking_station_service` and are tagged
`docking_station_service-vX.Y.Z`.

## 0.29.1

On is_flight_rules ^0.33.1 (locked with is_program_request_vocabulary
0.8.1) for the r4.1 deploy. Writing a rules version reads a `runProgram`
row whose built-file route names its `contentType`, and refuses one that
doesn't. The makeup file is read more strictly: a given tool that runs a
program the makeup's `programsItMayRun` doesn't list is refused at start,
where before only the flight director refused the run.

## 0.29.0

On is_flight_rules ^0.33.0 and is_tool_definition_vocabulary ^0.13.2 for
r4.1's documents on files (with is_conversation_vocabulary ^0.14.1, and
is_program_request_vocabulary 0.8.0, is_web_request_vocabulary 0.14.0 and
is_action_vocabulary 0.4.1 through flight_rules). A makeup may give a run
tool, which names its program, so a makeup giving read_docx or write_docx
is read rather than refused at start. Writing a rules version accepts
`savesToFile` fetch rows, `runProgram` rows and `createFromBuiltFile` rows,
and refuses a table written with 0.32.2's `readsText` or
`createFromBuiltBody`. Deploy the flight director on 0.33.0 before writing
a table that uses the new rows. A refused config, makeup file or rules
table is now reported in plainer words.

## 0.28.1

On is_flight_rules ^0.32.2 (locked with is_web_request_vocabulary 0.13.2,
is_web_address_vocabulary 0.4.5 and checked_json 0.7.7) for r4's
documents. Writing a rules version now accepts a fetch row that reads a
window of text (`readsText`, read by a named program release) and a
`createFromBuiltBody` row, which creates by PUT and refuses to replace
only as far as its operator named the site's option rightly, and refuses a table written with 0.32.1's `readsWordText`. Deploy the flight
director on 0.32.2 before writing a table that uses either new row: an older
reader refuses it.

## 0.28.0

On is_docking_station_entries ^0.37.0, is_flight_rules ^0.32.0,
is_model_vocabulary ^0.10.0, is_conversation_vocabulary ^0.14.0 and
is_relayed_event_vocabulary ^0.12.0: a sign-in is an account. A settings
choice is written with `settings.account`, and this build reads only relay
heads in format 3, so deploy the relays on is_relayed_event_vocabulary
0.12.0 with it, on a fresh logbook. A rules table's `startingModel` names
an `account`. The tool that writes a settings choice by hand takes
`--account` where it took `--sign-in`.

## 0.27.0

On is_flight_rules ^0.30.0, which brings is_trajectory_os_user_vocabulary
0.4.0, is_file_request_vocabulary 0.9.0 and is_action_vocabulary 0.3.0:
a suit or loop user is named for its agency (`hart-suit-3`), and the old
`suit-3` form no longer parses. No change to the station's own code.

## 0.26.1

Locks is_program_request_vocabulary 0.7.1 (was 0.7.0), the version the
drivers and the flight director lock for r4. No code change; entries stay
at 0.36.0.

## 0.26.0

On is_docking_station_entries ^0.36.0: a decision that starts a
trajectory reads where its posts go from the translated event's
`postEndpoint`, which was `conversationEndpoint`. This build reads only
relays on is_relayed_event_vocabulary ^0.11.0, whose delivery entry is
a head and the evidence, with no learnt line, under head format 2; a
format-1 head is decided unreadable, for good. Deploy the relays on head
format 2 before or with this station, on a fresh logbook.

On is_flight_rules ^0.29.0: `write_rules_version` reads and writes rules
format `v4` only, so the operator's rules file must be `v4`, with
`keeps` on every fetch and web-request grant, an `askWhetherToGoOn` text,
and no two rows that could grant one request. Write the `v4` rules
version before the flight director that reads it starts.

The makeup file is read as written by the operator, with no part shaped
by a sender (checked_json's `VouchedJsonValue.notWrittenBySender`), so a
refusal of a tool's call may name the fields its schema declares.

On the checked_json 0.7 generation: checked_json ^0.7.6,
is_tool_definition_vocabulary ^0.13.0, is_conversation_vocabulary
^0.13.0, is_logbook_client ^0.16.0 with is_logbook_vocabulary ^0.11.0 in
place of is_logbook_format, and is_node_vocabulary in place of is_shapes.
A refusal of the config or makeup file numbers an address key by its
position in sorted order.
is_flight_rules 0.29.0 brings is_program_request_vocabulary ^0.7.0,
is_file_request_vocabulary ^0.8.0, is_action_vocabulary ^0.2.0 and
is_trajectory_os_user_vocabulary ^0.3.0 with it; the station names none of
them.

## 0.25.0

A relay's delivery head names its format (is_relayed_event_vocabulary
^0.10.0). A head in a format newer than this build reads stops the docking
station with exit 69, before anything from it is decided: it may be good,
and a build that reads it decides it, and what follows, from the logbook.
The service manager doesn't restart on 69. A head broken under a format
this reads is still decided as one `RelayedEventUnreadable` at position 0.
Deploy the station before its relays.

Whether a message is for the agent: its module now says only what the
platform does (a mention, a quote of one of the agent's posts, a
conversation where every message is for the agent). A message said by a
person at an address whose trajectory is open starts a turn, mention or
not; a bot's message there, the agent's own post among them, or one whose
author isn't known, starts none. With no trajectory open, only the
module's word starts one, so after a close a person mentions the agent to
start again.

"Reply" is "post" for the agent's message: the endpoint is
`conversationEndpoint`.

## 0.24.0

The entries it writes come from `is_docking_station_entries` ^0.34.0, which
is `is_docking_station_format` 0.33.0 renamed, in `packages/entries`. No
change in what it decides or writes.

## 0.23.0

The docking station runs no translator. Each relay translates what it
receives and records one entry per delivery: its translations, then what
its translator learnt, then the evidence. The docking station reads only
the translations (is_relayed_event_vocabulary's `RelayedTranslation`) and
never the evidence, so no outsider's bytes are parsed here. Deploys only on
a fresh logbook lifetime.

On is_docking_station_format ^0.33.0, is_relayed_event_vocabulary ^0.9.0,
is_logbook_format ^0.9.0 and is_logbook_client ^0.14.0.

- Each translation in a delivery is decided on its own, in order, named by
  its entry and position: a translated event is admitted or declined as
  before, `nothing-to-admit` is `TranslatorFoundNothing`, and `unreadable`
  is `RelayedEventUnreadable`. A delivery whose translations can't be read
  at all is one `RelayedEventUnreadable` at position 0, noted once.
- The config file names the sources the docking station reads, beside the
  addresses let in: `{"sources": ["teams", ...], "addressesLetIn": [...]}`.
  An empty list, a source named twice, or a name that isn't a source's
  stops it at start (78). Adding a source is a config line, a sender-table
  line for its relay and a `reads:` grant, and no release.
- The programs are in `bin/` again: `docking_station`, `subscribed_kinds`,
  `close_trajectory` and `write_rules_version`, each running its command.
  `subscribed_kinds` takes `--config=PATH` beside `--start-kind`, and
  prints the docking station's kinds for the config's sources.
- Gone: the `translators:` parameters, `TranslatorWithState`, the exit 69
  for a translator behind its relay, and the replay command
  (`runTranslateRecordedEventsCommand`), since a recorded translation is
  final.

## 0.22.0

On is_docking_station_format ^0.32.0 and is_relayed_event_vocabulary
^0.8.0: the translated event and the translator interface are now the
vocabulary's, and imported from there. Nothing the service reads, decides
or writes changes; a translator given to the commands implements the
vocabulary's `TranslatesRelayedEvents`.

## 0.21.0

The service moves to `packages/service`, in a pub workspace beside
`packages/format`, which is `is_docking_station_api` renamed to
`is_docking_station_format` (0.31.0, the same code as 0.30.0). One
`pubspec.lock` at the repo root resolves both. infra builds the service
from `packages/service` and reads the lock at the root.

On is_docking_station_format ^0.31.0, is_conversation_vocabulary ^0.11.0,
is_flight_rules ^0.25.0, is_logbook_client ^0.13.0, is_logbook_format
^0.6.0 and is_relayed_event_vocabulary ^0.7.0. Deploys only on a fresh
logbook lifetime, as 0.20.0 does.

- An address now parses only from one of five sources: teams, slack,
  whatsapp, whatsapp-linked or github. An `addressesLetIn` entry or a
  `byMissionAddress` key in the makeup file from any other source stops the
  service at start, and an `inMission` or `atTrajectoryAddress` address
  from any other source in a rules file is refused by the
  write-rules-version command.

## 0.20.0

On is_docking_station_api ^0.28.0, where a `MessageSaid` says whether a
person or a bot said it (`byAPerson`), and an entry missing it,
`conversationKind` or `forTheAgent` is refused rather than read as not
known. The station reads its own admissions back on restart, so this
version can't go on from a logbook holding admissions written before
0.20.0: it deploys only on a fresh logbook lifetime. Nothing reads
`byAPerson` yet; the hop stamps will, stamping `notKnown` like a bot.

## 0.19.0

The translators move out of the service. Each command is a function that
returns its exit code, and the programs are built in infra's
`docking_station_with_translators`, which passes its list of translators
in. Flags, exit codes and output are as they were.

- `runDockingStationCommand(arguments, translators:)`,
  `printSubscribedKinds(arguments, translators:)`,
  `runCloseTrajectoryCommand(arguments)`,
  `runWriteRulesVersionCommand(arguments)` and
  `runTranslateRecordedEventsCommand(arguments, translators:)` replace
  `bin/` and `tool/translate_recorded_events.dart`. A program runs one with
  `exit(await ...)`. `example/station_commands.dart` runs all five with no
  translators, and CI compiles it.
- `compiledInTranslators` is gone, and with it the dependencies on
  is_teams_module and is_whatsapp_module.
- On is_docking_station_api ^0.27.0, which drops the decisions of the
  retired translator-as-a-program design (`EventBeforeModuleStarted`,
  `AnswerUnreadable`). That design's doc in this repo is deleted.
- An operator's close reads `call-settings-chosen` entries, since the
  chain's tip can be one: close_trajectory's reads grant needs that kind.

## 0.17.0

For the checked_json 0.6 window, on the cutover's logbook. On checked_json
^0.6.0, is_shapes ^0.8.0, is_logbook_format ^0.5.2, is_logbook_client
^0.12.0, is_docking_station_api ^0.24.0, is_conversation_vocabulary ^0.8.0,
is_flight_rules ^0.23.0, is_relayed_event_vocabulary ^0.6.0,
is_teams_module ^0.2.0 and is_whatsapp_module ^0.2.0, with
is_tool_definition_vocabulary ^0.11.0 as a new direct dependency.
bin/subscribed_kinds.dart prints the same lines as 0.16.0.

- An event key is now 1 to 600 printable ASCII characters, no spaces
  (is_relayed_event_vocabulary 0.6.0). Before deploying on the cutover's
  logbook, every key its recorded deliveries translate to must pass.
- A refusal in the config or makeup file names the whole path to the
  field, and a `byMissionAddress` key by its position
  (`byMissionAddress{2}`) rather than the key's text. Two keys that name
  the same address are refused.
- A makeup's given tools are read with `ProposalCheck.none`: the airlock
  checks each tool's proposal when it is called, as before.

## 0.16.0

For the dispatch cutover: one fresh logbook, on is_logbook 0.10.0. The
service is the repo's root package, renamed `is_docking_station_service`,
and `is_docking_station_api` moved to its own repo,
https://github.com/intersyntactic/docking_station_api.

On is_logbook_format ^0.5.0, is_logbook_client ^0.11.0,
is_docking_station_api ^0.23.0, is_conversation_vocabulary ^0.6.0,
is_flight_rules ^0.22.0, is_teams_module ^0.1.0 and is_whatsapp_module
^0.0.9. is_relayed_event_vocabulary ^0.4.0 is a direct dependency, since
the api no longer passes `RelayedEvent`, `RelayedEventSource` and
`EventKey` through. bin/subscribed_kinds.dart prints the same lines as
0.15.4.

is_logbook 0.10.0 refuses an entry on a chain no trajectory owns unless an
`extends:` line lets its kind follow the previous entry's kind. The
logbook's sender table needs these lines for the station:

    once: docking-station-set-up
    extends: <kind> docking-station-set-up event-admitted-to-mission event-not-admitted-to-mission mission-ended trajectory-closed call-settings-chosen

for each of `event-admitted-to-mission`, `event-not-admitted-to-mission`,
`mission-ended`, `trajectory-closed` and `call-settings-chosen`, and

    extends: rules-version - rules-version

A refusal the station doesn't expect stops it for good, so a line too
strict stops the station on its first decision.

## 0.15.4

On is_logbook_client ^0.9.0 and is_logbook_format ^0.2.3, for the logbook
0.8.0 window, with is_relay 0.14.2 carrying client ^0.9.0 to
is_teams_module 0.0.31. Client 0.9.0 reads the write socket's answer with
the format's `WriteAnswer`; the bytes on the wire don't change, and
`WriteRefused.why` stays, so the service's code doesn't change. A test
that built a `WriteRefused` from free text now builds the refusal the
logbook sends for a kind its sender table doesn't give the user. Every
other dependency is held at 0.15.3's versions, and
bin/subscribed_kinds.dart prints the same lines.

## 0.15.3

On is_logbook_client ^0.8.0 and is_logbook_format ^0.2.0, for the logbook
0.8.0 window: every logbook reader must be on client 0.8.0 before the
logbook can answer `tip` with an entry in no chain. is_relay 0.14.1 carries
client ^0.8.0 on the 0.14 line, so is_teams_module 0.0.31 stays as it is.
is_docking_station_api moves to ^0.18.1, the first 0.18 on
is_logbook_format ^0.2.0, and is_whatsapp_module moves from the
is_whatsapp_module-v0.0.6 git pin to ^0.0.7 on pub.dev, which changes
nothing for the service. The service never calls `tip` or switches over a
read failure, so no code changes.

Under client 0.7+ the logbook grants reads by kind, and a subscription
naming any kind not granted is refused whole. `dart run
bin/subscribed_kinds.dart --start-kind=KIND` prints the kinds each command
subscribes to, one line per command, from the same functions the commands
subscribe with (`kindsTheDockingStationReads`, `kindsAnOperatorCloseReads`,
`kindsARulesVersionWriteReads`), so a grant can be checked against the
release rather than a copied list. The compiled-in translators are now one
list, `compiledInTranslators`, which both read.

## 0.15.2

On is_logbook_client ^0.6.0, is_relay 0.14.0 and is_teams_module ^0.0.31,
the window's logbook_client line. is_logbook_client 0.6 no longer
re-exports `Kind`, `ObjectId`, `EntryId` or `TrajectoryId`, so the service
imports `ObjectId` from is_content_id ^0.2.0 and `Kind` from
is_logbook_format ^0.1.0, both now direct dependencies, and `TrajectoryId`
from is_shapes. No behaviour changes. is_logbook_format stays 0.1.0,
which is what is_logbook_client 0.6 takes.

## 0.15.1

Only something said makes a message's trajectory. An admitted verdict or
settings choice names the message it was made on, and that message used to
be mapped to the trajectory the verdict or choice went on. For a message
never admitted (an agent's card) or one whose trajectory had closed, a
later change to it then landed on whatever trajectory was open. Now such a
change is `ChangeToUnadmittedMessage`, as it is with no verdict or choice
on it. The lock is 0.15.0's, byte for byte.

## 0.15.0

On the checked_json 0.5 / is_shapes 0.7 line: is_docking_station_api
^0.18.0, is_logbook_client ^0.5.0, is_flight_rules ^0.17.0,
is_conversation_vocabulary ^0.3.3, is_teams_module ^0.0.30 and
is_whatsapp_module at its is_whatsapp_module-v0.0.6 tag. The lock holds the
call-settings window's set: is_shapes 0.7.0 (not 0.7.1) and
is_web_request_vocabulary 0.1.1.

WhatsApp's Cloud translator (0.0.6) now reads a message with a malformed
`group_id` as nothing to admit, where it became a one-to-one chat with the
sender, and an out-of-range timestamp as no time, where it threw out of
`step`.

- A person's settings choice, `PersonChoseCallSettings`, is admitted onto
  the trajectory open at its address, as a verdict is, or is
  `SettingsChoiceHasNoTrajectory` where none is open.
- An admitted choice owes a `call-settings-chosen` entry, built from the
  admission alone, which the service writes next, after the admission in
  the decisions' chain, before deciding any other event. It subscribes to
  those entries and takes them back in, so a choice whose entry never got
  in (the service stopped between the two writes) is written when it
  starts again, one already in is never written again, and two services
  racing write the same bytes.
- An unreadable `call-settings-chosen` entry stops it, as an unreadable
  decision does.
- An ended mission is over: after a `MissionEnded`, its addresses go back
  to the mission rule, which may start a new mission there with its own
  makeup. Before, the next message continued inside the ended mission with
  its old makeup. Nothing decides a `MissionEnded` yet, so no running
  logbook changes.
- `call-settings-chosen` is refused as the start entry's kind, as event,
  decision and rules-version kinds are.

Readers first: the airlock and the loop launcher must be deployed on
ds-api 0.16 or later before this service runs, since it writes
`call-settings-chosen` entries and new translated-event cases.

## 0.14.3

is_flight_rules ^0.16.0, with no code change. Its only break renames
`choiceRowFor` to `choiceUnderRules`, which the service does not call; the
rules-table and makeup parsing it does use is unchanged.

is_web_address_vocabulary re-locked from 0.1.3 to 0.1.4: `Origin.parse`
refuses a port outside 1 to 65535, and one too big for an int no longer
throws past `decodeOrigin` with the port's digits as its source.

## 0.14.2

Re-locked only, with no code change: is_sign_in_vocabulary and
is_web_address_vocabulary 0.1.2 to 0.1.3, so the rules-table batch window
locks one version of each across its programs. sign_in 0.1.3 changes only
its README. web_address 0.1.3 stops its refusals repeating a refused value,
which can be a signed address holding a token. Every other locked version
is 0.14.1's.

## 0.14.1

Re-locked only, with no code change: is_teams_module ^0.0.27 from pub.dev,
where 0.14.0 took 0.0.26 by git ref. 0.0.27's code and lock are 0.0.26's;
only its version and its publish_to differ. The airlock in the same window
(is_airlock-v0.9.0) locks 0.0.27, and the window refuses two versions of
one module.

## 0.14.0

The rules-table set: is_docking_station_api ^0.15.0, is_flight_rules
^0.15.0, is_relay 0.11.0, is_airlock_api 0.28.0, is_conversation_vocabulary
^0.3.0, teams_module 0.0.26 and whatsapp_module 0.0.5. It includes 0.13.0's
change, the mission address from is_conversation_vocabulary, since 0.13.0
was never tagged.

Breaking for deploys:
- `--flight-rules=` is gone. `--trajectory-makeup=` names the makeup file,
  `{"default": <makeup>, "byMissionAddress": {"<address>": <makeup>}}`,
  each flight_rules' `TrajectoryMakeup`, read strictly. An admission that
  starts a mission or a trajectory carries the makeup where it carried
  rules.
- The service decides nothing until the logbook holds a `rules-version`
  entry. `bin/write_rules_version.dart --rules-table=PATH` writes one, as
  the `sets-rules-for-operator` user, chained to the newest version. Write
  version 1 before the first start. An exit 75 (sent, answer lost) is
  settled with the `--resend-after=<hex|first>` it prints, which resends
  after the same version or refuses once another came after it; re-running
  without it would put the version after any written since.
- The service logs `rules version <hex> read` for each version and, once,
  that it is caught up with none and deciding nothing.

Decisions are the api's sealed admission cases. The turn rule is asked
with the service's own `WhereSaidGoes`.

## 0.12.1

Re-locked only, with no code change, so the api 0.11 window's builds agree
on every shared package: teams_module v0.0.20 (commit f55aa72, pinned by
sha), checked_json 0.4.2 and is_web_request_vocabulary 0.1.1, the versions
is_airlock-v0.8.0 locks. checked_json 0.4.0 could overflow the stack on
deeply nested JSON; this service reads only logbook entries and its own
files, so it was not exposed. Deploys in the same window and order as
0.12.0.

## 0.12.0

The 0.11 set: is_docking_station_api ^0.11.0, is_flight_rules ^0.12.0,
teams_module v0.0.19 (commit e8f7774, pinned by sha) and whatsapp_module
0.0.1 (commit 5e639e1), which bring is_relay 0.8.0 and is_airlock_api
0.26.0. is_effects is no longer in the tree.

**Deploys with every reader of admissions on api 0.11, or after them,
never before.** Every message said now carries `forTheAgent`, and every
decision `"decisionFormat": 1`; a reader on api 0.10 refuses both. The
readers are agent_loop, loop_launcher (is_loop_launcher-v0.7.1) and the
airlock. A 0.11 reader also reads every entry already written, so the
readers can go first. The Teams relay doesn't need to move: relayed
entries are unchanged.

**A message starts a turn when its module says it is for the agent.**
`EverySaidStartsATurn` is replaced by `StartsATurnWhenForTheAgent`: a
message starts a turn when it was said where every message is for the
agent, or it mentions the agent, or it replies to the agent. One that
does none of these, or whose module can't tell, is admitted and read but
starts no turn. Teams says every message is for the agent, since its app
is delivered only one-to-one messages and @mentions, so Teams behaves as
before.

**WhatsApp's events are taken beside Teams'** (source `whatsapp`). A
one-to-one chat is for the agent. A Cloud API group says not known,
because Meta's group webhooks carry no mentions, so a group's messages
are read but start no turn.

**A redelivered event leaves a translator's state as it was.** Before, a
retry of an earlier event could put back the state it had produced, so
an edit could be undone by a redelivery of the message it edited.

## 0.11.0

The 0.10 set: is_docking_station_api ^0.10.0, is_conversation_vocabulary
^0.2.0 (in place of is_conversation_shapes), checked_json ^0.4.0,
is_flight_rules ^0.11.0 and teams_module v0.0.18 (commit 7f478bf, pinned by sha because the tag is annotated), which bring is_relay
0.7.0, is_effects 0.19.0 and is_airlock_api 0.25.0. The checked_json 0.3
step is skipped (agreed with infra, 28 Nov).

**Deploys with every reader of admissions on api 0.10, or after them,
never before.** Admissions this service writes now carry a
`conversationKind` on every message said, and a Slack reply endpoint is
written `with-pinned-body-fields`. A reader on api 0.8 or 0.9 refuses both.
The readers are agent_loop, loop_launcher (is_loop_launcher-v0.7.0) and
the airlock. A 0.10 reader also reads every entry already written, so the
readers can go first.

Teams messages say their kind of conversation: one-to-one, group chat, or
not known (a channel, which a bot activity can't tell apart). Nothing acts
on the kind yet.

**The config file and the flight-rules file are now read refusing an
object that names a key twice.** Before, the last value won without a
word. A file with a repeated key now stops the service at startup, naming
the file. syd's live files and infra main's copies were checked on
28 Nov and have none.

## 0.10.0

On teams_module v0.0.16 (commit de3f348, pinned by sha because the tag is
annotated), up from v0.0.13. That brings is_relay 0.5.1, which writes with
is_logbook_client ^0.4.0, the same client this service reads with. v0.0.15
couldn't be used: its is_relay 0.5.0 locks client 0.3.0.

**Deploys together with the Teams relay on v0.0.16.** From v0.0.15 on, a
`teams-event` entry holds a projection (`"projection": 1` and only the
fields the module reads), and this service reads it strictly. An entry the
older relay wrote, a raw Teams activity, now reads as nothing to admit,
including on a replay from the start of the logbook. A relay left on
v0.0.13 against this service would have every Teams event decided
`translator-found-nothing`, with no error raised.

Also from v0.0.14: a reply footer counts the turn and the step. The api
stays on ^0.8.0 and checked_json on 0.2.x, since teams_module hasn't moved
to api 0.9 yet. The is_lint_rules plugin is loaded, with no findings.

## 0.9.0

On is_logbook_client ^0.4.0, which reads is_logbook 0.5.0's entry lines,
now with a trajectory word on each. 0.8.0's client 0.3.0 refuses every
entry from a 0.5.0 logbook, and this one reads only 0.5.0's, so it deploys
together with the logbook's move to 0.5.0.

Also off is_reply_vocabulary, onto its new name
is_conversation_reply_vocabulary: is_docking_station_api ^0.8.0, which no
longer re-exports the reply types, is_flight_rules ^0.9.0 with is_effects
0.17.0, and teams_module v0.0.13.

## 0.8.0

The ReplyEndpoint window's build, on the set frozen at 25 Nov 16:51 AEDT
so all five builds in it lock the same versions: is_docking_station_api
^0.7.0 with is_reply_vocabulary 0.2.0 (JSON unchanged), is_flight_rules
^0.7.0 (JSON unchanged apart from refusing a badly formed tool name) with
is_effects 0.15.0, and teams_module v0.0.11. Goes live under the same
condition as 0.6.0, which never deployed; 0.7.0 was never released.

## 0.6.0

On is_docking_station_api ^0.5.0 and teams_module v0.0.9, for the
ReplyEndpoint window. A start entry's reply endpoint is the sealed
`ReplyEndpoint` (`{"case": "under-web-address", ...}`), which 0.5.x's
readers can't read and 0.5.x wrote in a form this can't read, so it goes
live only while the logbook holds no start entries, alongside the airlock,
agent_loop and loop_launcher releases that read the same form.

## 0.5.1

- On teams_module v0.0.8, the commit the flight_rules 0.6.0 window deploys,
  so every build in it locks one teams_module.

## 0.5.0

On is_flight_rules ^0.6.0, and is_effects 0.14.3 through it. The rules
config must be in 0.6.0's shape: each mission's rules carry `givenTools`
(an empty list is valid), and a query option is
`{"name", "presence", "wordsFrom"}` under `queryOptions`. The service reads
the config with `FlightRules.fromJson` and refuses to start on a file it
can't read, and 0.6.0 reads no 0.5.0 rules, so it starts only where no
trajectory was started under 0.5.0 rules.

## 0.4.1

- On teams_module v0.0.7, the commit the fresh-logbook window deploys, so
  every build in it locks one teams_module. Its translator reads events as
  v0.0.5's did: the "Close trajectory" message action it drops already
  admitted nothing.

## 0.4.0

Starts only on a fresh logbook: its entries are is_docking_station_api
0.4.0's and its rules are is_flight_rules 0.5.0's, neither of which reads
the earlier versions'.

- On is_docking_station_api ^0.4.0: a module gives a translator
  (`TranslatesRelayedEvents`), and `runDockingStation` takes `translators:`
  where it took `readings:`. The decisions it writes carry
  `translatedEvent`, and `no-translator-for-source` and
  `translator-found-nothing`.
- It subscribes to the events of its translators' sources alone, each the
  entries of `<source>-event`, so only the relay the sender table lets
  write that kind can give it an event. An event from a source it has no
  translator for is never received, so never decided. A translator added
  later is given its source's events from the start entry on. A body that
  names its own source is `no-translator-for-source`.
- An admission that starts a mission or a trajectory writes its translated
  event's reply endpoint beside its rules, as the contract's
  `EventAdmittedToMission` does.
- On is_flight_rules ^0.5.0: the rules config must be in its shape, since
  the service reads each mission's rules with `FlightRules.fromJson` and
  refuses to start on a file it can't read.
- On the teams_module whose `TeamsEventTranslator` implements the new
  interface, and on is_effects ^0.14.0 through it. The dependency override
  for teams_module's vocabulary is gone.

## 0.3.0

- `bin/close_trajectory.dart`: an operator closes one trajectory from
  outside its conversation, as a `TrajectoryClosedByOperator` on the docking
  station's own chain. It takes the mission from the docking station's
  decisions, refuses a trajectory that isn't open, and reads the chain again
  when the running docking station decided first. Exits 0 closed, 1 not
  open, 64 bad arguments, 65 not sent, 75 may or may not be in.
- The docking station takes an operator's close back like any decision: it
  forgets the trajectory, so the next message at its address starts a new
  one in the same mission.
- On is_admission_vocabulary ^0.3.0 and is_logbook_client ^0.3.0. teams_module
  stays pinned at v0.0.2 under a dependency override, since it declares
  ^0.1.0 but builds against 0.3.0 unchanged.
- Must be deployed before any operator's close is written: 0.2.0 reads one
  as a decision it can't read, and exits 65.

## 0.2.0

- The engine lives here: `decide`, `DecidedSoFar`, the rules and
  `runDockingStation` moved in from is_docking_station, which is retired.
- The rule for whether an address starts a mission is
  `DecidesWhichAddressStartsAMission`, formerly `JourneyRule`.
- Takes the readings and decisions from is_admission_vocabulary 0.1.0 on
  pub.dev, like every other reader, with no path override. Pins teams_module
  v0.0.2, which imports the same.
- The logbook is called the logbook throughout: `RecordNoRestartChanges` is
  `LogbookNoRestartChanges`, and the stop message says "the logbook's
  subscription ended". The start entry's writer is infra's `logbook-setup`.
- No change to what it decides or writes.

## 0.1.0

- The first versioned release of the docking station service.
- Flight rules are chosen by mission address: `--flight-rules` reads
  `{"default", "byMissionAddress"}`, each an is_flight_rules 0.3.0
  `FlightRules` with a required starting model.
- On is_docking_station 0.3.0. Pins teams_module v0.0.1, where every reading
  names the bot it was sent to (`addressedTo`) and a "Close trajectory"
  action on any message closes the trajectory at its address.
- A test builds the program with every module it pins.
