# Where an agent may answer, and who is in a conversation

An agent answers only where its owner can see, and anywhere else gives one line saying so (Nick,
28 Nov). Membership is checked as it is now, not as it was when the conversation began. This says
what the docking station needs to know to hold that rule, where it learns it, and what is left to
decide.

Status: proposal, nothing built. Not tempered. Section 6 is for Nick. Moves the trust boundary.

It also replaces the plan to give the station a memory for the relays, which keep none (Nick,
16 Dec). Section 1 says why most of that memory isn't needed.

## 1. What the relays' lost memory was for

A relay translates each delivery from that delivery alone. Four things needed more than that:

| What | Today, from the r5 translators | Still needed? |
|---|---|---|
| Who wrote a quoted message | Teams names a quoted bot, not a quoted person. WhatsApp's Cloud route gives only the quoted message's id | No. A quote names the message by the id it was admitted under. When that message is on the trajectory, the agent's history already holds its author. When it isn't, the author stays unknown, as now |
| Whether a Slack reaction is on the agent's own post | A reaction is nothing to admit | No. A verdict is a press on an approval card, which carries its card's id and secret |
| Which person joined, on Teams | Teams names a joiner only by channel id, so a join of people is nothing to admit | Yes, for section 2 |
| Who is in the conversation at all | Nothing records it | Yes, for section 2 |

So the station needs no store of messages and no fold for quotes. It needs members.

## 2. The rule

For each message that would be admitted, by the kind of conversation its relay names:

| Conversation | The agent may answer when |
|---|---|
| One to one | the sender is the owner |
| Public channel | the config says the owner is a full member of the workspace. Otherwise as the row below |
| Any other kind, not known included | the owner is a member of the conversation, or of the channel a thread sits in |

A full member of a Slack workspace can open any public channel without joining it; a guest can't
([What is a channel?](https://slack.com/help/articles/360017938993-What-is-a-channel)). Reading
whether someone is a guest is another call with its own scope, so the config says it instead.

**Not safe yet: channels shared with another company.** Such a channel can be public on one side and
private on the other ([Slack Connect](https://docs.slack.dev/apis/slack-connect)). The relay takes the
kind from the message's `channel_type`, and slack_connector found nothing saying whose side that
describes when an outsider wrote the message. Until that is measured, a public channel needs the
members list too.

Each message is judged by its own kind, so a public channel made private needs a list from its next
message on.

Anything the station can't tell is a no. A Teams channel is "not known", because a bot's activity
doesn't say whether the channel is standard or private, so a Teams channel always needs the members
list.

## 3. Where the station learns who is a member

Two facts, folded in logbook order for each containing address:

- **The whole list:** `MembersOfAddress`, new. A list replaces everything known about that address
  before it.
- **It changed:** someone joined or left, translated from what the platform sends. A bot's join is
  `ActorsJoinedAddress` today; a person joining or leaving reaches the station from no relay yet.

The list is a call out to the platform, so no relay makes it. The bot's own join starts a trajectory
with no agent loop, the same kind section 4 uses. Its small sender proposes "list this conversation's
members", the flight director allows it, a driver makes the call, and the trajectory closes after the
outcome. Two conditions (flight_director): the proposal names no address, since the flight director
takes the conversation from the trajectory's own start; and it is an action with a rules row of its
own, never an ordinary fetch, so no agent can use that row to list other conversations.

**A list goes out of date.** Platforms drop webhooks, and one missed "left" would leave the agent
answering where its owner no longer is. So a list has an age limit. Past it the members are unknown,
the answer is no, and a new list is asked for.

**Reading the outcome widens what the station reads.** The logbook grants reads by kind, so a station
that may read this outcome may read every action's outcome in the agency, tool results included.
Whether there is a narrower way is asked of is_logbook.

**The list is personal data,** and stays in the logbook for its lifetime. The outcome keeps ids only,
no names.

**A join or a leave only expires the list.** Teams' documented example of a leave names the person by
channel id alone, while the owner is known by Entra id. So the station doesn't work out who left: any
join or leave makes the list unknown, and a new one is asked for. That needs no store of which
channel id is which person, on any platform.

**Only a whole list counts.** Platforms send a long list in pages, so `MembersOfAddress` is written
only from a complete set of pages.

**Not every leave is announced.** Slack documents leaves for public and private channels, not for group
DMs ([member_left_channel](https://docs.slack.dev/reference/events/member_left_channel)). There the
age limit is the only protection.

**How much is kept.** Members are kept only for the addresses of open missions and dropped when the
mission ends, so the state is bounded by what is open. An address with no list has no known members,
so the answer there is no.

## 4. What the station records

A message refused by this rule is decided, like any other, as not admitted, with a reason of its
own: the owner can't see this conversation. The message's text goes on no trajectory, and no agent
loop starts.

The refusal line is a post, so the flight director has to allow it, and today every post belongs to
a trajectory. A refused message has none. **This is the hardest part of the design**, because the
logbook refuses an Allow on an entry no trajectory owns. Two ways:

- **(a) A trajectory with no agent loop.** The refusal starts a trajectory that only a small sender
  may write on. It proposes one fixed line and the trajectory closes. Nothing changes in the
  logbook, but the deck chief must learn to start one without a loop.
- **(b) A new kind of allow** for a post tied to a decision rather than a trajectory. It changes what
  the logbook will accept from the flight director, which is a wider change to trusted code.

(a) looks better: it adds no way to post outside a trajectory. deck_chief can do it with a small
change, and flight_director prefers it too (28 Dec, both from reading their code). is_logbook hasn't
answered yet.

**What (a) costs: a slot.** Every trajectory holds a loop user and a suit while it is open, and each
agency has 16 of each on enspyr-syd. Anyone who can message the agent where its owner can't see
could start refusals in many conversations at once, take every slot, and make the owner's own work
wait. Posting once per conversation doesn't help, since the number of conversations isn't bounded.
So one loop user and one suit are kept for refusals, and refusals run one at a time (deck_chief's
proposal). Real work then has 15 slots, and a flood delays only refusal lines.

**While it is open.** An address has at most one open trajectory, so a message that arrives meanwhile
is refused by the rule and never put on it.

**What frees the slot.** The station closes the trajectory when the post's outcome is in, or when the
flight director denies it, and never before, since the logbook refuses a send on a closed trajectory. If neither ever comes, something must still close it, or one stuck refusal
blocks every later one. The station has no timer today, so what that is isn't settled.

The start is a case of its own in the station's entries, so that no program can start an agent loop
on a refused message.

**The same sender could serve one more case.** A trajectory whose makeup can't be read is refused
(https://github.com/intersyntactic/deck_chief/pull/83), and today the person who wrote hears
nothing. The sender needs no makeup, so it could post a line there too.

Either way the line's text comes from the rules table, like the hop count's question. The small
sender never supplies it: it proposes an action that only names which fixed line, from a closed set,
and the flight director fills in the words. The row for it can't ask for an approval, since the
approval card would be posted in the very conversation the owner can't see.

## 5. What each repo would do

| Repo | Work |
|---|---|
| relayed_event_vocabulary | the members list's shape, and a fact that an address's members changed |
| slack_connector | translate joins and leaves, and subscribe the app to both events; the members call. It needs `channels:read` for public channels, `groups:read` for private ones and `mpim:read` for group DMs ([conversations.members](https://docs.slack.dev/reference/methods/conversations.members)), none of which the app has. They cover basic information about conversations, not their messages |
| teams_connector | translate joins and leaves of people; the members call. Private and shared channels need a new app permission, `ChannelMember.Read.Group`, and consent in each team |
| WhatsApp connectors | say whether a group's members can be listed. If not, the agent answers in no group |
| action_vocabulary, flight_rules, flight_director | two small actions, the members call and the fixed line, each with a rules row of its own |
| docking_station | the owner's ids in config, the fold, the rule, the new reason |
| deck_chief, infra | the refusal's sender as a unit of its own, with a loop user and a suit kept for it, by section 4 |

The members list also serves @mentions: who may be mentioned in a channel is who has been seen
there. The names stay a separate question.

## 6. For Nick

1. **Does this apply to every agent, or is it a setting?** An agency with several people may want an
   agent that answers whoever is in the channel. *Proposed:* a setting per agency, off when no owner
   is configured. Today's explicit list of addresses stays in force either way.
2. **When the owner leaves a conversation whose trajectory is open.** *Proposed:* the next message is
   refused by the rule, and the trajectory is closed. Otherwise the agent works on where its owner
   can't see.
3. **A message that arrives before the members list does.** *Proposed:* refuse it. The station decides
   messages in order, so waiting would hold up every other conversation.
4. **How often the refusal line is posted.** *Proposed:* once per conversation until its members
   change. Answering every message would be noise, and two agents could answer each other's refusals
   forever.
5. **New permissions:** listing members needs new scopes on the Slack app and a new permission on the
   Teams app. Both widen what those apps can read. *Proposed:* accept, for agencies that turn the
   setting on.
6. **How the refusal gets posted:** (a) or (b) in section 4. *Proposed:* (a), with one slot of each
   agency's 16 kept for refusals, once flight_director and is_logbook have checked it.
7. **Should a person be told when their conversation couldn't start** because its makeup can't be
   read? *Proposed:* yes, by the same sender.
8. **How old may a members list get?** Shorter means fewer answers where the owner has left, and more
   calls to the platform. *Proposed:* one hour. That is a judgement, not a measurement.
9. **May teams_connector measure this on the test bot, ENSCAM?** It would list members in a group chat,
   an ordinary channel and a private channel, then remove someone from each and see what arrives.
   *Proposed:* yes, before anything is built.
10. **May the station read every action's outcome,** if the logbook has no narrower way (section 3)?
   *Proposed:* no answer yet; wait for is_logbook's.

## 7. Not checked

- **Slack, shared channels.** Whose side `channel_type` describes (section 2). slack_connector checked
  the other Slack facts against Slack's documentation on 28 Dec; none was tried live.
- **Teams, private channels.** teams_connector read Microsoft's documentation on 28 Dec: the bot can
  list a chat's or a channel's members with the token it already posts with
  ([get Teams context](https://learn.microsoft.com/en-us/microsoftteams/platform/bots/how-to/get-teams-context)),
  and Microsoft warns that team membership must not be taken as membership of a private or shared
  channel ([shared and private channels](https://learn.microsoft.com/en-us/microsoftteams/platform/build-apps-for-shared-private-channels)).
  Not found: what the call returns for a private channel without the new permission. If that is the
  whole team's list, the rule would say an owner can see a channel they can't. It has to be measured
  before anything is built.
- **Teams, member ids.** A listed member's Entra id is marked optional. A member without one counts as
  unknown.
- WhatsApp: whether a group's members can be listed.
