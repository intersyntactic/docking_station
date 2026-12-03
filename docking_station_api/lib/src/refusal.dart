/// A refusal saying [field] is not [wanted], such as
/// `` `settings.effort` is not an effort level ``. Only [refused] makes one,
/// and it is handed no value, so it holds none of the sender's text: what an
/// entry or a module holds is a stranger's, and a refusal's message ends up
/// in logs. A reader may pass this one's message on; a [FormatException] of
/// any other type, it replaces with words of its own.
final class RefusalHoldingNoSentText extends FormatException {
  RefusalHoldingNoSentText._(this.field, this.wanted)
    : super('`$field` is not $wanted');

  /// The field refused, as this package's code names it.
  final String field;

  /// What [field] should have been, as a phrase: `an entry hash`.
  final String wanted;
}

/// A refusal saying [field] is not [wanted].
RefusalHoldingNoSentText refused(String field, String wanted) =>
    RefusalHoldingNoSentText._(field, wanted);
