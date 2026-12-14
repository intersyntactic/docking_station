import 'package:checked_json/checked_json.dart' show JsonObject;

/// A part of an entry or a translated event this package can refuse, as
/// the field it is in and what that field should have been. An enum's
/// values are constants, so a refusal's words are fixed when this package
/// is compiled and nothing read at run time can become part of them.
enum RefusedPart {
  choiceFormat('choiceFormat', 'a format this reads'),
  choiceFields(
    'choice',
    'exactly `choiceFormat`, `event`, `chooser`, `settings`, `how`',
  ),
  choiceEvent('event', 'an entry hash'),
  choiceChooser('chooser', 'an actor'),
  how(
    'how',
    '"chosenInDialog", "chosenFromMenuInMessage" or '
        '{"accepted": <entry hash>}',
  ),
  howAccepted('how.accepted', 'an entry hash'),
  settings('settings', 'a JSON object'),
  settingsEffort('settings.effort', 'an effort level'),
  settingsModel('settings', 'a model and its sign-in'),
  trajectoryMakeup('trajectoryMakeup', 'a JSON object'),
  trajectoryMakeupParsed('trajectoryMakeup', 'a makeup'),
  translatedEvent('translatedEvent', 'a JSON object'),
  translatedEventFields(
    'translatedEvent',
    'free of fields a translated event never has',
  ),
  translatedEventReplyEndpoint(
    'translatedEvent.replyEndpoint',
    'a reply endpoint',
  ),
  eventCase('case', 'a translated event'),
  addressInExternalSystem('addressInExternalSystem', 'an address'),
  containingAddress('containingAddress', 'an address'),
  addressedTo('addressedTo', 'an actor'),
  replyEndpoint('replyEndpoint', 'a reply endpoint'),
  key('key', 'an event key'),
  from('from', 'an actor'),
  message('message', 'a source message id'),
  to('to', 'a source message id'),
  on('on', 'a source message id'),
  trajectory('trajectory', 'a trajectory id'),
  node('node', 'something said'),
  change('change', 'a change'),
  verdict('verdict', 'a verdict'),
  joiners('joiners', 'a list of actor ids'),
  joinersNonEmpty('joiners', 'a list of one or more'),
  conversationKind('conversationKind', 'a conversation kind'),
  forTheAgent('forTheAgent', 'whether for the agent'),
  byAPerson('byAPerson', 'whether said by a person'),
  answerFields('answer', 'exactly `build` and one of `translated` or `case`'),
  answerBuild('build', 'a build id'),
  answerTranslated('translated', 'a JSON object'),
  answerCase('case', 'an answer case');

  const RefusedPart(this.field, this.wanted);

  /// The field refused, as the wire names it.
  final String field;

  /// What [field] should have been, as a phrase: `an entry hash`.
  final String wanted;
}

/// A refusal of [part], whose message says `` `field` is not wanted ``.
/// Only [refused] makes one, from a [RefusedPart], so its message holds
/// none of the sender's text: what an entry or a module holds is a
/// stranger's, and a refusal's message ends up in logs. A reader may pass
/// this one's message on; a [FormatException] of any other type, it
/// replaces with words of its own.
final class RefusalHoldingNoSentText extends FormatException {
  RefusalHoldingNoSentText._(this.part)
    : super('`${part.field}` is not ${part.wanted}');

  /// What was refused.
  final RefusedPart part;
}

/// A refusal of [part].
RefusalHoldingNoSentText refused(RefusedPart part) =>
    RefusalHoldingNoSentText._(part);

/// What [decode] returns, where [decode] is another package's decoder for
/// [part]. Its refusal may repeat what it was given, so one is replaced
/// with a refusal of [part]; this package's own pass through.
T replacingForeignRefusal<T>(RefusedPart part, T Function() decode) {
  try {
    return decode();
  } on RefusalHoldingNoSentText {
    rethrow;
  } on FormatException {
    throw refused(part);
  }
}

/// [json]'s field for [part], read by [parse] when it is a string; a refusal
/// of [part] when it is absent, isn't a string, or [parse] refuses it.
/// [part]'s field is looked up as a key of [json] itself, so it must be one
/// of [json]'s own keys, never a dotted label such as `settings.effort`.
T parsedOrRefused<T extends Object>(
  JsonObject json,
  RefusedPart part,
  T? Function(String) parse,
) =>
    switch (json.raw(part.field)) {
      final String text => parse(text),
      _ => null,
    } ??
    (throw refused(part));
