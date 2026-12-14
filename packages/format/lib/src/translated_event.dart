/// The translation contract: what a module gives the docking station, and all
/// it gives.
///
/// A module takes part only by describing. The docking station hands its
/// [TranslatesRelayedEvents] every event from the module's relay, in the
/// logbook's order, and for each the translator says what it is in the
/// docking station's terms: a [TranslatedEvent]. The docking station never
/// reads a module's bytes itself, and the module never learns which
/// trajectory anything went to.
library;

import 'package:is_annotation_shapes/is_annotation_shapes.dart'
    show VerdictOnShownMessage;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        ReplyEndpoint,
        SourceMessageId,
        UserSaid,
        WhatChanged;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndSignIn;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey, RelayedEvent, RelayedEventSource;
import 'package:is_shapes/is_shapes.dart' show ActorId, TrajectoryId;

import 'call_settings_chosen.dart' show HowCallSettingsWereChosen;
import 'whether_for_the_agent.dart';
import 'whether_said_by_a_person.dart';

/// A module's translator of its relay's events into the docking station's
/// terms: one [StepTaken] per event, carrying state from one event to the
/// next. The docking station starts from [start] and calls [step] with each
/// event from [source], in the logbook's order, keeping only the state an
/// [EventTranslated] returns.
///
/// [S] is the module's own, and the docking station never looks inside it. It
/// is there for what a translation needs from earlier events: a quote's
/// author, the message an edit or delete is of, who an earlier join brought
/// in. On every start the docking station steps again from the logbook's
/// beginning, already-admitted events included, so [step] must give the
/// same answer for the same events in the same order, and must not change
/// the state it is given.
///
/// An event translated to an address and key already translated, as a
/// redelivery is, is still translated, but the docking station discards the
/// state [step] returns for it and keeps the state before. So a redelivery
/// never steps the state back past what came between it and the first.
abstract interface class TranslatesRelayedEvents<S> {
  /// The [RelayedEvent.source] whose events this translates.
  RelayedEventSource get source;

  /// The state before any event.
  S get start;

  /// [event] translated, after every earlier one from [source] has been. A
  /// pure function of [state] and [event]: a throw is a bug in the
  /// translator, never how it says it can't read an event.
  StepTaken<S> step(S state, RelayedEvent event);
}

/// What [TranslatesRelayedEvents.step] made of one event: translated
/// ([EventTranslated]), a body this translator will never read
/// ([EventUnreadable]), or one only a newer translator can read
/// ([TranslatorBehindRelay]).
sealed class StepTaken<S> {
  const StepTaken();
}

/// The event translated, and the state after it.
final class EventTranslated<S> extends StepTaken<S> {
  const EventTranslated(this.state, this.event);

  final S state;

  final TranslatedEvent event;
}

/// The event's body is bytes this translator's version of the wire doesn't
/// read. It is decided once, not admitted, like [NothingToAdmit], and the
/// state stays as it was, since the translator read nothing. It carries no
/// reason, so nothing of the body can reach the logbook through it.
///
/// A translator reads one version of its source's wire, and a change of
/// version starts a new logbook lifetime, so every event in a log is on
/// that version. An event on an older one means a translator was deployed
/// ahead of its relay, and since this answer is final, that message is lost.
final class EventUnreadable<S> extends StepTaken<S> {
  const EventUnreadable();
}

/// The event names a version of its source's wire, [eventVersion], newer
/// than the one this translator reads, [readsVersion]: a newer translator
/// can read it, so nothing may decide it yet. Whoever steps the translator
/// stops at this event and keeps no state for it. It catches a newer relay
/// deployed into a lifetime whose translator reads an older version.
final class TranslatorBehindRelay<S> extends StepTaken<S> {
  const TranslatorBehindRelay._(this.readsVersion, this.eventVersion);

  /// A translator reading [readsVersion] behind an event at [eventVersion];
  /// null unless [eventVersion] is the newer. An event on an older version
  /// is [EventUnreadable].
  static TranslatorBehindRelay<S>? of<S>({
    required int readsVersion,
    required int eventVersion,
  }) => eventVersion > readsVersion
      ? TranslatorBehindRelay._(readsVersion, eventVersion)
      : null;

  /// The version of the wire this translator reads.
  final int readsVersion;

  /// The version the event says it is.
  final int eventVersion;
}

/// What one event is: something said ([MessageSaid]), a change to an
/// earlier message ([MessageChanged]), an address joined
/// ([ActorsJoinedAddress]), a person's verdict on something the agent showed
/// ([ShownMessageJudged]), a person choosing a trajectory's call settings
/// ([PersonChoseCallSettings]), a person asking to close a trajectory
/// ([PersonAskedToCloseTrajectory]), or nothing to admit ([NothingToAdmit]).
sealed class TranslatedEvent {
  const TranslatedEvent();
}

/// Nothing to admit: a typing indicator, a reaction the module does not
/// carry, an activity it cannot read.
final class NothingToAdmit extends TranslatedEvent {
  const NothingToAdmit();
}

/// An event at an address, under a key: what the docking station decides
/// once. Either an [AdmissibleEvent], which goes under a trajectory, or a
/// [PersonAskedToCloseTrajectory], which closes one and is admitted under
/// none.
sealed class AddressedEvent extends TranslatedEvent {
  const AddressedEvent({
    required this.addressInExternalSystem,
    required this.containingAddress,
    required this.addressedTo,
    required this.replyEndpoint,
    required this.key,
  });

  /// The address in an external system it belongs to.
  final AddressInExternalSystem addressInExternalSystem;

  /// The address [addressInExternalSystem] sits inside, such as the channel a
  /// thread is in. Null when it sits inside none, as a chat or a channel
  /// itself does.
  ///
  /// It is what the outside groups its addresses by: a channel is a
  /// mission and each of its threads a trajectory. The translator names it so
  /// the docking station never reads a module's ids to find it.
  final AddressInExternalSystem? containingAddress;

  /// The bot the event was sent to, as the external system verified it, such
  /// as the audience of the token Teams signed it with. Null when the module
  /// can't verify who it was sent to. A fact of the event, not which pool or
  /// sign-in the bot is: those belong to whoever keeps the pools.
  final ActorId? addressedTo;

  /// Where replies to it go, such as a Teams conversation's activities on the
  /// Bot Connector that sent it, or null when the module can't name one. The
  /// module vouches for it, as the external system verified the event; the
  /// airlock grants a trajectory's replies to the one its start entry names.
  final ReplyEndpoint? replyEndpoint;

  /// Who it comes from, or null for no one the module can name.
  ActorId? get from;

  /// What "not decided twice" compares, within [addressInExternalSystem]: the
  /// same for two events that record one thing, as a redelivery does, and
  /// different for two things, including two changes to one message.
  final EventKey key;
}

/// An event the docking station may admit, and what it needs to decide
/// whether to.
sealed class AdmissibleEvent extends AddressedEvent {
  const AdmissibleEvent({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required super.key,
  });
}

/// Something said, as [node], the node the trajectory's crux appends.
/// Whether it starts a turn is the docking station's decision, under the
/// trajectory's rules.
///
/// The translator builds [node] because only its state holds what that
/// takes, such as who wrote a message it quotes. Someone the module can't
/// name has said nothing it can admit, since a [UserSaid] always has an
/// author.
final class MessageSaid extends AdmissibleEvent {
  const MessageSaid({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required super.key,
    required this.node,
    required this.conversationKind,
    required this.forTheAgent,
    required this.byAPerson,
  });

  /// What was said.
  final UserSaid node;

  /// What kind of conversation it was said in, as the module that
  /// translated it can tell: an agent answers only where its owner can see,
  /// so the place is always stated, [ConversationKind.notKnown] included.
  final ConversationKind conversationKind;

  /// Whether it is for the agent, as the module that translated it can tell
  /// from how it was delivered: what decides whether it starts a turn. Not
  /// read from [conversationKind], since one kind of conversation delivers
  /// differently in different external systems.
  final WhetherForTheAgent forTheAgent;

  /// Whether a person or a bot said it, as the module that translated it can
  /// tell from the external system's own flag. Each reader decides what
  /// [WhetherSaidByAPerson.notKnown] counts as, never this type.
  final WhetherSaidByAPerson byAPerson;

  @override
  ActorId get from => node.author;

  /// The message, as [node] names it.
  SourceMessageId get message => node.source;
}

/// An event about a message said earlier, [earlierMessage]: a change to it
/// ([MessageChanged]) or a verdict on it ([ShownMessageJudged]). It goes on
/// the trajectory that message is on, and never starts one.
sealed class EventAboutEarlierMessage extends AdmissibleEvent {
  const EventAboutEarlierMessage({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required super.key,
  });

  /// The message changed or judged.
  SourceMessageId get earlierMessage;
}

/// A change to [message], said earlier: an edit, a delete or a restore, as
/// [change] says. It is matched to the event that said [message].
///
/// It is admitted whoever made it. Whether it counts is for whatever reads
/// it: a change counts only when [from] is who said [message], the rule
/// `Withdrawal` keeps.
final class MessageChanged extends EventAboutEarlierMessage {
  const MessageChanged({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required this.from,
    required super.key,
    required this.message,
    required this.change,
  });

  @override
  final ActorId? from;

  /// The message changed.
  final SourceMessageId message;

  /// What [message] became: what it says now, or that it was deleted or
  /// restored, in message terms, before anything maps it to a turn.
  final WhatChanged change;

  @override
  SourceMessageId get earlierMessage => message;
}

/// [joiners] joined [addressInExternalSystem]. One event may bring in several.
final class ActorsJoinedAddress extends AdmissibleEvent {
  const ActorsJoinedAddress._({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required this.from,
    required super.key,
    required this.joiners,
  });

  @override
  final ActorId? from;

  /// Who joined; never empty.
  final List<ActorId> joiners;

  /// A join of [joiners]; null when there are none, which is
  /// [NothingToAdmit].
  static ActorsJoinedAddress? of({
    required AddressInExternalSystem addressInExternalSystem,
    required AddressInExternalSystem? containingAddress,
    required ActorId? addressedTo,
    required ReplyEndpoint? replyEndpoint,
    required ActorId? from,
    required EventKey key,
    required Iterable<ActorId> joiners,
  }) {
    final list = List<ActorId>.unmodifiable(joiners);
    if (list.isEmpty) return null;
    return ActorsJoinedAddress._(
      addressInExternalSystem: addressInExternalSystem,
      containingAddress: containingAddress,
      addressedTo: addressedTo,
      replyEndpoint: replyEndpoint,
      from: from,
      key: key,
      joiners: list,
    );
  }
}

/// A person's [verdict] on [to], something the agent showed them, such as
/// Approve, Not yet or a proposed correction on a card. Named for what the
/// person said, not for the button, so a Slack button reads the same.
///
/// It names the message, never a turn: the trajectory's crux builds the
/// annotation, a `NodeApproval`, a `NodeSeenMark` or a `NodeCorrection`,
/// once it knows which turn [to] showed. A verdict always names who gave
/// it, since a verdict from no one approves nothing.
final class ShownMessageJudged extends EventAboutEarlierMessage {
  const ShownMessageJudged({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required this.from,
    required super.key,
    required this.to,
    required this.verdict,
  });

  @override
  final ActorId from;

  /// The message judged, such as the card, as it was sent.
  final SourceMessageId to;

  final VerdictOnShownMessage verdict;

  @override
  SourceMessageId get earlierMessage => to;
}

/// [from] chose [settings] at [effort] for the model calls of the
/// trajectory open at the address, from [on], the message they chose it on,
/// in the way [how] says: a Slack message shortcut, or a Teams dialog. It goes
/// on that trajectory as a verdict does, starting no turn and never a
/// trajectory, and the docking station then writes the choice as a
/// `CallSettingsChosen` naming this event, which the airlock judges.
///
/// Built by a module from what the person submitted, so it is a stranger's
/// word until the docking station has read it. A choice always names who
/// made it and always an effort level, which a dialog always shows.
final class PersonChoseCallSettings extends EventAboutEarlierMessage {
  const PersonChoseCallSettings({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required this.from,
    required super.key,
    required this.on,
    required this.settings,
    required this.effort,
    required this.how,
  });

  @override
  final ActorId from;

  /// The message the person chose the settings on, as it was sent.
  final SourceMessageId on;

  final ModelAndSignIn settings;

  final Effort effort;

  final HowCallSettingsWereChosen how;

  @override
  SourceMessageId get earlierMessage => on;
}

/// [from] asked to close [trajectory], on [message], a reply the agent sent
/// in it, such as the Close in a Teams reply card's menu. Anyone at the
/// address may ask, and nothing of it goes to the agent.
///
/// [trajectory] is the one [message] was sent in, as the reply itself
/// carries it, so a close on an old reply closes that reply's trajectory,
/// never whichever is open at the address now. The person's client sends it
/// back, so it is not vouched for: the docking station closes it only when
/// it is the trajectory open at [addressInExternalSystem], which anyone
/// there may close anyway. [message] is kept to say where the person asked.
/// A close always names who asked, since one asked by no one closes
/// nothing.
final class PersonAskedToCloseTrajectory extends AddressedEvent {
  const PersonAskedToCloseTrajectory({
    required super.addressInExternalSystem,
    required super.containingAddress,
    required super.addressedTo,
    required super.replyEndpoint,
    required this.from,
    required super.key,
    required this.message,
    required this.trajectory,
  });

  @override
  final ActorId from;

  /// The message the person picked the close on, as it was sent.
  final SourceMessageId message;

  /// The trajectory [message] was sent in, as the reply carries it.
  final TrajectoryId trajectory;
}
