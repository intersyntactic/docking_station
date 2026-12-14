/// Whether a message said came from a person or a bot, as the module that
/// translated it can tell from the external system's own flag.
library;

/// Whether a message said came from a person or a bot.
///
/// [notKnown] is its own value because the readers' safe defaults are
/// opposite: whether an agent may stay silent treats it as a person, so an
/// agent never goes quiet on one, and the docking station's hop count treats
/// it as a bot, so a module that can't tell never refills the count.
enum WhetherSaidByAPerson {
  /// The external system says a person sent it.
  saidByAPerson('said-by-a-person'),

  /// The external system says a bot or an app sent it, as Slack's `bot_id`
  /// or a Teams `from.role` of `bot` does.
  saidByABot('said-by-a-bot'),

  /// The module can't tell which.
  notKnown('not-known');

  const WhetherSaidByAPerson(this.wire);

  /// The value as its JSON writes it.
  final String wire;

  static final _byWire = {for (final w in values) w.wire: w};

  /// The value whose [wire] is [s]; null unless one is.
  static WhetherSaidByAPerson? parse(String s) => _byWire[s];
}
