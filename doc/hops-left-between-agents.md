# Hops left between agents

Two agents that answer each other would loop forever. Nick's ruling (8 Dec): every
agent-to-agent message carries a count of hops left, starting at 10; each hop takes one off;
at zero the reply is refused; whenever a person speaks the count is full again. It ships with
agent messaging. This is how the docking station, the airlock and agent_loop carry it.

Status: drafted by docking-station; agent_loop's and the airlock's claims checked against their source by agent-loop-4c and airlock-39. Not yet tempered.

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

## 5. For Nick

1. **A bot we can't place inherits the latest count rather than getting 0.** Stamping 0 would mean
   our agents can never answer a foreign bot (a CI bot's "build failed", a GitHub relay), which is
   a product rule nobody has made. With inheriting, the loop still ends.
2. **A CI bot gets one answer per trajectory until a person speaks.** That follows from the 1 that
   an unplaced bot message opening a trajectory gets.
3. **A reply to a person carries 9, not 10.** Minus one every time, so one message from a person
   allows exactly 10 granted replies.
