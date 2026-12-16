import 'package:is_relayed_event_vocabulary/refusal.dart' show RefusablePart;

/// The parts of the docking station's own entries their decoders can
/// refuse: a settings choice, and the parts of an admission that aren't the
/// translated event. The translated event's parts are is_relayed_event_vocabulary's
/// [TranslatedEventPart].
enum DockingStationPart implements RefusablePart {
  choiceFormat('choiceFormat', 'a format this reads'),
  choiceFields(
    'choice',
    'exactly `choiceFormat`, `event`, `position`, `chooser`, `settings`, '
        '`how`',
  ),
  choiceEvent('event', 'an entry hash, with a whole number `position`'),
  choiceChooser('chooser', 'an actor'),
  trajectoryMakeup('trajectoryMakeup', 'a JSON object'),
  trajectoryMakeupParsed('trajectoryMakeup', 'a makeup'),
  translatedEvent('translatedEvent', 'a JSON object'),
  translatedEventConversationEndpoint(
    'translatedEvent.conversationEndpoint',
    'a conversation endpoint',
  );

  const DockingStationPart(this.field, this.wanted);

  @override
  final String field;

  @override
  final String wanted;
}
