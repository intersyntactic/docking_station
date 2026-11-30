/// Reading a subscription's backlog up to the logbook's `caught-up`, folding
/// each entry as it comes, or nothing when the subscription ends first.
library;

import 'package:is_logbook_client/is_logbook_client.dart'
    show CaughtUp, Entry, Subscribed;

/// [state] after [step] has taken each entry [subscription] sends before
/// `caught-up`, in order, or null when it ends first: a backlog cut short
/// is not the logbook's state, so a caller can't act on it. Only [state] is
/// kept, never the entries, so a long backlog costs what the caller keeps.
Future<S?> foldUntilCaughtUp<S>(
  Stream<Subscribed> subscription,
  S state,
  S Function(S state, Entry entry) step,
) async {
  var folded = state;
  await for (final item in subscription) {
    switch (item) {
      case Entry():
        folded = step(folded, item);
      case CaughtUp():
        return folded;
    }
  }
  return null;
}
