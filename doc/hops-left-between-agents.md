# Hops left between agents

Two agents that answer each other would loop forever. Nick's ruling (8 Dec): every
agent-to-agent message carries a count of hops left, starting at 10; each hop takes one off;
at zero the reply is refused; whenever a person speaks the count is full again. It ships with
agent messaging. This is how the docking station, the flight director and agent_loop carry it.

Status: drafted by docking-station; agent_loop's claims checked against its source by agent-loop-4c. The flight director's were checked by airlock-39 against its source before the rename, and need checking against flight_director again. §5's questions, §7's writer and §8's setting decided by Nick; §7 is a first answer to when a person is asked.
Not yet tempered.

## 1. One rule, read by two programs

A trajectory's count is **the last count recorded on it before the entry being decided, in
logbook order**. Two programs record counts:

- the docking station, on each message it admits (its **stamp**, `hopsLeft`, in the admission
  entry's body);
- the flight director, on each reply it grants: **the latest count minus one**. At zero it refuses the
  reply.

A person's message is stamped 10, so it resets the count by being the latest. The flight director and
the station read the same rule from the same log, so a replay gives the same counts.

"Before the entry" is by position, not by when a program happens to read. Two programs reading
"whatever is latest now" could each see a different latest.

agent_loop carries nothing. The count is the brake on the loop, and a program that reports its
own count can let off its own brake. For the same reason the loop doesn't name the message it is
answering: it could name an old message from a person and get back to 10.

## 2. What the station stamps

The station must tell a person from a bot. It can't today: a module's translated event says
whether a message is *for* the agent, not who wrote it. Each module marks the speaker from the
platform's own flag (Slack's `bot_id`, Teams' `from.role`, and so on). That changes every
module's translator.

| The message | Its stamp |
|---|---|
| From a person, as its module marks it | 10 |
| Not known, on an address the config declares people-only (§8) | 10 |
| From a bot, and its id matches a message one of our trajectories posted | that trajectory's latest count, as of the posted entry |
| From a bot we can't place, on a trajectory already open | this trajectory's latest count |
| From a bot we can't place, opening a trajectory | 1 |

A bot never raises a count. Only a person gives 10.

**Placing a bot's message.** When our agent's reply comes back through the platform (agent A
posts in Slack, the relay brings it back, the station admits it to agent B's trajectory), the
logbook already holds what A's trajectory posted: a `PostedMessage` with the id the platform gave
it (a Slack `ts`, a `wamid`, a Bot Connector id). The station matches the echoed event's id to
that record and takes the count of the trajectory that posted it. The posted record is per
trajectory: it names the reply endpoint and the platform's id, not the inbound message being
answered, and grants are keyed per trajectory. That is enough: no per-message link and no new field.

From the posted entry to its trajectory: the flight director's decision on the action
(`flight-director-decision-on-action`) names the trajectory, and a reply driver posts and writes
the outcome, so the chain is decision, then the driver's take, then the outcome. The station walks
back through `previous` until it reaches the decision, rather than one fixed step.

**The echo can arrive before the posted record.** The platform's webhook can beat the API
response into the logbook. The station waits for the posted record, up to a bound, before
deciding the event. Past the bound, the message is one we can't place.

**One grant, several messages.** A reply the platform splits into several messages is one grant
whose outcome is a list of `PostedMessage`s. Each echo maps to the same posted entry, and so to
the same count.

## 3. What a hop is

A hop is **a grant**, not a platform message and not a tool call. A turn is a message the
station's turn rule marks for the agent to answer; a message admitted as context only starts no
turn and costs nothing. agent_loop proposes at most one reply per turn: the final answer (a
cut-off answer included, with its note), or a failure notice, or the "model calls spent" notice.
A model reply that calls a tool is said to no one, and a summary call that compacts the history
proposes no reply. So one turn costs at most one hop however many tools it calls and however many
platform messages its reply becomes. A refused grant posts nothing and records no count.

## 4. How it ends

- Two of our agents in one trajectory: 10, 9, 8 and so on to 0, then refused.
- Across two trajectories (A's echo lands in B's trajectory and B's lands in A's): placing the echo
  carries the posting trajectory's count across, so the loop ends after 10 hops in all. If an echo
  can't be placed, each trajectory counts down on its own, so the loop still ends, after at most
  about 10 hops in each.
- A third-party bot that repeats whatever is said: our reply carries 9, its repeat inherits 9, our
  next reply carries 8, and so on to 0.

## 5. Decided (Nick, 12 Dec)

1. **Accepted: a bot we can't place inherits the latest count rather than getting 0.** Stamping 0
   would mean our agents can never answer a foreign bot (a CI bot's "build failed", a GitHub
   relay), which is a product rule nobody has made. With inheriting, the loop still ends.
2. **Held at 1 for now: an unplaced bot message opening a trajectory gets one answer.** So a CI
   bot gets one answer per trajectory until a person speaks. This is expected to move: answering
   CI failures is a use Nick wants. The likely route is a starting count per bot, set in the
   station's config, rather than a higher default for every bot we can't place. It stays at 1
   until §6 (an agent can choose not to answer) and §7 (a person is asked at zero) exist.
3. **Accepted: a reply to a person carries 9, not 10.** Minus one every time, so one message from
   a person allows exactly 10 granted replies.

What 1 means in Slack: one answer per failure, and only for a post that is for the agent.

- Slack gives each top-level post its own thread address, `slack:<channel>/<ts>`, inside the
  channel (slack_module's `_SlackPlace.of`; is_slack_relay's `thread_ts` falls back to the post's
  own `ts`). The station looks up a trajectory by that address, so each "build failed" post opens
  its own trajectory, with its own count of 1.
- A message opens a trajectory only when it starts a turn (`decide.dart`, `SaidStartsTrajectory`),
  and under the current turn rule that means it mentions our agent, replies to it, or is in a
  conversation where every message is for the agent. A CI post that does none of these opens
  nothing and gets no answer at all, whatever its count.
- A Slack post with a `bot_id` and no named recipient is dropped by the translator, since it could
  be our own bot's.

So the per-bot starting count only matters once a CI bot's posts start turns: a CI bot that
mentions our agent each time, or a per-conversation setting that every message in a CI channel is
for the agent.

## 6. The count is a fuse, not the main control

What should stop two agents answering each other is the agents' own judgment: an agent that has
nothing to add doesn't answer. Today it can't do that, since agent_loop posts at the end of every
turn. agent_loop will let an agent end a turn without posting
(https://github.com/intersyntactic/agent_loop/issues/118), and a turn that posts nothing costs no
hop (§3). The count is what stops a loop the agents' judgment didn't stop.

## 7. At zero, a person is asked

When a trajectory's count runs out, the reply is refused as now, and a person is asked whether to
go on ("we've gone 10 rounds on this; should we keep going?"). Their answer is a person's message,
so it fills the count to 10 as any person's message does. Nothing new is needed for the refill.

This is a first answer: when to involve a person is still an open question for Nick in general.

**The shape (with airlock-39 and logbook-3a).** The flight director never posts on its own account: every
post is a granted reply someone proposed, posted by a reply driver, never by the flight director.
So the question is a request, of a kind of its own, `ask-whether-to-go-on`, that the flight director
grants:

1. At zero, the flight director denies the agent's reply with its own denial reason, `HopsSpent`.
2. A request to ask is written on the trajectory. It carries nothing, not even the round count.
3. The flight director grants it under rules of its own, and those rules are what make it safe:
   - **No text in the request.** The wording is a template in flight_rules' rules table: plain
     text with one placeholder, `{rounds}`, which the flight director fills from its own record of the
     stamp the count started from (10 after a person, 1 for a bot that opened the trajectory),
     never from the request. No platform markup, since it goes through the same
     per-platform reply writers as an agent's reply. Changing the wording is a new rules version,
     so the logbook records exactly what text was allowed out.
   - **Only the conversation the loop is in.** The reply endpoint is the flight director's own record of
     the trajectory's admission. The request never supplies one.
   - **Only at zero, once.** A request is granted only when the flight director's own record shows a
     `HopsSpent` denial on this trajectory with no granted request and no person's stamp since. So
     it can't buy a post while hops are left, or a second one at the same zero. All of that is
     state the flight director wrote or the station stamped; none of it comes from the request.
   - **Not a hop.** The question is not counted and not refused at zero.
   - **It can't restart the loop.** Its echo comes back as a bot message placed by its decision,
     so it inherits the trajectory's latest count, 0. Only a person's answer refills it.

With those rules, the most any writer of the request can get out is one fixed sentence per zero,
into the conversation the trajectory already answers. Who writes the request then matters little,
and that decides the choice below.

**Who writes the request: the station, (a) below (Nick, 12 Dec).** The logbook keeps nothing of who wrote an entry, only its
kind, and only the trajectory's loop user may write on the trajectory (`not-owner` otherwise). A
flight director's Allow must name an entry inside a trajectory (`parent-unowned` otherwise), so the request
can't sit on the station's own chain either (logbook-3a, is_logbook 0.12.0's `_ownership`,
`_refuseDecision`).

- **(a) The station writes it.** It reads the `HopsSpent` denial and writes the request as an
  attaching root on the trajectory. This needs a new logbook rule, a sender-table line such as
  `attaches-as: ask-whether-to-go-on <station uid>`, letting a second user write into a
  trajectory: a trust-boundary change in the logbook. It is also a new act for the station, which
  today writes decisions and never a request to post.
- **(b) The agent's loop writes it.** agent_loop reads the `HopsSpent` denial of its own reply and
  writes the request on its own trajectory, as it writes every proposal. No logbook change and no
  station change. Here the writer is the party the count binds, so an agent out of hops can ask
  for itself. That is the intended outcome, not a way around the brake: what the count stops is
  text an agent wrote going out, and the request carries none. All an agent can get is the fixed
  question, at zero, once, with no refill, (§1's reason for the loop carrying nothing still holds).
  Under (a) the kind would also prove the station asked, which (b) gives up; nothing in rule 3
  relies on it. The request sits on the trajectory's own chain, so the flight director takes the
  trajectory from the logbook as for any proposal, with no trajectory read from a body. If
  agent_loop never asks, nobody is asked and the trajectory stays stopped: the safe failure.

  Its cost (agent-loop-4c, agent_loop at 3bb74d3): the loop reads a refused reply only as an
  outcome whose reason is words. The flight director's decision already carries a typed reason (the sealed
  `DenialReason`, is_flight_rules 0.32.0 `rulings.dart:107`), so the loop needs a `reads:` grant for
  `flight-director-decision-on-action`, and a new kind it writes, with restart handling for an ask owed
  across a crash. And its liveness: whether a person is asked depends on the braked program working. A crashed,
  wedged or buggy loop is when a person is most wanted, and exactly when (b) stays silent. (b) is
  safe, but it isn't live.

The flight director's part is the same in both: `HopsSpent`, and the grant rules in 3. Either way,
`HopsSpent` is a case of is_flight_rules' sealed `DenialReason`, which whoever writes the
request reads from the flight director's decision. The station under (a) also needs a `reads:` grant for
the flight director's decisions, and its own restart handling for an ask owed across a crash, as it already has for an
owed `call-settings-chosen`.

Ruled out: the flight director writing the request itself. That is the flight director approving its own
proposal, so every check would rest on its own word with no second writer, and the flight director
writes only decisions.

(a) was chosen for liveness: a person is asked even when the agent's loop is the thing that is
broken. airlock-39, agent-loop-4c and docking-station all leaned (a).

What it takes, each in its own repo:

- **is_flight_rules:** `HopsSpent({spentAt})`, a case of `DenialReason` (in 0.32.0). `spentAt`
  is the entry where the count reached zero: the first entry recording 0 since the count was last
  above 0. Later stamps that inherit 0, such as the question's own echo, don't move it.
- **is_logbook:** the `attaches-as` sender-table line, letting the station's user write
  `ask-whether-to-go-on` as an attaching root on a trajectory, with the trajectory's open, closed
  and mission checks. A trust-boundary change.
- **The flight director:** the count, the `HopsSpent` denial, and the grant rules in 3.
- **flight_rules:** the question's template, with `{rounds}`. With no template in the rules
  table, the flight director denies the ask, so nobody is asked until an operator writes one.
- **The station:** a `reads:` grant for `flight-director-decision-on-action`. For the first `HopsSpent`
  denial in logbook order with a given `spentAt`, it writes the request as an attaching root
  whose parent is that denial, and whose body is that parent line and nothing else. The bytes are
  the same every time, so after a crash the station writes it again and the logbook answers
  `AlreadyRecorded`: nothing owed has to be remembered. A later denial against the same zero gets
  no request. A new zero means a new denial, so a new request.

One question per zero is checked twice: the station writes one request per `spentAt`, and the
flight director grants a request only if no Allow already names a request for the same `spentAt`.

**Who is asked:** the people in the conversation where the loop is, since that is the only reply
endpoint the flight director holds. An operator elsewhere would need a new endpoint and a grant for it.
When no person is in the conversation (two agents looping in an empty channel), nobody reads the
question and the trajectory stays stopped. That is the safe failure.

**What the agent sees:** the denial of its reply, with `HopsSpent` saying why. Under (b) it also
sees its own request and the question's outcome on its trajectory.

## 8. A module that can't tell a person from a bot (decided: Nick, 12 Dec)

Only a person's message refills the count, and the station stamps `notKnown` like a bot. Some
modules can never say: WhatsApp writes `notKnown` for every message, since neither Meta's Cloud
webhook nor a linked-device sender carries a bot flag (whatsapp_module
https://github.com/intersyntactic/whatsapp_module/pull/45). Teams can tell: on syd's logbook every
message from a person (18 of 18, 7 to 11 Dec) came from a `29:` id with an Azure AD object id, so
teams_module marks that a person, a `28:` id a bot, and anything else `notKnown`. No group chat
has been seen yet. There, a trajectory spends its hops, the person is asked, and their answer is `notKnown`
too: no refill, and the trajectory is stopped for good.

Ruled out: letting any answer to the question refill. A bot that repeats what it sees answers the
question too, so the count refills to 10, is spent, and the question is asked again: a loop of 10
replies and a question, forever. Letting only a `notKnown` answer refill fails the same way in a
WhatsApp group, where a repeating bot is `notKnown` too.

**Adopted: a per-conversation setting.** Where the platform can't tell, the station's config
declares an address's speakers to be people, beside `addressesLetIn`, and there the station stamps
`notKnown` like a person, 10. It is explicit, and an operator owns it: a wrong declaration on a
conversation with a repeating bot gives the loop back, on that conversation only.

```json
"addressesLetIn": ["whatsapp-business:chat:<business number id>:<user id>"],
"addressesWhoseSpeakersArePeople": ["whatsapp-business:chat:<business number id>:<user id>"]
```

- It changes only `notKnown`. A message its module marks as a bot is stamped as a bot on a listed
  address too, so a platform that can tell keeps the last word.
- It is matched on the admitted event's address, exactly as `addressesLetIn` is. WhatsApp's two
  routes write different address forms (the Cloud route `whatsapp-business:chat:…` and
  `whatsapp-business:group:…` from whatsapp_business_connector, the linked route `whatsapp-linked:…`
  from whatsapp_connector), so whoever fills it in for a deployment takes the exact addresses from
  the connector, never types them from memory.
- An address listed here but not in `addressesLetIn` does nothing, since its messages are never
  admitted. The station refuses such a config at start rather than leave a line that looks like it
  works.
- With no entry, a `notKnown` speaker never refills: the safe failure.

Ruled out, with the reason:

- **Only the trajectory's opener refills.** An answer refills the count only when its author said
  something in the trajectory before any agent did. A repeating bot only ever speaks after an
  agent, so it never qualifies. Nothing to configure, and nothing new in the API, since the
  station has `node.author`. Others in the conversation can't refill it. It fails where it is
  needed most: on WhatsApp the opener is `notKnown` like everyone else, so a bot that speaks first
  (another agent's number in a group, an auto-responder, a scheduled post) qualifies, and its
  answer refills the count and gives the loop back. Only an opener marked `saidByABot` is excluded,
  and WhatsApp marks none.

So on a module that can't tell, only the per-conversation setting holds: a person who knows the
conversation is what tells the station its speakers are people. Nothing changes in any module:
is_whatsapp_module 0.6.0 writes `notKnown` on both routes, and the setting lives in the station.
