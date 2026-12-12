# Hops left between agents

Two agents that answer each other would loop forever. Nick's ruling (8 Dec): every
agent-to-agent message carries a count of hops left, starting at 10; each hop takes one off;
at zero the reply is refused; whenever a person speaks the count is full again. It ships with
agent messaging. This is how the docking station, the airlock and agent_loop carry it.

Status: drafted by docking-station; agent_loop's and the airlock's claims checked against their source by agent-loop-4c and airlock-39. §5's questions decided by Nick; §7 is a first answer, open. Not yet tempered.

## 1. One rule, read by two programs

A trajectory's count is **the last count recorded on it before the entry being decided, in
logbook order**. Two programs record counts:

- the docking station, on each message it admits (its **stamp**, `hopsLeft`, in the admission
  entry's body);
- the airlock, on each reply it grants: **the latest count minus one**. At zero it refuses the
  reply.

A person's message is stamped 10, so it resets the count by being the latest. The airlock and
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
| From a bot, and its id matches a message one of our trajectories posted | that trajectory's latest count, as of the posted entry |
| From a bot we can't place, on a trajectory already open | this trajectory's latest count |
| From a bot we can't place, opening a trajectory | 1 |

A bot never raises a count. Only a person gives 10.

**Placing a bot's message.** When our agent's reply comes back through the platform (agent A
posts in Slack, the relay brings it back, the station admits it to agent B's trajectory), the
logbook already holds what A's trajectory posted: a `PostedMessage` with the id the platform gave
it (a Slack `ts`, a `wamid`, a Bot Connector id). The station matches the echoed event's id to
that record and takes the count of the trajectory that posted it. The airlock's posted record is
per trajectory: it names the reply endpoint and the platform's id, not the inbound message being
answered (airlock `trajectory.dart:341,354`; grants keyed per trajectory, `decide_reach.dart:75,206`).
That is enough: no per-message link and no new field.

From the posted entry to its trajectory is one step: the posted entry's `previous` is the
airlock's decision on the action (airlock `airlock.dart:120,132-136`), whose body names the
trajectory (`'trajectory'`, is_airlock_api `decision_entry.dart:47`, unchanged through 0.36.0).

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
The airlock is what refuses at zero, so this is worked out with the airlock. Open:

- Who is asked, and on which platform: the people in the conversation where the loop is, or an
  operator somewhere else.
- Whether the question costs a hop. The proposal is that it doesn't: it is the airlock's own post,
  not a reply an agent proposed, so no grant counts it.
- Whether an agent can tell its question was asked, or only sees its reply refused.
