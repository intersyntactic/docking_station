/// A translated event as the `event-admitted-to-mission` entry carries it, and
/// back, read strictly, since it is our own wire.
///
/// The nodes inside travel in their own packages' map form,
/// `{"shape": <class name>, ...its fields}`, each under a field of its own,
/// so this reads each with its own package's decoder and never looks at a
/// node's fields itself.
library;

import 'package:checked_json/checked_json.dart';
import 'package:is_annotation_shapes/is_annotation_shapes.dart'
    show VerdictOnShownMessage;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        SourceMessageId,
        UserSaid,
        WhatChanged,
        decodeReplyEndpoint,
        encodeReplyEndpoint;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey;
import 'package:is_shapes/is_shapes.dart' show ActorId, TrajectoryId;

import 'call_settings_chosen.dart'
    show HowCallSettingsWereChosen, decodeCallSettings, encodeCallSettings;
import 'refusal.dart';
import 'translated_event.dart';
import 'translated_event_case.dart';
import 'whether_for_the_agent.dart';

/// Every node shape a translated event can carry, by the field it travels in,
/// as each node's package names them. A `shape` is one namespace across every
/// package whose nodes travel in map form, so no two of these may share a
/// name, and the docking station checks that none do.
const translatedEventNodeShapes = <String, Set<String>>{
  'node': {UserSaid.shapeName},
  'change': WhatChanged.shapeNames,
  'verdict': VerdictOnShownMessage.shapeNames,
};

/// [event] as JSON:
///
///     {"case": <case>, "addressInExternalSystem": <id>,
///      "containingAddress": <id>?, "addressedTo": <actor>?,
///      "replyEndpoint": <reply endpoint>?, "key": <key>,
///      ...the case's own fields}
///
/// `<reply endpoint>` is as `encodeReplyEndpoint` writes it.
///
/// `<case>` and its fields are `message-said`, with `"node"`, a
/// [UserSaid], `"conversationKind"` and `"forTheAgent"`; `message-changed`, with `"from"?`, `"message"` and
/// `"change"`, a [WhatChanged]; `actors-joined-address`, with `"from"?` and
/// `"joiners"`; `shown-message-judged`, with `"from"`, `"to"` and
/// `"verdict"`, a [VerdictOnShownMessage]; `person-chose-call-settings`,
/// with `"from"`, `"on"`, `"settings"` (the sign-in, model and effort, as a
/// `call-settings-chosen` entry writes them) and `"how"`;
/// `person-asked-to-close-trajectory`, with `"from"`, `"message"` and
/// `"trajectory"`.
JsonObject encodeTranslatedEvent(AddressedEvent event) => JsonObject.of({
  'case': _case(event),
  'addressInExternalSystem': event.addressInExternalSystem.value,
  'containingAddress': ?event.containingAddress?.value,
  'addressedTo': ?event.addressedTo?.value,
  if (event.replyEndpoint case final endpoint?)
    'replyEndpoint': encodeReplyEndpoint(endpoint),
  'key': event.key.value,
  ...switch (event) {
    MessageSaid(:final node, :final conversationKind, :final forTheAgent) => {
      'node': node.toJson(),
      'conversationKind': conversationKind.wire,
      'forTheAgent': forTheAgent.wire,
    },
    MessageChanged(:final from, :final message, :final change) => {
      'from': ?from?.value,
      'message': message.value,
      'change': change.toJson(),
    },
    ActorsJoinedAddress(:final from, :final joiners) => {
      'from': ?from?.value,
      'joiners': [for (final joiner in joiners) joiner.value],
    },
    ShownMessageJudged(:final from, :final to, :final verdict) => {
      'from': from.value,
      'to': to.value,
      'verdict': verdict.toJson(),
    },
    PersonChoseCallSettings(
      :final from,
      :final on,
      :final settings,
      :final effort,
      :final how,
    ) =>
      {
        'from': from.value,
        'on': on.value,
        'settings': encodeCallSettings(settings, effort),
        'how': how.toJson(),
      },
    PersonAskedToCloseTrajectory(
      :final from,
      :final message,
      :final trajectory,
    ) =>
      {
        'from': from.value,
        'message': message.value,
        'trajectory': trajectory.hex,
      },
  },
});

String _case(AddressedEvent event) => switch (event) {
  MessageSaid() => TranslatedEventCase.messageSaid,
  MessageChanged() => TranslatedEventCase.messageChanged,
  ActorsJoinedAddress() => TranslatedEventCase.actorsJoinedAddress,
  ShownMessageJudged() => TranslatedEventCase.shownMessageJudged,
  PersonChoseCallSettings() => TranslatedEventCase.personChoseCallSettings,
  PersonAskedToCloseTrajectory() =>
    TranslatedEventCase.personAskedToCloseTrajectory,
}.wire;

/// [json] read back as the translated event [encodeTranslatedEvent] wrote. A
/// [FormatException] for anything it doesn't write: an unknown case, a
/// field missing, extra or malformed, a node its package won't read.
AddressedEvent decodeTranslatedEvent(JsonObject json) {
  final addressInExternalSystem = parsedOrRefused(
    json,
    RefusedPart.addressInExternalSystem,
    AddressInExternalSystem.parse,
  );
  final containingAddress = json.has('containingAddress')
      ? parsedOrRefused(
          json,
          RefusedPart.containingAddress,
          AddressInExternalSystem.parse,
        )
      : null;
  final addressedTo = json.has('addressedTo')
      ? parsedOrRefused(json, RefusedPart.addressedTo, ActorId.parse)
      : null;
  final replyEndpoint = json.has('replyEndpoint')
      ? replacingForeignRefusal(
          RefusedPart.replyEndpoint,
          () => decodeReplyEndpoint(json.raw('replyEndpoint'), 'replyEndpoint'),
        )
      : null;
  final key = parsedOrRefused(json, RefusedPart.key, EventKey.parse);
  ActorId? from() => json.has('from')
      ? parsedOrRefused(json, RefusedPart.from, ActorId.parse)
      : null;

  final eventCase = parsedOrRefused(
    json,
    RefusedPart.eventCase,
    TranslatedEventCase.parse,
  );
  final (event, fields) = switch (eventCase) {
    TranslatedEventCase.messageSaid => (
      MessageSaid(
        addressInExternalSystem: addressInExternalSystem,
        containingAddress: containingAddress,
        addressedTo: addressedTo,
        replyEndpoint: replyEndpoint,
        key: key,
        node: replacingForeignRefusal(
          RefusedPart.node,
          () => UserSaid.fromJson(json.object('node')),
        ),
        conversationKind: _conversationKind(json),
        forTheAgent: _forTheAgent(json),
      ),
      const {'node', 'conversationKind', 'forTheAgent'},
    ),
    TranslatedEventCase.messageChanged => (
      MessageChanged(
        addressInExternalSystem: addressInExternalSystem,
        containingAddress: containingAddress,
        addressedTo: addressedTo,
        replyEndpoint: replyEndpoint,
        from: from(),
        key: key,
        message: parsedOrRefused(
          json,
          RefusedPart.message,
          SourceMessageId.parse,
        ),
        change: replacingForeignRefusal(
          RefusedPart.change,
          () => WhatChanged.fromJson(json.object('change')),
        ),
      ),
      const {'from', 'message', 'change'},
    ),
    TranslatedEventCase.actorsJoinedAddress => (
      ActorsJoinedAddress.of(
            addressInExternalSystem: addressInExternalSystem,
            containingAddress: containingAddress,
            addressedTo: addressedTo,
            replyEndpoint: replyEndpoint,
            from: from(),
            key: key,
            joiners: [
              for (final joiner in replacingForeignRefusal(
                RefusedPart.joiners,
                () => json.strings('joiners'),
              ))
                ActorId.parse(joiner) ?? (throw refused(RefusedPart.joiners)),
            ],
          ) ??
          (throw refused(RefusedPart.joinersNonEmpty)),
      const {'from', 'joiners'},
    ),
    TranslatedEventCase.shownMessageJudged => (
      ShownMessageJudged(
        addressInExternalSystem: addressInExternalSystem,
        containingAddress: containingAddress,
        addressedTo: addressedTo,
        replyEndpoint: replyEndpoint,
        from: parsedOrRefused(json, RefusedPart.from, ActorId.parse),
        key: key,
        to: parsedOrRefused(json, RefusedPart.to, SourceMessageId.parse),
        verdict: replacingForeignRefusal(
          RefusedPart.verdict,
          () => VerdictOnShownMessage.fromJson(json.object('verdict')),
        ),
      ),
      const {'from', 'to', 'verdict'},
    ),
    TranslatedEventCase.personChoseCallSettings => () {
      final (settings, effort) = decodeCallSettings(json.raw('settings'));
      return (
        PersonChoseCallSettings(
          addressInExternalSystem: addressInExternalSystem,
          containingAddress: containingAddress,
          addressedTo: addressedTo,
          replyEndpoint: replyEndpoint,
          from: parsedOrRefused(json, RefusedPart.from, ActorId.parse),
          key: key,
          on: parsedOrRefused(json, RefusedPart.on, SourceMessageId.parse),
          settings: settings,
          effort: effort,
          how: HowCallSettingsWereChosen.fromJson(json.raw('how')),
        ),
        const {'from', 'on', 'settings', 'how'},
      );
    }(),
    TranslatedEventCase.personAskedToCloseTrajectory => (
      PersonAskedToCloseTrajectory(
        addressInExternalSystem: addressInExternalSystem,
        containingAddress: containingAddress,
        addressedTo: addressedTo,
        replyEndpoint: replyEndpoint,
        from: parsedOrRefused(json, RefusedPart.from, ActorId.parse),
        key: key,
        message: parsedOrRefused(
          json,
          RefusedPart.message,
          SourceMessageId.parse,
        ),
        trajectory: parsedOrRefused(
          json,
          RefusedPart.trajectory,
          TrajectoryId.parse,
        ),
      ),
      const {'from', 'message', 'trajectory'},
    ),
  };
  for (final field in json.keys) {
    if (!{
      'case',
      'addressInExternalSystem',
      'containingAddress',
      'addressedTo',
      'replyEndpoint',
      'key',
      ...fields,
    }.contains(field)) {
      throw refused(RefusedPart.translatedEventFields);
    }
  }
  return event;
}

/// The `conversationKind` of something said. An entry written before the
/// field existed has none, and reads as [ConversationKind.notKnown]: the
/// module never said, and such an entry is only ever history, never decided
/// again. Every entry written now carries it.
ConversationKind _conversationKind(JsonObject json) {
  if (!json.has('conversationKind')) return ConversationKind.notKnown;
  return parsedOrRefused(
    json,
    RefusedPart.conversationKind,
    ConversationKind.parse,
  );
}

/// The `forTheAgent` of something said. An entry written before the field
/// existed has none, and reads as [WhetherForTheAgent.notKnown], as
/// [_conversationKind] reads a missing kind.
WhetherForTheAgent _forTheAgent(JsonObject json) {
  if (!json.has('forTheAgent')) return WhetherForTheAgent.notKnown;
  return parsedOrRefused(
    json,
    RefusedPart.forTheAgent,
    WhetherForTheAgent.parse,
  );
}
